#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""
Reset pinhole of the JMSC200A (main system).

    press shorter than 2 s   nothing, one short LED blink as acknowledgement
    hold 5 s or longer       the red LED blinks fast from 5 s on; on release
                             the box restarts into the rescue system
There is no long-press shutdown.

The kernel reports the pinhole as KEY_RESTART on the input device
"gpio-keys-polled". systemd-logind ignores that key
(/etc/systemd/logind.conf.d/50-jmsc200a-pinhole.conf), so a press never
restarts the box by itself.

The rescue system is chosen with "jmsc200a-boot rescue", which only sets
linux_next=rescue through jmsc200a-env (CRC and unlock checks, both env
copies written and read back). linux_tries is never changed. The restart is
only done after a confirmed boot, i.e. when linux_tries is exactly 0 (the
rescue start then counts as 1, far from 4 = Android, which formats
userdata); otherwise it is refused with a log line. It is also refused while
an update is running (jmsc200a-led state "update").

    jmsc200a-button [--device /dev/input/eventN]
"""
import argparse
import os
import select
import struct
import subprocess
import sys
import time

NAME = "gpio-keys-polled"
EV_KEY = 1
KEY_RESTART = 0x198
EVENT = struct.Struct("llHHi")          # struct input_event (64-bit time_t)
SHORT = 2.0
LONG = 5.0
LED = "/usr/local/sbin/jmsc200a-led"
ENV = "/usr/local/sbin/jmsc200a-env"
BOOT = "/usr/local/sbin/jmsc200a-boot"
LED_STATE = "/run/jmsc200a-led.state"
SAFE_TRIES = ("0",)

children = []


def log(msg):
    print(msg, flush=True)


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def led(state, wait=False):
    """jmsc200a-led feedback; never blocks the event loop unless asked."""
    try:
        p = subprocess.Popen([LED, state], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        return
    if wait:
        p.wait()
    else:
        children.append(p)


def reap():
    children[:] = [p for p in children if p.poll() is None]


def has_key(caps, code):
    """capabilities/key: hex words of the kernel's long size, highest first."""
    bits = struct.calcsize("l") * 8
    words = caps.split()
    i = code // bits
    if i >= len(words):
        return False
    return bool((int(words[-1 - i], 16) >> (code % bits)) & 1)


def find_device():
    base = "/sys/class/input"
    try:
        nodes = sorted(n for n in os.listdir(base) if n.startswith("event"))
    except OSError:
        return None
    for n in nodes:
        d = os.path.join(base, n, "device")
        if read(os.path.join(d, "name")) == NAME and \
                has_key(read(os.path.join(d, "capabilities/key")), KEY_RESTART):
            return "/dev/input/" + n
    return None


def run(*cmd):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        return r.returncode, (r.stdout + r.stderr).strip()
    except (OSError, subprocess.SubprocessError) as e:
        return 255, str(e)


def rescue():
    if " jroot=cache " in " %s " % read("/proc/cmdline"):
        log("pinhole: already in the rescue system; nothing to do")
        return False
    if read(LED_STATE) == "update":
        log("pinhole: an update is running; not restarting (try again when it has finished)")
        return False
    rc, tries = run(ENV, "get", "/dev/env", "linux_tries")
    if rc != 0 or tries not in SAFE_TRIES:
        log("pinhole: linux_tries is %r (rc %d), not 0: this boot is not confirmed yet. "
            "Not restarting into the rescue system (linux_tries is left alone)." % (tries, rc))
        return False
    rc, out = run(BOOT, "rescue")
    log("pinhole: jmsc200a-boot rescue: %s" % out.replace("\n", " / "))
    if rc != 0:
        log("pinhole: could not select the rescue system (rc %d); not restarting" % rc)
        return False
    log("pinhole: restarting into the rescue system (linux_tries %s)" % tries)
    rc, out = run("systemctl", "reboot")
    if rc != 0:
        log("pinhole: systemctl reboot failed (rc %d): %s" % (rc, out))
        return False
    return True


def watch(fd):
    pressed = None          # monotonic time of the press
    held = False            # hold feedback shown
    while True:
        reap()
        timeout = None
        if pressed is not None and not held:
            timeout = max(0.0, pressed + LONG - time.monotonic())
        r, _, _ = select.select([fd], [], [], timeout)
        now = time.monotonic()
        if not r:
            held = True
            led("hold")
            log("pinhole: held for %d s; release to restart into the rescue system" % LONG)
            continue
        data = os.read(fd, EVENT.size * 64)
        if not data:
            raise OSError("end of input")
        for off in range(0, len(data) - EVENT.size + 1, EVENT.size):
            _sec, _usec, typ, code, value = EVENT.unpack_from(data, off)
            if typ != EV_KEY or code != KEY_RESTART:
                continue
            if value == 1 and pressed is None:
                pressed, held = now, False
            elif value == 0 and pressed is not None:
                dur = now - pressed
                pressed = None
                if held or dur >= LONG:
                    held = False
                    log("pinhole: released after %.1f s" % dur)
                    if not rescue():
                        led("apply")
                elif dur < SHORT:
                    led("ack")
                else:
                    log("pinhole: released after %.1f s; ignored (hold 5 s for the rescue system)" % dur)


def main():
    ap = argparse.ArgumentParser(description="JMSC200A reset pinhole")
    ap.add_argument("--device", help="input event device (default: find %r)" % NAME)
    a = ap.parse_args()
    if EVENT.size != 24:
        sys.exit("unexpected input_event size %d" % EVENT.size)
    waiting = False
    while True:
        path = a.device or find_device()
        if not path:
            if not waiting:
                log("pinhole: waiting for the input device %r" % NAME)
                waiting = True
            time.sleep(5)
            continue
        waiting = False
        try:
            fd = os.open(path, os.O_RDONLY)
        except OSError as e:
            log("pinhole: cannot open %s: %s" % (path, e))
            time.sleep(5)
            continue
        log("pinhole: watching %s" % path)
        try:
            watch(fd)
        except OSError as e:
            log("pinhole: %s: %s" % (path, e))
        finally:
            os.close(fd)
        time.sleep(1)


if __name__ == "__main__":
    sys.exit(main())
