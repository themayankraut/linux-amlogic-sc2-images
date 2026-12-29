// SPDX-License-Identifier: GPL-2.0-only
/*
 * jmsc200a-env - the only tool that reads (and, later, writes) the U-Boot
 * settings ("env") of the Jio JMSC200A. Static, no dependencies, so it runs
 * the same from Android, the rescue system and Linux.
 *
 * Layout (verified on the development unit): two 64 KiB copies at 0x0 and
 * 0x10000 of the env partition. Each copy: CRC32 (little-endian) over bytes
 * [4, 0x10000), then NUL-separated name=value pairs ending in a double NUL.
 *
 * This version is READ-ONLY: the device is opened O_RDONLY.
 *
 *   jmsc200a-env check DEV|IMG    summary + safety verdict (exit 0 = safe)
 *   jmsc200a-env dump  DEV|IMG    all variables of the copy in use
 *   jmsc200a-env get   DEV|IMG NAME
 *   jmsc200a-env set   DEV NAME VALUE   change one linux_* variable (both copies,
 *                                    CRC-checked, readback-verified, restored on mismatch)
 *   jmsc200a-env write DEV IMG CUR_MD5  write a full env image (CUR_MD5 = md5 of the live
 *                                    device the image was built from)
 *   jmsc200a-env native DEV OUT ML_PARTS_FILE [--tries N]
 *                                    build OUT from the unit's own live env: adds the
 *                                    native Linux boot chain (same variables as
 *                                    tools/env-reference/mknative_env.py); ML_PARTS_FILE holds one line
 *                                    "blkdevparts=..." (from the unit's Android cmdline)
 *   jmsc200a-env args-check VALUE    exit 0 if VALUE is acceptable for linux_args (extra kernel
 *                                    parameters for the main system), else print why
 *   jmsc200a-env upgrade-chain DEV   replace the beta3 boot chain (paired device trees, no
 *                                    linux_args) by the current one; refuses any other chain
 *
 * Exit codes: 0 ok, 1 not safe / not found / mismatch, 2 usage or I/O error.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define COPY_SIZE	0x10000
#define NCOPIES		2
#define UNLOCKED	"10100000"
#define DEV_SIZE	0x800000	/* whole env partition */

struct copy {
	unsigned char buf[COPY_SIZE];
	int crc_ok;
	int nvars;
};

static uint32_t crc_table[256];

static void crc_init(void)
{
	for (uint32_t i = 0; i < 256; i++) {
		uint32_t c = i;

		for (int k = 0; k < 8; k++)
			c = (c & 1) ? 0xedb88320u ^ (c >> 1) : c >> 1;
		crc_table[i] = c;
	}
}

static uint32_t crc32(const unsigned char *p, size_t n)
{
	uint32_t c = 0xffffffffu;

	while (n--)
		c = crc_table[(c ^ *p++) & 0xff] ^ (c >> 8);
	return c ^ 0xffffffffu;
}

static int read_all(const char *path, struct copy *c)
{
	int fd = open(path, O_RDONLY | O_CLOEXEC);

	if (fd < 0) {
		fprintf(stderr, "%s: %s\n", path, strerror(errno));
		return -1;
	}
	for (int i = 0; i < NCOPIES; i++) {
		size_t got = 0;

		while (got < COPY_SIZE) {
			ssize_t r = pread(fd, c[i].buf + got, COPY_SIZE - got,
					  (off_t)i * COPY_SIZE + got);
			if (r <= 0) {
				fprintf(stderr, "%s: short read (copy %d)\n", path, i);
				close(fd);
				return -1;
			}
			got += r;
		}
	}
	close(fd);
	return 0;
}

/* Walk the variables of one copy; returns -1 if the data is not terminated. */
static int walk(const struct copy *c, int (*fn)(const char *kv, void *arg), void *arg)
{
	const char *p = (const char *)c->buf + 4;
	const char *end = (const char *)c->buf + COPY_SIZE;
	int n = 0;

	while (p < end && *p) {
		const char *z = memchr(p, 0, end - p);

		if (!z)
			return -1;
		n++;
		if (fn && fn(p, arg))
			break;
		p = z + 1;
	}
	return p < end ? n : -1;
}

struct lookup {
	const char *name;
	size_t len;
	const char *val;
};

static int find_fn(const char *kv, void *arg)
{
	struct lookup *l = arg;

	if (!strncmp(kv, l->name, l->len) && kv[l->len] == '=') {
		l->val = kv + l->len + 1;	/* later duplicates win, like U-Boot */
	}
	return 0;
}

static const char *get(const struct copy *c, const char *name)
{
	struct lookup l = { name, strlen(name), NULL };

	walk(c, find_fn, &l);
	return l.val;
}

static int print_fn(const char *kv, void *arg)
{
	(void)arg;
	puts(kv);
	return 0;
}

/* The copy U-Boot would use: copy 0 if valid, else copy 1 (unverified!). */
static const struct copy *in_use(const struct copy *c)
{
	if (c[0].crc_ok)
		return &c[0];
	if (c[1].crc_ok)
		return &c[1];
	return NULL;
}

/* Never infer the target from the partition order or a default slot. */
static const char *inactive_boot(const struct copy *c)
{
	const char *slot = get(c, "active_slot");

	if (!slot || (strcmp(slot, "_a") && strcmp(slot, "_b")))
		return NULL;
	for (int i = 0; i < NCOPIES; i++) {
		const char *s = get(&c[i], "active_slot");
		const char *lock = get(&c[i], "lock");

		if (!c[i].crc_ok || !s || strcmp(slot, s) || !lock || strcmp(lock, UNLOCKED))
			return NULL;
	}
	return !strcmp(slot, "_a") ? "boot_b" : "boot_a";
}

static int cmd_check(const struct copy *c)
{
	const struct copy *u = in_use(c);
	int same = !memcmp(c[0].buf, c[1].buf, COPY_SIZE);
	const char *lock = u ? get(u, "lock") : NULL;
	const char *bootcmd = u ? get(u, "bootcmd") : NULL;
	int safe = 1;

	for (int i = 0; i < NCOPIES; i++)
		printf("copy%d: crc=%s vars=%d\n", i, c[i].crc_ok ? "ok" : "BAD", c[i].nvars);
	printf("copies identical: %s\n", same ? "yes" : "no");
	printf("lock: %s\n", lock ? lock : "(missing)");
	printf("bootcmd: %s\n", bootcmd ? bootcmd : "(missing)");
	printf("linux boot chain: %s\n", u && get(u, "linux_boot") ? "present" : "absent");
	{
		const char *mb = u ? get(u, "mainline_boot") : NULL;
		const char *args = u ? get(u, "linux_args") : NULL;

		printf("linux_args: %s\n", args && *args ? args : "(none)");
		printf("kernel parameters: %s\n", !mb ? "no Linux boot chain" :
		       strstr(mb, "${linux_args}") ? "passed to the main system (not the rescue system)" :
		       "not supported by this boot chain (jmsc200a-kernel args enable)");
	}

	if (!c[0].crc_ok || !c[1].crc_ok) {
		printf("NOT SAFE: damaged environment copy\n");
		safe = 0;
	}
	if (!lock || strcmp(lock, UNLOCKED)) {
		printf("NOT SAFE: box is not unlocked (lock must be %s)\n", UNLOCKED);
		safe = 0;
	}
	if (safe)
		printf("verdict: SAFE\n");
	return safe ? 0 : 1;
}

/* ---- md5 (RFC 1321, public-domain style implementation) ---- */

struct md5 { uint32_t a, b, c, d; uint64_t len; unsigned char buf[64]; size_t n; };

static uint32_t rol(uint32_t x, int s) { return (x << s) | (x >> (32 - s)); }

static void md5_block(struct md5 *m, const unsigned char *p)
{
	static const uint32_t K[64] = {
		0xd76aa478,0xe8c7b756,0x242070db,0xc1bdceee,0xf57c0faf,0x4787c62a,0xa8304613,0xfd469501,
		0x698098d8,0x8b44f7af,0xffff5bb1,0x895cd7be,0x6b901122,0xfd987193,0xa679438e,0x49b40821,
		0xf61e2562,0xc040b340,0x265e5a51,0xe9b6c7aa,0xd62f105d,0x02441453,0xd8a1e681,0xe7d3fbc8,
		0x21e1cde6,0xc33707d6,0xf4d50d87,0x455a14ed,0xa9e3e905,0xfcefa3f8,0x676f02d9,0x8d2a4c8a,
		0xfffa3942,0x8771f681,0x6d9d6122,0xfde5380c,0xa4beea44,0x4bdecfa9,0xf6bb4b60,0xbebfbc70,
		0x289b7ec6,0xeaa127fa,0xd4ef3085,0x04881d05,0xd9d4d039,0xe6db99e5,0x1fa27cf8,0xc4ac5665,
		0xf4292244,0x432aff97,0xab9423a7,0xfc93a039,0x655b59c3,0x8f0ccc92,0xffeff47d,0x85845dd1,
		0x6fa87e4f,0xfe2ce6e0,0xa3014314,0x4e0811a1,0xf7537e82,0xbd3af235,0x2ad7d2bb,0xeb86d391 };
	static const int S[64] = { 7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,
				   5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,
				   4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,
				   6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21 };
	uint32_t w[16], a = m->a, b = m->b, cc = m->c, d = m->d;

	for (int i = 0; i < 16; i++)
		w[i] = p[i*4] | p[i*4+1] << 8 | p[i*4+2] << 16 | (uint32_t)p[i*4+3] << 24;
	for (int i = 0; i < 64; i++) {
		uint32_t f, g;
		if (i < 16)      { f = (b & cc) | (~b & d);    g = i; }
		else if (i < 32) { f = (d & b) | (~d & cc);    g = (5*i + 1) % 16; }
		else if (i < 48) { f = b ^ cc ^ d;             g = (3*i + 5) % 16; }
		else             { f = cc ^ (b | ~d);          g = (7*i) % 16; }
		uint32_t tmp = d; d = cc; cc = b;
		b += rol(a + f + K[i] + w[g], S[i]);
		a = tmp;
	}
	m->a += a; m->b += b; m->c += cc; m->d += d;
}

static void md5_init(struct md5 *m) { m->a = 0x67452301; m->b = 0xefcdab89; m->c = 0x98badcfe; m->d = 0x10325476; m->len = 0; m->n = 0; }

static void md5_update(struct md5 *m, const unsigned char *p, size_t n)
{
	m->len += n;
	while (n) {
		size_t t = 64 - m->n;

		if (t > n)
			t = n;
		memcpy(m->buf + m->n, p, t);
		m->n += t; p += t; n -= t;
		if (m->n == 64) { md5_block(m, m->buf); m->n = 0; }
	}
}

static void md5_hex(struct md5 *m, char out[33])
{
	uint64_t bits = m->len * 8;
	unsigned char pad[72];
	uint32_t r[4];
	size_t pl = (m->n < 56) ? 56 - m->n : 120 - m->n;

	memset(pad, 0, sizeof pad);
	pad[0] = 0x80;
	md5_update(m, pad, pl);
	md5_update(m, (unsigned char *)&bits, 8);
	r[0] = m->a; r[1] = m->b; r[2] = m->c; r[3] = m->d;
	for (int i = 0; i < 16; i++)
		sprintf(out + 2*i, "%02x", ((unsigned char *)r)[i]);
}

/* md5 of a whole file or device */
static int md5_file(const char *path, char out[33])
{
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	struct md5 m;
	unsigned char buf[65536];
	ssize_t r;

	if (fd < 0)
		return -1;
	md5_init(&m);
	while ((r = read(fd, buf, sizeof buf)) > 0)
		md5_update(&m, buf, r);
	close(fd);
	if (r < 0)
		return -1;
	md5_hex(&m, out);
	return 0;
}

/* ---- writing ---- */

static int pwrite_fd(int fd, const unsigned char *p, size_t n, off_t o)
{
	while (n) {
		ssize_t w = pwrite(fd, p, n, o);

		if (w <= 0)
			return -1;
		p += w; n -= (size_t)w; o += w;
	}
	return 0;
}

static int pread_fd(int fd, unsigned char *p, size_t n, off_t o)
{
	while (n) {
		ssize_t r = pread(fd, p, n, o);

		if (r <= 0)
			return -1;
		p += r; n -= (size_t)r; o += r;
	}
	return 0;
}

static void set_crc(struct copy *c)
{
	uint32_t v = crc32(c->buf + 4, COPY_SIZE - 4);

	c->buf[0] = v; c->buf[1] = v >> 8; c->buf[2] = v >> 16; c->buf[3] = v >> 24;
}

/* byte offset (in the copy buffer) and length (incl. NUL) of "name=...\0" */
static int find_var(const struct copy *c, const char *name, size_t *off, size_t *len)
{
	size_t nlen = strlen(name);
	const char *p = (const char *)c->buf + 4;
	const char *end = (const char *)c->buf + COPY_SIZE;

	while (p < end && *p) {
		const char *z = memchr(p, 0, end - p);

		if (!z)
			return -1;
		if (!strncmp(p, name, nlen) && p[nlen] == '=') {
			*off = (size_t)((const unsigned char *)p - c->buf);
			*len = (size_t)(z - p) + 1;
			return 0;
		}
		p = z + 1;
	}
	return 1;
}

/* end of the variable body (points at the first of the two terminator NULs) */
static size_t body_end(const struct copy *c)
{
	const char *p = (const char *)c->buf + 4;
	const char *end = (const char *)c->buf + COPY_SIZE;

	while (p < end && *p) {
		const char *z = memchr(p, 0, end - p);

		if (!z)
			return COPY_SIZE;
		p = z + 1;
	}
	return (size_t)((const unsigned char *)p - c->buf);
}

static int allowed_name(const char *name)
{
	if (strncmp(name, "linux_", 6))
		return 0;
	for (const char *p = name + 6; *p; p++)
		if (*p != '_' && (*p < 'a' || *p > 'z') && (*p < '0' || *p > '9'))
			return 0;
	return 1;
}

/*
 * linux_args: extra kernel parameters for the main system. U-Boot's hush expands
 * ${linux_args} inside the boot chain and parses the result again (cli_hush.c,
 * FLAG_REPARSING), so the value must not carry anything the shell could act on:
 * only [A-Za-z0-9_.,:=+/@-], words separated by single spaces (no quotes, ';', '$',
 * '\', '#', newlines, braces or other special characters). Parameters that the
 * boot chain, the slot and partition safety or the automatic recovery rely on are refused.
 */
#define ARGS_MAX	256		/* characters */
#define ARGS_MAX_WORDS	32		/* the chain's setenv has about 17 other words */
#define CMDLINE_MAX	2048		/* arm64 COMMAND_LINE_SIZE, including the NUL */
#define CMDLINE_MARGIN	64

static int args_char(char ch)
{
	return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') ||
	       (ch && strchr("_.,:=+/@-", ch));
}

static int key_char(char ch)
{
	return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') ||
	       ch == '_' || ch == '.' || ch == '-';
}

static const struct { const char *key; int prefix; const char *why; } denied[] = {
	{ "root", 0, "the boot chain chooses the root file system" },
	{ "rootfstype", 0, "the boot chain chooses the root file system" },
	{ "rootflags", 0, "the boot chain chooses the root file system" },
	{ "rootwait", 0, "the boot chain chooses the root file system" },
	{ "rootdelay", 0, "the boot chain chooses the root file system" },
	{ "nfsroot", 0, "the boot chain chooses the root file system" },
	{ "ro", 0, "the boot chain chooses the root file system" },
	{ "rw", 0, "the boot chain chooses the root file system" },
	{ "init", 0, "the boot chain's start-up (slot checks, snapshots) must run" },
	{ "rdinit", 0, "the boot chain's start-up (slot checks, snapshots) must run" },
	{ "initrd", 0, "the boot chain's start-up (slot checks, snapshots) must run" },
	{ "noinitrd", 0, "the boot chain's start-up (slot checks, snapshots) must run" },
	{ "console", 0, "the serial console is fixed (ttyS0, 921600 baud)" },
	{ "earlycon", 0, "the serial console is fixed (ttyS0, 921600 baud)" },
	{ "earlyprintk", 0, "the serial console is fixed (ttyS0, 921600 baud)" },
	{ "panic", 0, "the restart after a crash is part of the automatic recovery" },
	{ "nowatchdog", 0, "the restart after a crash is part of the automatic recovery" },
	{ "nosoftlockup", 0, "the restart after a crash is part of the automatic recovery" },
	{ "softlockup_panic", 0, "the restart after a crash is part of the automatic recovery" },
	{ "hardlockup_panic", 0, "the restart after a crash is part of the automatic recovery" },
	{ "sysctl.kernel.", 1, "kernel settings belong in /etc/sysctl.d (some are part of the automatic recovery)" },
	{ "mac", 0, "set by the boot chain" },
	{ "blkdevparts", 0, "the partition map is set by the boot chain (a wrong one could overwrite Android)" },
	{ "linux_", 1, "set by the boot chain (boot counter)" },
	{ "ml_", 1, "set by the boot chain" },
	{ "jmsc200a", 1, "reserved for this project" },
	{ "j", 1, "reserved for the boot chain (jboot, jroot, jkernel, jshell)" },	/* names without '.' */
	/* U-Boot shell words: never needed as kernel parameters */
	{ "if", 0, "U-Boot shell word" }, { "then", 0, "U-Boot shell word" },
	{ "else", 0, "U-Boot shell word" }, { "elif", 0, "U-Boot shell word" },
	{ "fi", 0, "U-Boot shell word" }, { "for", 0, "U-Boot shell word" },
	{ "while", 0, "U-Boot shell word" }, { "until", 0, "U-Boot shell word" },
	{ "do", 0, "U-Boot shell word" }, { "done", 0, "U-Boot shell word" },
	{ "case", 0, "U-Boot shell word" }, { "esac", 0, "U-Boot shell word" },
};

/* 0 if V is acceptable as linux_args; otherwise prints the reason and returns 1 */
static int check_args(const char *v)
{
	size_t n = strlen(v), words = 0;

	if (n > ARGS_MAX) {
		fprintf(stderr, "too long: %u characters (at most %d)\n", (unsigned)n, ARGS_MAX);
		return 1;
	}
	for (size_t i = 0; i < n; i++) {
		if (v[i] == ' ') {
			if (i == 0 || i == n - 1 || v[i + 1] == ' ') {
				fprintf(stderr, "separate the parameters by single spaces (no leading or trailing space)\n");
				return 1;
			}
		} else if (!args_char(v[i])) {
			if ((unsigned char)v[i] >= 0x21 && (unsigned char)v[i] <= 0x7e)
				fprintf(stderr, "character '%c' is not allowed (only letters, digits and _ . , : = + / @ -)\n", v[i]);
			else
				fprintf(stderr, "byte 0x%02x is not allowed (only letters, digits and _ . , : = + / @ -)\n", (unsigned char)v[i]);
			return 1;
		}
	}
	for (const char *p = v; *p; ) {
		size_t len = strcspn(p, " "), k = strcspn(p, "=");
		char key[64];

		if (k > len)
			k = len;
		if (++words > ARGS_MAX_WORDS) {
			fprintf(stderr, "too many parameters (at most %d)\n", ARGS_MAX_WORDS);
			return 1;
		}
		if (!key_char(*p) || *p == '_' || *p == '.' || *p == '-') {
			fprintf(stderr, "'%.*s': a parameter starts with a letter or digit\n", (int)len, p);
			return 1;
		}
		if (k >= sizeof key) {
			fprintf(stderr, "'%.*s': parameter name too long\n", (int)len, p);
			return 1;
		}
		/* the kernel treats '-' and '_' in names alike */
		for (size_t i = 0; i < k; i++) {
			if (!key_char(p[i])) {
				fprintf(stderr, "'%.*s': a parameter name has only letters, digits, '_', '.' and '-'\n", (int)len, p);
				return 1;
			}
			key[i] = p[i] == '-' ? '_' : (p[i] >= 'A' && p[i] <= 'Z') ? p[i] - 'A' + 'a' : p[i];
		}
		key[k] = 0;
		for (size_t d = 0; d < sizeof denied / sizeof denied[0]; d++) {
			size_t dl = strlen(denied[d].key);

			if (denied[d].prefix ? !strncmp(key, denied[d].key, dl) &&
					       (strcmp(denied[d].key, "j") || !strchr(key, '.'))
					     : !strcmp(key, denied[d].key)) {
				fprintf(stderr, "'%.*s' is not allowed: %s\n", (int)len, p, denied[d].why);
				return 1;
			}
		}
		p += len;
		if (*p == ' ')
			p++;
	}
	return 0;
}

/* other linux_* values: one word from the same safe set (they are expanded by the chain too) */
static int check_value(const char *name, const char *v)
{
	if (!strcmp(name, "linux_args"))
		return check_args(v);
	if (strlen(v) > 64) {
		fprintf(stderr, "value too long\n");
		return 1;
	}
	for (const char *p = v; *p; p++)
		if (!args_char(*p)) {
			fprintf(stderr, "value has a character that is not allowed (only letters, digits and _ . , : = + / @ -)\n");
			return 1;
		}
	return 0;
}

/* Replace one variable's value in both copies, byte-surgically (all other bytes
 * keep their positions, including any raw CR/LF inside other values).
 * Returns 0 on success, nonzero on error. */
static int splice_var(struct copy c[NCOPIES], const char *name, const char *value)
{
	char item[COPY_SIZE / 2];
	size_t off, len, bend;
	int n = snprintf(item, sizeof item, "%s=%s", name, value);

	if (n < 0 || (size_t)n >= sizeof item)
		return -1;
	n++;						/* include the NUL */

	for (int i = 0; i < NCOPIES; i++) {
		int r = find_var(&c[i], name, &off, &len);

		if (r < 0)
			return -1;
		if (r == 0) {				/* replace in place */
			bend = body_end(&c[i]);
			if (bend + (size_t)n - len > COPY_SIZE - 4 - 2)
				return -1;		/* would not fit */
			memmove(c[i].buf + off + n, c[i].buf + off + len, bend - (off + len));
			memcpy(c[i].buf + off, item, n);
			memset(c[i].buf + bend + n - len, 0, COPY_SIZE - 4 - (bend + n - len));
		} else {				/* append at the end of the body */
			bend = body_end(&c[i]);
			if (bend + (size_t)n + 2 > COPY_SIZE - 4)
				return -1;
			memcpy(c[i].buf + bend, item, n);
			memset(c[i].buf + bend + n, 0, COPY_SIZE - 4 - bend - n);
		}
		set_crc(&c[i]);
	}
	return 0;
}

/* write both copies and read them back; 0 = verified */
static int write_and_verify(int fd, const unsigned char *new0, const unsigned char *new1)
{
	unsigned char rb[COPY_SIZE];

	for (int i = 0; i < NCOPIES; i++)
		if (pwrite_fd(fd, i ? new1 : new0, COPY_SIZE, (off_t)i * COPY_SIZE))
			return -1;
	for (int i = 0; i < NCOPIES; i++) {
		if (pread_fd(fd, rb, COPY_SIZE, (off_t)i * COPY_SIZE))
			return -1;
		if (memcmp(rb, i ? new1 : new0, COPY_SIZE))
			return -1;
	}
	return 0;
}

/* jmsc200a-env set DEV NAME VALUE : change one linux_* variable on the device.
 * Both copies must have valid CRCs before; if they differ (vendor U-Boot's
 * saveenv during linux_boot updates copy 0 only), copy 0 is the current state
 * and copy 1 is re-synchronised from it. On readback mismatch the original
 * bytes are written back and verified. */
/* Open DEV read-write and load both copies (into c and orig) for a checked edit:
 * both CRCs must be valid; differing copies are re-synchronised from copy 0.
 * Returns the fd, or -1 (fd closed) with *rc set. */
static int open_for_edit(const char *dev, struct copy c[NCOPIES], struct copy orig[NCOPIES], int *rc)
{
	int fd = open(dev, O_RDWR | O_CLOEXEC);

	*rc = 2;
	if (fd < 0) {
		fprintf(stderr, "%s: %s\n", dev, strerror(errno));
		return -1;
	}
	for (int i = 0; i < NCOPIES; i++)
		if (pread_fd(fd, c[i].buf, COPY_SIZE, (off_t)i * COPY_SIZE)) {
			close(fd);
			return -1;
		}
	memcpy(orig, c, sizeof(struct copy) * NCOPIES);
	*rc = 1;
	for (int i = 0; i < NCOPIES; i++) {
		uint32_t stored = c[i].buf[0] | c[i].buf[1] << 8 | c[i].buf[2] << 16 | (uint32_t)c[i].buf[3] << 24;

		if (crc32(c[i].buf + 4, COPY_SIZE - 4) != stored) {
			fprintf(stderr, "copy %d has a bad CRC; refusing to write\n", i);
			close(fd);
			return -1;
		}
		c[i].crc_ok = walk(&c[i], NULL, NULL) >= 0;
	}
	if (memcmp(c[0].buf, c[1].buf, COPY_SIZE)) {
		/* The vendor U-Boot's saveenv during linux_boot only updates copy 0
		 * (the copy it boots from), leaving copy 1 at the last state we
		 * wrote. Both CRCs are valid, so copy 0 is the current state:
		 * apply the change to it and re-synchronise copy 1. (If copy 0
		 * were damaged, the CRC check above would have refused already.)
		 */
		const char *lock0 = get(&c[0], "lock");

		if (!lock0 || strcmp(lock0, UNLOCKED)) {
			fprintf(stderr, "copies differ and copy 0 is not unlocked; refusing to write\n");
			close(fd);
			return -1;
		}
		fprintf(stderr, "note: env copies differ (vendor U-Boot saves copy 0 only); using copy 0 and re-synchronising copy 1\n");
		memcpy(c[1].buf, c[0].buf, COPY_SIZE);
		c[1].crc_ok = c[0].crc_ok;
	}
	*rc = 0;
	return fd;
}

/* Write the edited copies (still unlocked), read them back; on mismatch restore the
 * original bytes. Closes fd. Returns 0 written, 1 refused/restored, 2 restore failed. */
static int commit_edit(int fd, struct copy c[NCOPIES], struct copy orig[NCOPIES])
{
	const char *lock = get(&c[0], "lock");

	if (!lock || strcmp(lock, UNLOCKED)) {
		fprintf(stderr, "new content would lose the unlock state; refusing\n");
		close(fd);
		return 1;
	}
	if (write_and_verify(fd, c[0].buf, c[1].buf)) {
		fprintf(stderr, "READBACK MISMATCH; restoring original bytes\n");
		if (write_and_verify(fd, orig[0].buf, orig[1].buf)) {
			fprintf(stderr, "RESTORE FAILED; do not reboot, investigate\n");
			close(fd);
			return 2;
		}
		fprintf(stderr, "original restored and verified\n");
		close(fd);
		return 1;
	}
	close(fd);
	return 0;
}

/* length of the main system's kernel command line with linux_args = ARGS (estimate from
 * the chain's variables; mac and the slot name have fixed lengths) */
static size_t main_cmdline_len(const struct copy *c, const char *args)
{
	const char *ma = get(c, "ml_args"), *mp = get(c, "ml_parts");

	if (!ma || !mp)
		return 0;
	/* "ML_ARGS ML_PARTS mac=xx:xx:xx:xx:xx:xx jboot=boot_a linux_tries=N ARGS" */
	return strlen(ma) + 1 + strlen(mp) + 1 + 21 + 1 + 12 + 1 + 13 + 1 + strlen(args);
}

static int cmd_set(const char *dev, const char *name, const char *value)
{
	static struct copy c[NCOPIES], orig[NCOPIES];
	int fd, rc;

	if (!allowed_name(name)) {
		fprintf(stderr, "refusing: only linux_* variables may be changed\n");
		return 2;
	}
	if (check_value(name, value)) {
		fprintf(stderr, "refusing to set %s\n", name);
		return 1;
	}
	fd = open_for_edit(dev, c, orig, &rc);
	if (fd < 0)
		return rc;
	if (!strcmp(name, "linux_args") && *value) {
		size_t l = main_cmdline_len(&c[0], value);

		if (!l) {
			fprintf(stderr, "no Linux boot chain (ml_args, ml_parts) in this env; refusing\n");
			close(fd);
			return 1;
		}
		if (l + 1 + CMDLINE_MARGIN > CMDLINE_MAX) {
			fprintf(stderr, "the kernel command line would be too long (%u of %d characters)\n",
				(unsigned)l, CMDLINE_MAX - 1 - CMDLINE_MARGIN);
			close(fd);
			return 1;
		}
	}
	if (splice_var(c, name, value)) {
		fprintf(stderr, "cannot set %s (not found/insert failed/too large)\n", name);
		close(fd);
		return 1;
	}
	rc = commit_edit(fd, c, orig);
	if (rc)
		return rc;
	printf("%s=%s (both copies written and verified)\n", name, value);
	return 0;
}

/* jmsc200a-env write DEV IMG CUR_MD5 : write a PC-built full env image.
 * CUR_MD5 is the md5 of the live device the image was built from; if the
 * device changed since, abort (rebuild from a fresh dump). */
static int cmd_write(const char *dev, const char *img, const char *cur_md5)
{
	unsigned char *live = malloc(DEV_SIZE), *image = malloc(DEV_SIZE), *rb = malloc(DEV_SIZE);
	char md[33];
	int fd = -1, fdi = -1;
	int rc = 2;

	if (!live || !image || !rb)
		return 2;
	if (md5_file(dev, md) || strcmp(md, cur_md5)) {
		fprintf(stderr, "ABORT: live env md5 %s != expected %s (env changed; rebuild)\n", md, cur_md5);
		goto out;
	}
	if (md5_file(img, md)) {
		fprintf(stderr, "ABORT: cannot read %s\n", img);
		goto out;
	}
	printf("image md5: %s\n", md);
	fdi = open(img, O_RDONLY | O_CLOEXEC);
	fd = open(dev, O_RDWR | O_CLOEXEC);
	if (fdi < 0 || fd < 0) {
		fprintf(stderr, "open failed: %s\n", strerror(errno));
		goto out;
	}
	if (pread_fd(fdi, image, DEV_SIZE, 0) || pread_fd(fd, live, DEV_SIZE, 0))
		goto out;
	/* the image must be a sane env: both CRCs ok, copies identical, unlocked */
	{
		struct copy t[NCOPIES];

		memcpy(t[0].buf, image, COPY_SIZE);
		memcpy(t[1].buf, image + COPY_SIZE, COPY_SIZE);
		for (int i = 0; i < NCOPIES; i++) {
			uint32_t stored = t[i].buf[0] | t[i].buf[1] << 8 | t[i].buf[2] << 16 | (uint32_t)t[i].buf[3] << 24;

			if (crc32(t[i].buf + 4, COPY_SIZE - 4) != stored) {
				fprintf(stderr, "ABORT: image copy %d has a bad CRC\n", i);
				goto out;
			}
		}
		if (memcmp(t[0].buf, t[1].buf, COPY_SIZE)) {
			fprintf(stderr, "ABORT: image copies differ\n");
			goto out;
		}
		{
			const char *lock = get(&t[0], "lock");

			if (!lock || strcmp(lock, UNLOCKED)) {
				fprintf(stderr, "ABORT: image is not an unlocked env\n");
				goto out;
			}
		}
	}
	if (pwrite_fd(fd, image, DEV_SIZE, 0)) {
		fprintf(stderr, "write failed: %s\n", strerror(errno));
		goto out;
	}
	if (pread_fd(fd, rb, DEV_SIZE, 0) || memcmp(rb, image, DEV_SIZE)) {
		fprintf(stderr, "READBACK MISMATCH; restoring original\n");
		if (pwrite_fd(fd, live, DEV_SIZE, 0) ||
		    pread_fd(fd, rb, DEV_SIZE, 0) || memcmp(rb, live, DEV_SIZE)) {
			fprintf(stderr, "RESTORE FAILED; do not reboot, investigate\n");
			goto out;
		}
		fprintf(stderr, "original restored and verified\n");
		goto out;
	}
	printf("env written and verified\n");
	rc = 0;
out:
	if (fd >= 0) close(fd);
	if (fdi >= 0) close(fdi);
	free(live); free(image); free(rb);
	return rc;
}

/* Native boot chain: must match tools/env-reference/mknative_env.py exactly. */
#define ML_READ_SIZE	0x1800000
#define ML_DTB_OFF	0x3000000
#define ML_FB_DTB_OFF	0x3400000
/*
 * Inactive boot partition: 0 = fallback mainline image (the release kernel, used for the rescue
 * system and the third main-system attempt), 24 MiB = current mainline image
 * (kernel updates go here), 48 MiB = device tree of the current image (updated with it),
 * 52 MiB = device tree of the fallback image (never updated). Each kernel boots with its own
 * device tree; if the one read has no valid header, the 48 MiB one is used. No vendor kernel.
 */
static const char LINUX_BOOT[] =
	"if test \"${linux_off}\" = \"1\"; then echo linux_boot: off; else "
	"if test \"${linux_tries}\" = \"4\"; then echo linux_boot: failed 3x plus rescue, booting Android; else "
	"if test \"${linux_tries}\" = \"3\"; then setenv linux_tries 4; setenv linux_root jroot=cache; setenv linux_img 0x0; "
	"else if test \"${linux_tries}\" = \"2\"; then setenv linux_tries 3; setenv linux_root; setenv linux_img 0x0; "
	"else if test \"${linux_tries}\" = \"1\"; then setenv linux_tries 2; setenv linux_root; setenv linux_img 0x1800000; "
	"else setenv linux_tries 1; setenv linux_root; setenv linux_img 0x1800000; fi; fi; fi; "
	"if test \"${linux_next}\" = \"rescue\"; then setenv linux_root jroot=cache; setenv linux_img 0x0; setenv linux_next; fi; "
	"if fdt addr ${dtb_mem_addr}; then else run common_dtb_load; fi; "
	"if test \"${outputmode}\" = \"576cvbs\"; then setenv outputmode 1080p60hz; setenv hdmimode 1080p60hz; setenv vout_init enable; fi; "
	"run storeargs; saveenv; run mainline_boot; "
	"echo linux_boot: returned, booting Android; fi; fi;";
static const char ML_ARGS[] =
	"console=ttyS0,921600n8 rw panic=10 loglevel=7 clk_ignore_unused pd_ignore_unused "
	"coherent_pool=2M softlockup_panic=1 hardlockup_panic=1 "
	"sysctl.kernel.panic_on_rcu_stall=1 "
	"jkernel=mainline";
/*
 * Extra kernel parameters (linux_args) are appended for the main system only: the rescue
 * system (linux_root=jroot=cache) never gets them, so a bad parameter cannot block the
 * recovery. "x${linux_root}" = "x" stays false for the rescue system even if a U-Boot shell
 * dropped empty words. If this setenv fails (e.g. too many words), bootargs keep the
 * standard line and the main system starts without the extra parameters.
 */
static const char ML_ARGS_STEP[] =
	"if test \"x${linux_root}\" = \"x\"; then setenv bootargs ${bootargs} ${linux_args}; fi; ";

/* mainline_boot for the inactive boot partition BOOT; with_args 0 = the beta3 chain */
static void mainline_boot_str(char *out, size_t n, const char *boot, int with_args)
{
	snprintf(out, n,
		 "setenv linux_dtb %#x; if test \"${linux_img}\" = \"0x0\"; then setenv linux_dtb %#x; fi; "
		 "if store read ${dtb_mem_addr} %s ${linux_dtb} 0x40000; then "
		 "if fdt addr ${dtb_mem_addr}; then else store read ${dtb_mem_addr} %s %#x 0x40000; fi; "
		 "if store read ${loadaddr_kernel} %s ${linux_img} %#x; then "
		 "fdt addr ${dtb_mem_addr}; "
		 "setenv bootargs ${ml_args} ${ml_parts} mac=${mac} ${linux_root} jboot=%s linux_tries=${linux_tries}; "
		 "%s"
		 "bootm ${loadaddr_kernel}; fi; fi; "
		 "echo mainline_boot: returned, reloading vendor dtb; run common_dtb_load; run storeargs;",
		 ML_DTB_OFF, ML_FB_DTB_OFF, boot, boot, ML_DTB_OFF, boot, ML_READ_SIZE, boot,
		 with_args ? ML_ARGS_STEP : "");
}

/* jmsc200a-env upgrade-chain DEV : give a beta3 installation the current boot chain.
 * Only the exact beta3 chain (bootcmd, linux_boot and the paired device tree mainline_boot
 * for this box's inactive slot) is replaced; mainline_boot is the only variable changed.
 * Same checks as set: both CRCs, unlocked, both copies written, readback, restore. */
static int cmd_upgrade_chain(const char *dev)
{
	static struct copy c[NCOPIES], orig[NCOPIES];
	char old[1024], cur[1024];
	const char *boot, *mb, *lb, *bc;
	int fd, rc;

	fd = open_for_edit(dev, c, orig, &rc);
	if (fd < 0)
		return rc;
	boot = inactive_boot(c);
	mb = get(&c[0], "mainline_boot");
	lb = get(&c[0], "linux_boot");
	bc = get(&c[0], "bootcmd");
	if (!boot) {
		fprintf(stderr, "missing, locked or inconsistent slot information; refusing\n");
		close(fd);
		return 1;
	}
	mainline_boot_str(old, sizeof old, boot, 0);
	mainline_boot_str(cur, sizeof cur, boot, 1);
	if (mb && !strcmp(mb, cur) && lb && !strcmp(lb, LINUX_BOOT)) {
		close(fd);
		printf("boot chain: already current (kernel parameters supported)\n");
		return 0;
	}
	if (!mb || strcmp(mb, old) || !lb || strcmp(lb, LINUX_BOOT) ||
	    !bc || strcmp(bc, "run linux_boot; run storeboot")) {
		fprintf(stderr, "this is not the boot chain of a beta3 installation (paired device trees);\n"
				"refusing to change it: install the current release with the installer instead\n");
		close(fd);
		return 1;
	}
	if (splice_var(c, "mainline_boot", cur)) {
		fprintf(stderr, "cannot replace mainline_boot (too large)\n");
		close(fd);
		return 1;
	}
	rc = commit_edit(fd, c, orig);
	if (rc)
		return rc;
	printf("boot chain upgraded: mainline_boot now passes linux_args to the main system (%u -> %u characters; both copies written and verified)\n",
	       (unsigned)strlen(old), (unsigned)strlen(cur));
	return 0;
}

/* jmsc200a-env native DEV OUT ML_PARTS_FILE [--tries N]
 * Build the new 8 MiB env image on the box from the unit's own live env, so the
 * PC never needs Python or a per-architecture binary. Preserves every byte past
 * the two copies. */
static int cmd_native(int argc, char **argv)
{
	unsigned char *live = NULL, *out = NULL, *rb = NULL;
	static struct copy c[NCOPIES];
	const char *dev = argv[2], *outpath = argv[3], *mlparts_file = argv[4];
	const char *tries = "0";
	char mlparts[1024], mainline_boot[1024], triesbuf[8];
	char update_saved[2048];
	int have_update_saved = 0;
	int fd = -1, ofd = -1, rc = 2;

	if (argc == 7 && !strcmp(argv[5], "--tries"))
		tries = argv[6];
	else if (argc != 5) {
		fprintf(stderr, "usage: %s native DEV OUT ML_PARTS_FILE [--tries N]\n", argv[0]);
		return 2;
	}
	if (strcmp(tries, "0") && strcmp(tries, "1") && strcmp(tries, "2") && strcmp(tries, "3")) {
		fprintf(stderr, "tries must be 0-3\n");
		return 2;
	}
	/* ml_parts file: exactly one non-empty line, "blkdevparts=..." */
	{
		FILE *f = fopen(mlparts_file, "rb");
		size_t n;

		if (!f) {
			fprintf(stderr, "%s: %s\n", mlparts_file, strerror(errno));
			return 2;
		}
		n = fread(mlparts, 1, sizeof mlparts - 1, f);
		fclose(f);
		while (n && (mlparts[n - 1] == '\n' || mlparts[n - 1] == '\r'))
			n--;
		mlparts[n] = 0;
		if (n < 20 || n >= 1023 || strncmp(mlparts, "blkdevparts=mmcblk", 18) ||
		    mlparts[18] < '0' || mlparts[18] > '9') {
			fprintf(stderr, "%s: not a valid blkdevparts=... line\n", mlparts_file);
			return 2;
		}
		for (size_t i = 0; i < n; i++) {
			if (mlparts[i] < 0x20 || mlparts[i] == 0x7f) {
				fprintf(stderr, "%s: control byte in blkdevparts line\n", mlparts_file);
				return 2;
			}
		}
	}
	snprintf(triesbuf, sizeof triesbuf, "%s", tries);

	live = malloc(DEV_SIZE);
	out = malloc(DEV_SIZE);
	rb = malloc(DEV_SIZE);
	if (!live || !out || !rb) {
		fprintf(stderr, "out of memory\n");
		goto out;
	}
	fd = open(dev, O_RDONLY | O_CLOEXEC);
	if (fd < 0) {
		fprintf(stderr, "%s: %s\n", dev, strerror(errno));
		goto out;
	}
	if (pread_fd(fd, live, DEV_SIZE, 0)) {
		fprintf(stderr, "%s: cannot read %u bytes\n", dev, DEV_SIZE);
		goto out;
	}
	close(fd);
	fd = -1;
	for (int i = 0; i < NCOPIES; i++) {
		memcpy(c[i].buf, live + (size_t)i * COPY_SIZE, COPY_SIZE);
		uint32_t stored = c[i].buf[0] | c[i].buf[1] << 8 | c[i].buf[2] << 16 | (uint32_t)c[i].buf[3] << 24;
		if (crc32(c[i].buf + 4, COPY_SIZE - 4) != stored) {
			fprintf(stderr, "ABORT: live env copy %d has a bad CRC\n", i);
			goto out;
		}
		c[i].crc_ok = walk(&c[i], NULL, NULL) >= 0;
	}
	const char *boot = inactive_boot(c);
	if (!boot) {
		fprintf(stderr, "ABORT: missing, locked or inconsistent slot information\n");
		goto out;
	}
	for (char s = 'a'; s <= 'b'; s++) {
		char name[] = "(boot_a)";
		name[6] = s;
		const char *p = strstr(mlparts, name);
		if (!p || strstr(p + 1, name))
			goto bad_parts;
		p += strlen(name);
		if (s != boot[5]) {
			if (strncmp(p, "ro", 2))
				goto bad_parts;
			p += 2;
		}
		if (!*p || *p == ',')
			continue;
bad_parts:
		fprintf(stderr, "ABORT: boot partition map disagrees with active slot\n");
		goto out;
	}
	mainline_boot_str(mainline_boot, sizeof mainline_boot, boot, 1);
	if (memcmp(c[0].buf, c[1].buf, COPY_SIZE)) {
		const char *lock0 = get(&c[0], "lock");

		if (!lock0 || strcmp(lock0, UNLOCKED)) {
			fprintf(stderr, "ABORT: env copies differ and copy 0 is not unlocked\n");
			goto out;
		}
		fprintf(stderr, "note: env copies differ (vendor U-Boot saves copy 0 only); using copy 0 and re-synchronising copy 1\n");
		memcpy(c[1].buf, c[0].buf, COPY_SIZE);
	}
	{
		const char *lock = get(&c[0], "lock");

		if (!lock || strcmp(lock, UNLOCKED)) {
			fprintf(stderr, "ABORT: live env is not unlocked (lock must be %s)\n", UNLOCKED);
			goto out;
		}
		static const char *need[] = { "storeboot", "common_dtb_load", "storeargs" };

		for (int i = 0; i < 3; i++)
			if (!get(&c[0], need[i])) {
				fprintf(stderr, "ABORT: live env has no %s (unexpected boot chain)\n", need[i]);
				goto out;
			}
		const char *lk = get(&c[0], "loadaddr_kernel");
		const char *dt = get(&c[0], "dtb_mem_addr");

		if (!lk || strcmp(lk, "0x3080000") || !dt || strcmp(dt, "0x1000000")) {
			fprintf(stderr, "ABORT: unexpected loadaddr_kernel/dtb_mem_addr\n");
			goto out;
		}
		/* the one-shot test chain must not stay armed */
		const char *uo = get(&c[0], "update_orig");

		if (uo && strlen(uo) < sizeof update_saved) {
			strcpy(update_saved, uo);
			have_update_saved = 1;
		}
	}
	/* both copies start identical, then receive the same edits */
	if (splice_var(c, "bootcmd", "run linux_boot; run storeboot") ||
	    splice_var(c, "linux_boot", LINUX_BOOT) ||
	    splice_var(c, "mainline_boot", mainline_boot) ||
	    splice_var(c, "ml_args", ML_ARGS) ||
	    splice_var(c, "ml_parts", mlparts) ||
	    splice_var(c, "linux_tries", triesbuf) ||
	    splice_var(c, "linux_args", "") ||		/* a fresh installation starts without extra parameters */
	    (have_update_saved && splice_var(c, "update", update_saved))) {
		fprintf(stderr, "cannot build env (one variable is too large to fit)\n");
		goto out;
	}
	{
		const char *lock = get(&c[0], "lock");
		const char *bc = get(&c[0], "bootcmd");

		if (!lock || strcmp(lock, UNLOCKED) || !bc || strcmp(bc, "run linux_boot; run storeboot")) {
			fprintf(stderr, "internal check failed on the new env\n");
			goto out;
		}
	}
	memcpy(out, live, DEV_SIZE);
	memcpy(out, c[0].buf, COPY_SIZE);
	memcpy(out + COPY_SIZE, c[1].buf, COPY_SIZE);
	ofd = open(outpath, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
	if (ofd < 0 || pwrite_fd(ofd, out, DEV_SIZE, 0)) {
		fprintf(stderr, "%s: %s\n", outpath, strerror(errno));
		if (ofd >= 0) close(ofd);
		goto out;
	}
	close(ofd);
	ofd = -1;
	/* verify the file written */
	fd = open(outpath, O_RDONLY | O_CLOEXEC);
	if (fd < 0 || pread_fd(fd, rb, DEV_SIZE, 0) || memcmp(rb, out, DEV_SIZE)) {
		fprintf(stderr, "%s: readback mismatch after write\n", outpath);
		unlink(outpath);
		goto out;
	}
	close(fd);
	fd = -1;
	printf("native env written: %s (ml_parts %u chars, linux_tries=%s, lock=%s)\n",
	       outpath, (unsigned)strlen(mlparts), triesbuf, UNLOCKED);
	rc = 0;
out:
	if (fd >= 0) close(fd);
	if (ofd >= 0) close(ofd);
	free(live);
	free(out);
	free(rb);
	return rc;
}

int main(int argc, char **argv)
{
	static struct copy c[NCOPIES];

	crc_init();
	if (argc >= 2 && !strcmp(argv[1], "native"))
		return cmd_native(argc, argv);
	if (argc == 3 && !strcmp(argv[1], "args-check"))
		return check_args(argv[2]);
	if (argc == 3 && !strcmp(argv[1], "upgrade-chain"))
		return cmd_upgrade_chain(argv[2]);

	if (argc < 3) {
		fprintf(stderr, "usage: %s check|dump|get|inactive DEV|IMG [NAME]\n"
				"       %s set DEV NAME VALUE\n"
				"       %s write DEV IMG CUR_MD5\n"
				"       %s native DEV OUT ML_PARTS_FILE [--tries N]\n"
				"       %s args-check VALUE\n"
				"       %s upgrade-chain DEV\n",
				argv[0], argv[0], argv[0], argv[0], argv[0], argv[0]);
		return 2;
	}
	if (read_all(argv[2], c))
		return 2;
	for (int i = 0; i < NCOPIES; i++) {
		uint32_t stored = c[i].buf[0] | c[i].buf[1] << 8 |
				  c[i].buf[2] << 16 | (uint32_t)c[i].buf[3] << 24;

		c[i].crc_ok = crc32(c[i].buf + 4, COPY_SIZE - 4) == stored;
		c[i].nvars = walk(&c[i], NULL, NULL);
		if (c[i].nvars < 0)
			c[i].crc_ok = 0;
	}

	if (!strcmp(argv[1], "check"))
		return cmd_check(c);
	if (!strcmp(argv[1], "inactive") && argc == 3) {
		const char *boot = inactive_boot(c);
		if (!boot)
			return 1;
		puts(boot);
		return 0;
	}

	if (!strcmp(argv[1], "set") && argc == 5)
		return cmd_set(argv[2], argv[3], argv[4]);

	if (!strcmp(argv[1], "write") && argc == 5)
		return cmd_write(argv[2], argv[3], argv[4]);

	const struct copy *u = in_use(c);

	if (!u) {
		fprintf(stderr, "no copy with a valid CRC\n");
		return 1;
	}
	if (!strcmp(argv[1], "dump")) {
		walk(u, print_fn, NULL);
		return 0;
	}
	if (!strcmp(argv[1], "get") && argc == 4) {
		const char *v = get(u, argv[3]);

		if (!v)
			return 1;
		puts(v);
		return 0;
	}
	fprintf(stderr, "unknown command\n");
	return 2;
}
