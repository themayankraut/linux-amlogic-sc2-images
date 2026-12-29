# SPDX-License-Identifier: GPL-2.0-only
# JMSC200A Linux installer for Windows. Start it with install.bat (double-click).
#   install.ps1 [-Serial SERIAL] [-RootJar PATH] [-Action install|check|restore|diagnose]
# Everything the box runs is in .\box; the images are in .\images. Nothing is
# downloaded except, if you agree, Google's adb (Android platform tools).
param(
	[string]$Serial = "",
	[string]$RootJar = "",
	[ValidateSet("", "install", "check", "restore", "diagnose")][string]$Action = "",
	[switch]$DryRun = $false
)
$ErrorActionPreference = "Stop"
Set-StrictMode -Version 2
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $Here
$Version = (Get-Content "$Here\VERSION" -ErrorAction SilentlyContinue | Select-Object -First 1)
if (-not $Version) { $Version = "dev" }
$D = "/data/local/tmp/jmsc200a"
$Utf8 = New-Object System.Text.UTF8Encoding($false)
$script:Adb = $null
$script:RootMode = $null
$LogFile = Join-Path $Here ("install-log-{0:yyyyMMdd-HHmmss}.txt" -f (Get-Date))

function Say([string]$m, [string]$c = "Gray") { Write-Host $m -ForegroundColor $c; Add-Content -Path $LogFile -Value $m -Encoding UTF8 }
function Head([string]$m) { Say ""; Say "=== $m" "Cyan" }
function Ok([string]$m) { Say "  OK  $m" "Green" }
function Warn([string]$m) { Say "  !   $m" "Yellow" }
function Die([string]$m) { Say ""; Say "STOPPED: $m" "Red"; Say "Nothing more was changed. The log is in $LogFile" "Red"; exit 1 }
function Read-In([string]$q, [switch]$Secret) {
	# keyboard normally; standard input when it is redirected (scripted installs)
	if ([Console]::IsInputRedirected) {
		Write-Host "$($q): " -NoNewline
		$a = [Console]::In.ReadLine()
		if ($null -eq $a) { Die "no more input" }
		Write-Host $(if ($Secret) { "********" } else { $a })
		return $a
	}
	if ($Secret) {
		$ss = Read-Host $q -AsSecureString
		return [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($ss))
	}
	return (Read-Host $q)
}
function Ask([string]$q) { $a = Read-In $q; Add-Content -Path $LogFile -Value "$q -> $a" -Encoding UTF8; return $a }
function YesNo([string]$q) { while ($true) { $a = (Ask "$q [y/n]").Trim().ToLower(); if ($a -in "y", "yes") { return $true }; if ($a -in "n", "no") { return $false } } }

function Show-Warning {
	Say ""
	Say "  +-----------------------------------------------------------------------+" "Yellow"
	Say "  |  FLASH AT YOUR OWN RISK                                               |" "Yellow"
	Say "  |  This changes the software on the box's internal storage. A mistake,  |" "Yellow"
	Say "  |  a power cut or an unknown bug can leave the box unable to start,     |" "Yellow"
	Say "  |  possibly for good. The author is NOT responsible for any damage,     |" "Yellow"
	Say "  |  bricked device or lost data. There is NO warranty (LICENSE, 11-12).  |" "Yellow"
	Say "  |  Use only a box you own and can afford to lose (not a rented one).    |" "Yellow"
	Say "  |  Tested on the author's own JMSC200A units only.                      |" "Yellow"
	Say "  |  Installing ERASES Android's user data (apps, logins, files).         |" "Yellow"
	Say "  +-----------------------------------------------------------------------+" "Yellow"
}

# ---------------------------------------------------------------- release files
function Test-Release {
	Head "Checking the downloaded files"
	if (-not (Test-Path "$Here\SHA256SUMS")) { Die "SHA256SUMS missing: unpack the whole zip into one folder" }
	$bad = 0; $n = 0
	foreach ($line in Get-Content "$Here\SHA256SUMS") {
		if ($line -notmatch '^([0-9a-f]{64})\s+\*?(.+)$') { continue }
		$want = $Matches[1]; $f = Join-Path $Here ($Matches[2] -replace '/', '\'); $n++
		if (-not (Test-Path $f)) { Warn "missing: $($Matches[2])"; $bad++; continue }
		$have = (Get-FileHash $f -Algorithm SHA256).Hash.ToLower()
		if ($have -ne $want) { Warn "damaged: $($Matches[2])"; $bad++ }
	}
	if ($bad -gt 0 -or $n -lt 10) { Die "the release files are incomplete or damaged. Download the zip again and unpack it completely." }
	Ok "all $n files are intact (version $Version)"
}

# ---------------------------------------------------------------- adb
function Find-Adb {
	$c = Get-Command adb.exe -ErrorAction SilentlyContinue
	if ($c) { return $c.Source }
	$local = Join-Path $Here "platform-tools\adb.exe"
	if (Test-Path $local) { return $local }
	return $null
}

function Get-Adb {
	$a = Find-Adb
	if ($a) { $script:Adb = $a; return }
	Head "adb (Android platform tools) is needed"
	Say "  adb is Google's tool to talk to Android over USB or the network."
	if (-not (YesNo "  Download it now from dl.google.com into this folder?")) {
		Die "install adb (Android SDK platform tools) and run the installer again"
	}
	$zip = Join-Path $env:TEMP "platform-tools-latest-windows.zip"
	[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
	Invoke-WebRequest -UseBasicParsing -Uri "https://dl.google.com/android/repository/platform-tools-latest-windows.zip" -OutFile $zip
	Expand-Archive -Path $zip -DestinationPath $Here -Force
	Remove-Item $zip -Force
	$script:Adb = Find-Adb
	if (-not $script:Adb) { Die "adb download failed" }
	Ok "adb installed in $Here\platform-tools"
}

function Adb {
	# runs adb for the selected box, returns the output lines as strings
	$a = @()
	if ($script:Serial) { $a += "-s", $script:Serial }
	# adb shell must never read the installer's input (it would eat the answers)
	if ($args.Count -gt 0 -and $args[0] -eq "shell") { $a += "shell", "-n"; $a += $args[1..($args.Count - 1)] } else { $a += $args }
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	$out = & $script:Adb @a 2>&1 | ForEach-Object { "$_" }
	$script:AdbRc = $LASTEXITCODE
	$ErrorActionPreference = $old
	return $out
}

function Select-Box {
	Head "Connecting to the box"
	Say "  On the box: Settings > Device Preferences > About > tap 'Build' 7 times,"
	Say "  then Settings > Device Preferences > Developer options > USB debugging ON."
	Say "  Connect the box with a USB cable (USB port of the box to the PC),"
	Say "  or type the box's IP address to use network debugging."
	while ($true) {
		$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
		$lines = & $script:Adb devices 2>&1 | ForEach-Object { "$_" } | Select-Object -Skip 1 | Where-Object { $_ -match '\S' }
		$ErrorActionPreference = $old
		$devs = @($lines | ForEach-Object { $p = $_ -split '\s+'; [pscustomobject]@{ Serial = $p[0]; State = $p[1] } })
		if ($Serial) { $devs = @($devs | Where-Object { $_.Serial -eq $Serial }) }
		$ready = @($devs | Where-Object { $_.State -eq "device" })
		if (@($devs | Where-Object { $_.State -eq "unauthorized" }).Count -gt 0) {
			Warn "the box asks for permission: choose 'Always allow from this computer' and OK on the TV"
		}
		if ($ready.Count -eq 1) { $script:Serial = $ready[0].Serial; break }
		if ($ready.Count -gt 1) {
			Say "  More than one Android device is connected:"
			for ($i = 0; $i -lt $ready.Count; $i++) { Say ("   {0}) {1}" -f ($i + 1), $ready[$i].Serial) }
			$k = [int](Ask "  Which one is the JMSC200A (number)?") - 1
			if ($k -ge 0 -and $k -lt $ready.Count) { $script:Serial = $ready[$k].Serial; break }
			continue
		}
		$a = (Ask "  No box found. Press Enter to look again, type an IP address, or q to quit").Trim()
		if ($a -eq "q") { exit 1 }
		if ($a -match '^\d{1,3}(\.\d{1,3}){3}(:\d+)?$') {
			$t = $a; if ($t -notmatch ':') { $t = "$($t):5555" }
			& $script:Adb connect $t | Out-Null
		}
	}
	$m = (Adb shell getprop ro.product.model | Select-Object -First 1).Trim()
	Ok "connected: $($script:Serial) ($m)"
	if ($m -ne "JMSC200A") { Die "this device is '$m', not a JMSC200A. Only the JMSC200A is supported." }
}

# ---------------------------------------------------------------- root
function Find-Root {
	Head "Root access"
	$o = (Adb shell id -u | Select-Object -First 1).Trim()
	if ($o -eq "0") { $script:RootMode = "direct"; Ok "adb runs as root"; return }
	$jarPath = ""
	if ($RootJar) {
		if (-not (Test-Path $RootJar)) { Die "-RootJar file not found: $RootJar" }
		$jarPath = $RootJar
	} elseif (Test-Path "$Here\rootshell2.jar") {
		$jarPath = "$Here\rootshell2.jar"
	}
	if ($jarPath) {
		Adb push $jarPath "/data/local/tmp/jmsc200a-root.jar" | Out-Null
		$o = (Adb shell "CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'id -u'" | Select-Object -First 1)
		if ($o -and $o.Trim() -eq "0") { $script:RootMode = "jar"; Ok "root through rootshell2.jar"; return }
		Warn "rootshell2.jar found but did not provide root"
	} else {
		$o = (Adb shell "[ -f /data/local/tmp/rootshell2.jar ] && echo found" | Select-Object -First 1)
		if ($o -and $o.Trim() -eq "found") {
			Adb shell "cp /data/local/tmp/rootshell2.jar /data/local/tmp/jmsc200a-root.jar" | Out-Null
			$o = (Adb shell "CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'id -u'" | Select-Object -First 1)
			if ($o -and $o.Trim() -eq "0") { $script:RootMode = "jar"; Ok "root through rootshell2.jar (on device)"; return }
			Warn "rootshell2.jar found on device but did not provide root"
		}
	}
	$o = (Adb shell "su -c 'id -u' 2>/dev/null" | Select-Object -First 1)
	if ($o -and $o.Trim() -eq "0") { $script:RootMode = "su"; Ok "root through su (Magisk)"; return }
	Say ""
	Say "  No root access. The installer needs administrative (root) access on the box."
	Say "  Two methods are supported (set up one of them before running the installer):"
	Say ""
	Say "  Option A: rootshell2.jar"
	Say "    Place rootshell2.jar in the installer folder (next to install.bat),"
	Say "    or push it to the box: adb push rootshell2.jar /data/local/tmp/"
	Say ""
	Say "  Option B: Magisk"
	Say "    Install Magisk on the box and allow root access when prompted on the TV."
	Say "    The installer uses 'su' for root."
	Die "no root access (see the two options above)"
}

function Invoke-Root([string]$Script, [switch]$Quiet) {
	# runs a shell script as root on the box, streams its output, returns all lines
	$tmp = [IO.Path]::GetTempFileName()
	[IO.File]::WriteAllText($tmp, ($Script -replace "`r", ""), $Utf8)
	Adb shell "mkdir -p $D" | Out-Null
	Adb push $tmp "$D/_run.sh" | Out-Null
	Remove-Item $tmp -Force
	switch ($script:RootMode) {
		"direct" { $cmd = "sh $D/_run.sh" }
		"su" { $cmd = "su -c 'sh $D/_run.sh'" }
		"jar" { $cmd = "CLASSPATH=/data/local/tmp/jmsc200a-root.jar /system/bin/app_process / RootShell2 -c 'sh $D/_run.sh'" }
	}
	$a = @(); if ($script:Serial) { $a += "-s", $script:Serial }
	$a += "shell", "-n", $cmd
	$all = New-Object System.Collections.Generic.List[string]
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	& $script:Adb @a 2>&1 | ForEach-Object {
		$l = "$_"
		$all.Add($l)
		Add-Content -Path $LogFile -Value "  | $l" -Encoding UTF8
		if (-not $Quiet) {
			$col = "Gray"
			if ($l -match '^(FAIL|BAD|STAGE1 ABORT|ABORT)') { $col = "Red" } elseif ($l -match '^(WARN|  NOTE)') { $col = "Yellow" } elseif ($l -match '^(PASS|ok |==)') { $col = "Green" }
			Write-Host "  | $l" -ForegroundColor $col
		}
	}
	$ErrorActionPreference = $old
	return $all
}

# ---------------------------------------------------------------- steps
function Step-Check {
	Head "Checking the box (read-only)"
	Adb shell "mkdir -p $D" | Out-Null
	Adb push "$Here\box\jmsc200a-env" "$D/jmsc200a-env" | Out-Null
	Adb push "$Here\box\slot.sh" "$D/slot.sh" | Out-Null
	if ($script:AdbRc -ne 0) { Die "copying slot helper failed" }
	Adb push "$Here\box\check.sh" "$D/check.sh" | Out-Null
	$out = Invoke-Root "chmod 755 $D/jmsc200a-env; sh $D/check.sh $D"
	if (-not ($out -match '^RESULT: PASS')) { Die "the box did not pass the check (see the FAIL lines above)" }
	Ok "the box passed the check"
}

function Get-BoxSerial {
	$s = (Adb shell getprop ro.serialno | Select-Object -First 1).Trim()
	if (-not $s) { $s = $script:Serial }
	return ($s -replace '[^A-Za-z0-9_-]', '_')
}

function Test-Backup([string]$Dir) {
	$sums = Join-Path $Dir "SHA256SUMS"
	if (-not (Test-Path $sums)) { return $false }
	$n = 0
	$verified = @{}
	foreach ($line in Get-Content $sums) {
		if ($line -notmatch '^([0-9a-f]{64})\s+(.+)$') { continue }
		$f = Join-Path $Dir $Matches[2].Trim(); $n++
		if (-not (Test-Path $f)) { Warn "backup file missing: $($Matches[2])"; return $false }
		if ((Get-FileHash $f -Algorithm SHA256).Hash.ToLower() -ne $Matches[1]) { Warn "backup file damaged: $($Matches[2])"; return $false }
		$verified[$Matches[2].Trim()] = $true
	}
	foreach ($need in "env.img", "boot_a.img", "boot_b.img", "misc.img", "cache.img") {
		if (-not $verified[$need]) { Warn "backup has no verified $need"; return $false }
	}
	return ($n -ge 20)
}

function Step-Backup {
	Head "Backup of the box to this PC"
	$sn = Get-BoxSerial
	$root = Join-Path $Here "backups"
	New-Item -ItemType Directory -Force -Path $root | Out-Null
	$prev = Get-ChildItem $root -Directory -Filter "backup-$sn-*" -ErrorAction SilentlyContinue | Sort-Object Name -Descending
	foreach ($p in $prev) {
		Say "  Found an earlier backup of this box: $($p.Name). Checking it..."
		if (Test-Backup $p.FullName) {
			if (YesNo "  This backup is complete and intact. Use it (no new backup)?") { $script:BackupDir = $p.FullName; return }
		}
	}
	$drive = (Get-Item $Here).PSDrive
	if ($drive.Free -lt 6GB) { Die ("not enough free space on drive {0}: (need 6 GB for the backup)" -f $drive.Name) }
	$dir = Join-Path $root ("backup-$sn-{0:yyyyMMdd-HHmm}" -f (Get-Date))
	Say "  Copying every partition except Android's user data (about 4 GB)."
	Say "  This takes 5-15 minutes. The box is only read."
	Adb push "$Here\box\backup.sh" "$D/backup.sh" | Out-Null
	$out = Invoke-Root "sh $D/backup.sh $D"
	if (-not ($out -match '^BACKUP OK')) { Die "backup on the box failed (see above)" }
	Say "  Copying the backup to $dir ..."
	New-Item -ItemType Directory -Force -Path $dir | Out-Null
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	$a = @(); if ($script:Serial) { $a += "-s", $script:Serial }
	& $script:Adb @a pull "$D/backup/." "$dir" 2>&1 | ForEach-Object { "$_" } | Select-Object -Last 1 | ForEach-Object { Say "  $_" }
	$ErrorActionPreference = $old
	Say "  Checking every file of the backup on the PC..."
	if (-not (Test-Backup $dir)) { Die "the backup copied to the PC is not complete. Run the installer again." }
	Ok "backup complete and verified: $dir"
	Invoke-Root "rm -rf $D/backup" -Quiet | Out-Null
	Say "  KEEP THIS FOLDER. Copy it to a USB stick or cloud storage as well:" "Yellow"
	Say "  it is your way back to stock Android." "Yellow"
	$script:BackupDir = $dir
}

$Reserved = "root daemon bin sys sync games man lp mail news uucp proxy www-data backup list irc _apt nobody systemd-network systemd-timesync systemd-resolve messagebus avahi sshd polkitd tss admin user test jmsc200a"
function Step-Account {
	Head "Your Linux account"
	Say "  Choose the user name and password you will log in with on Linux."
	Say "  The same password is used for 'sudo' and for the rescue system (user root)."
	while ($true) {
		$u = (Ask "  User name (lowercase letters, digits, - or _; starts with a letter)").Trim()
		if ($u -notmatch '^[a-z][a-z0-9_-]{0,31}$') { Warn "not a valid user name"; continue }
		if ((" $Reserved " -split ' ') -contains $u) { Warn "'$u' is reserved, choose another name"; continue }
		break
	}
	while ($true) {
		$s1 = Read-In "  Password (at least 8 characters)" -Secret
		$s2 = Read-In "  Password again" -Secret
		if ($s1 -ne $s2) { Warn "the two passwords differ"; continue }
		if ($s1.Length -lt 8) { Warn "too short"; continue }
		if ($s1 -match "[`r`n]") { Warn "no line breaks"; continue }
		break
	}
	$script:User = $u
	$script:Pass = $s1
	# SSH key login from this PC (optional): uses or creates ~\.ssh\id_ed25519
	$script:PubKey = ""
	$kg = Get-Command ssh-keygen.exe -ErrorAction SilentlyContinue
	if ($kg -and (YesNo "  Also log in from this PC with an SSH key (no password needed for ssh)?")) {
		$k = Join-Path $env:USERPROFILE ".ssh\id_ed25519"
		if (-not (Test-Path "$k.pub")) {
			New-Item -ItemType Directory -Force -Path (Split-Path $k) | Out-Null
			$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
			& $kg.Source -q -t ed25519 -N '""' -f $k 2>&1 | Out-Null
			$ErrorActionPreference = $old
		}
		if (Test-Path "$k.pub") { $script:PubKey = (Get-Content "$k.pub" | Select-Object -First 1).Trim(); Ok "SSH key: $k.pub" }
		else { Warn "could not create an SSH key; password login only" }
	}
	Ok "account: $u"
}

function Confirm-Risk {
	Show-Warning
	Say ""
	Say "  Next: the inactive boot partition, cache and boot settings are written," "Yellow"
	Say "  then the box restarts and erases Android's user data to install Linux." "Yellow"
	Say "  Keep the box powered during the whole installation (up to 45 minutes), even" "Yellow"
	Say "  when the TV shows only the boot logo for a long time." "Yellow"
	$a = Ask "  Type I ACCEPT THE RISK to install, anything else to stop"
	if ($a.Trim() -cne "I ACCEPT THE RISK") { Say "  Stopped. Nothing was written to the box." "Yellow"; exit 0 }
}

function Step-Stage1 {
	Head "Copying Linux to the box"
	$free = (Invoke-Root "df -k /data | awk 'NR==2 {print `$4}'" -Quiet | Select-Object -Last 1)
	if ("$free".Trim() -notmatch '^\d+$' -or [int64]("$free".Trim()) -lt 2200000) { Die "not enough free space in Android's /data (need about 2.2 GB)" }
	$files = @{ "box\jmsc200a-env" = "jmsc200a-env"; "box\jmsc200a-fw" = "jmsc200a-fw"; "box\stage1.sh" = "stage1.sh";
		"box\STAGE1.SHA256SUMS" = "STAGE1.SHA256SUMS"; "images\boot-ml.img" = "boot-ml.img"; "images\fire.dtb" = "fire.dtb";
		"box\slot.sh" = "slot.sh"; "images\rescue.img" = "rescue.img" }
	foreach ($k in $files.Keys) {
		Say "  $($files[$k])"
		Adb push "$Here\$k" "$D/$($files[$k])" | Out-Null
		if ($script:AdbRc -ne 0) { Die "copying $($files[$k]) to the box failed" }
	}
	$tmp = Join-Path $env:TEMP ("jmsc200a-" + [guid]::NewGuid().ToString("N"))
	New-Item -ItemType Directory -Path $tmp | Out-Null
	try {
		[IO.File]::WriteAllText("$tmp\install-user", "USER=$($script:User)`n", $Utf8)
		[IO.File]::WriteAllText("$tmp\install-password", $script:Pass, $Utf8)
		[IO.File]::WriteAllText("$tmp\user-authorized_keys", $(if ($script:PubKey) { "$($script:PubKey)`n" } else { "" }), $Utf8)
		Adb push "$script:BackupDir\env.img" "$D/backup-env.img" | Out-Null
		if ($script:AdbRc -ne 0) { Die "backup env transfer failed" }
		Copy-Item "$script:BackupDir\SHA256SUMS" "$tmp\backup-verified"
		foreach ($f in "install-user", "install-password", "user-authorized_keys", "backup-verified") {
			Adb push "$tmp\$f" "$D/$f" | Out-Null
			if ($script:AdbRc -ne 0) { Die "copying $f failed" }
		}
	} finally { Remove-Item -Recurse -Force $tmp }
	$script:Pass = $null

	Head "Installing, stage 1 (from Android)"
	# Stage 1 runs detached on the box and writes its own log; the PC follows
	# the log over plain adb, so a root helper that loses its output (or the
	# box restarting at the end) cannot hide what happened.
	Invoke-Root "cd $D && chmod 755 jmsc200a-env jmsc200a-fw && rm -f stage1.log && : > stage1.log && chmod 644 stage1.log && (setsid sh $D/stage1.sh > $D/stage1.log 2>&1 < /dev/null &) && echo STAGE1-STARTED" -Quiet | Out-Null
	$seen = 0; $result = ""; $t0 = Get-Date; $gone = 0
	while (((Get-Date) - $t0).TotalMinutes -lt 20) {
		$log = @(Adb shell "cat $D/stage1.log 2>/dev/null")
		if ($script:AdbRc -ne 0) { $gone++; if ($gone -ge 3) { break }; Start-Sleep -Seconds 2; continue }
		$gone = 0
		for ($i = $seen; $i -lt $log.Count; $i++) {
			$l = $log[$i]; Add-Content -Path $LogFile -Value "  | $l" -Encoding UTF8
			$col = "Gray"; if ($l -match 'ABORT|FAILED') { $col = "Red" } elseif ($l -match 'NOTE') { $col = "Yellow" } elseif ($l -match '^==') { $col = "Green" }
			Write-Host "  | $l" -ForegroundColor $col
			if ($l -match '^STAGE1 RESULT: (OK|FAILED)') { $result = $Matches[1] }
		}
		$seen = $log.Count
		if ($result) { break }
		Start-Sleep -Seconds 1
	}
	if ($result -eq "FAILED") {
		Invoke-Root "rm -f $D/install-password" -Quiet | Out-Null
		Die "stage 1 stopped (see the ABORT line). The box was not restarted; its boot settings are unchanged."
	}
	if ($result -eq "OK") { Ok "stage 1 complete; the box is restarting"; return }
	Warn "the box stopped answering before stage 1 reported its result (it probably restarted)."
	Warn "Waiting to see whether Linux or Android comes up..."
}

function Test-Port([string]$h, [int]$port) {
	foreach ($family in @("InterNetwork", "InterNetworkV6")) {
		$c = $null
		try {
			$c = [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]$family)
			$r = $c.BeginConnect($h, $port, $null, $null)
			if ($r.AsyncWaitHandle.WaitOne(1500)) {
				$c.EndConnect($r)
				return $true
			}
		} catch { } finally { if ($c) { $c.Close() } }
	}
	# Windows' ssh also finds the box over IPv6 / mDNS when .NET does not
	# (e.g. a direct cable without DHCP); any SSH answer means it is up
	if ($h -notin @("jmsc200a.local", "jmsc200a-rescue.local")) { return $false }
	$ssh = Get-Command ssh.exe -ErrorAction SilentlyContinue
	if (-not $ssh -or $port -ne 22) { return $false }
	$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
	try {
		$o = & $ssh.Source -F NUL -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=yes -o UserKnownHostsFile=NUL -o PreferredAuthentications=none "probe@$h" exit 2>&1 | ForEach-Object { "$_" }
		return [bool]($o -match 'Permission denied|Host key verification failed')
	} finally { $ErrorActionPreference = $old }
}

function Wait-Linux {
	Head "Waiting for Linux"
	Say "  The box now installs Linux by itself. DO NOT UNPLUG THE BOX, even if the TV"
	Say "  shows only the boot logo for a long time. What happens:" "Yellow"
	Say "   1. rescue system (under a minute): prepares the Linux file system, restarts" "Yellow"
	Say "   2. first start: Debian is unpacked. The TV shows ONLY the boot logo, with no" "Yellow"
	Say "      text and no progress, for about 5 minutes (server image) or about 15" "Yellow"
	Say "      minutes (Desktop image). This is normal." "Yellow"
	Say "   3. Linux starts: a text login (server image) or the desktop (Desktop image)" "Yellow"
	Say "  In total up to about 25 minutes. Unplugging the box now stops the installation"
	Say "  (Android comes back, or the box stays in the rescue system; docs\RECOVERY.md, case C)."
	Say "  The box must be connected to your router with an Ethernet cable to be found."
	Say "  When the TV shows a login screen with an IP address, you can also type that"
	Say "  address here and press Enter."
	$t0 = Get-Date; $state = ""; $hostTyped = ""; $buf = ""; $nextNote = 60; $rescueSince = 0; $rescueGone = 0; $rescueWarned = $false
	while (((Get-Date) - $t0).TotalMinutes -lt 45) {
		$el = (Get-Date) - $t0
		if ($el.TotalSeconds -ge $nextNote) {
			$nextNote += 60
			$what = switch ($state) {
				"rescue" { "rescue system running (step 1 of 3)" }
				"unpack" { "probably unpacking Debian (step 2 of 3, the TV shows only the logo)" }
				default { "installing (the box is not visible on the network yet; this is normal)" }
			}
			Say ("  [{0:mm\:ss}] still waiting: {1}. Do not unplug the box." -f $el, $what)
			$m = [math]::Floor($el.TotalMinutes)
			if ($m -eq 30) { Warn "this is taking longer than usual. Leave the box on for 15 more minutes." }
			if ($state -eq "rescue" -and $el.TotalSeconds - $rescueSince -ge 900 -and -not $rescueWarned) {
				$rescueWarned = $true
				Warn "the rescue system has been running for over 15 minutes: the installation has"
				Warn "probably stopped. Leave the box on and see docs\RECOVERY.md, case C."
			}
		}
		$rescueUp = $false
		foreach ($h in @($hostTyped, "jmsc200a.local", "jmsc200a-rescue.local") | Where-Object { $_ }) {
			if (Test-Port $h 22) {
				if ($h -eq "jmsc200a-rescue.local") {
					$rescueUp = $true; $rescueGone = 0
					if ($state -ne "rescue") { $state = "rescue"; $rescueSince = ((Get-Date) - $t0).TotalSeconds; Say ("  [{0:mm\:ss}] rescue system is running (step 1 of 3)" -f ((Get-Date) - $t0)) }
				} else {
					Say ("  [{0:mm\:ss}] Linux is up at {1}" -f ((Get-Date) - $t0), $h) "Green"
					return $h
				}
			}
		}
		# rescue gone after it was seen: stage 2 restarted the box into the first start
		if ($state -eq "rescue" -and -not $rescueUp) {
			$rescueGone++
			if ($rescueGone -ge 3) {
				$state = "unpack"
				Say ("  [{0:mm\:ss}] the rescue system has finished; the box restarted and unpacks Debian now." -f ((Get-Date) - $t0))
				Say "          The TV shows ONLY the boot logo for about 5 (server) to 15 (Desktop) minutes." "Yellow"
				Say "          Do not unplug the box." "Yellow"
			}
		}
		$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
		$devs = & $script:Adb devices 2>&1 | ForEach-Object { "$_" }
		$ErrorActionPreference = $old
		if (((Get-Date) - $t0).TotalSeconds -gt 120 -and ($devs -match ([regex]::Escape($script:Serial) + '\s+device'))) {
			if ($state -ne "android") {
				$state = "android"
				Warn "Android has started instead of Linux. The installation did not finish"
				Warn "(usually the box lost power during the installation)."
				Warn "Keep your existing backup folder and do NOT make a new backup. To try again:"
				Warn "3) Return to stock Android with that backup, then 1) Install (docs\RECOVERY.md, case C)."
				Warn "Collecting the box's logs..."
				Step-Diagnose
				Die "see the diagnostics file and docs\RECOVERY.md"
			}
		}
		for ($i = 0; $i -lt 10; $i++) {
			try {
				while ([Console]::KeyAvailable) {
					$k = [Console]::ReadKey($true)
					if ($k.Key -eq "Enter") { if ($buf -match '^\d{1,3}(\.\d{1,3}){3}$') { $hostTyped = $buf; Say "  trying $buf" }; $buf = "" }
					elseif ($k.KeyChar -match '[0-9.]') { $buf += $k.KeyChar }
				}
			} catch { }   # no console input (redirected): just keep waiting
			Start-Sleep -Milliseconds 500
		}
	}
	return ""
}

function Step-Install {
	Test-Release
	Get-Adb
	Select-Box
	Find-Root
	Step-Check
	Step-Backup
	Step-Account
	Confirm-Risk
	Step-Stage1
	$h = Wait-Linux
	Head "Result"
	if ($h) {
		Say "  INSTALLATION COMPLETE" "Green"
		Say "  Log in with:   ssh $($script:User)@$h" "Green"
		Say "  or on the TV with a USB keyboard. Wi-Fi: run 'sudo nmtui'." "Green"
		Say "  Updates, snapshots and recovery: see the docs folder / README." "Green"
	} else {
		Warn "Linux did not answer on the network within 45 minutes."
		Say "  If the TV shows a login screen, the installation worked: log in there,"
		Say "  and run 'ip addr' to see the address (the box may not be on Ethernet)."
		Say "  If the TV still shows only the boot logo, leave the box on for 15 more minutes"
		Say "  and look again. Otherwise see docs\RECOVERY.md, case C."
	}
	Say "  Your backup: $($script:BackupDir)" "Yellow"
}

# ---------------------------------------------------------------- diagnose / restore
function Step-Diagnose {
	Head "Diagnostics from the box (read-only)"
	$f = Join-Path $Here ("diagnostics-{0:yyyyMMdd-HHmmss}.txt" -f (Get-Date))
	$out = Invoke-Root @"
echo "== eMMC"; s=`$(blockdev --getsize64 /dev/block/mmcblk0 2>/dev/null); echo "size: `${s:-unknown}`${s:+ bytes}"
for f in name manfid oemid prv fwrev firmware_version rev date; do v=`$(cat /sys/block/mmcblk0/device/`$f 2>/dev/null); echo "`$f: `${v:-unknown}"; done
case `$(getprop ro.boot.slot_suffix) in _a) B=/dev/block/by-name/boot_b ;; _b) B=/dev/block/by-name/boot_a ;; *) exit 1 ;; esac
E=$D/jmsc200a-env
echo "== boot counter / settings"
[ -x `$E ] && `$E check /dev/block/by-name/env | grep -v '^bootcmd'
[ -x `$E ] && for v in linux_tries linux_off linux_next; do echo "`$v=`$(`$E get /dev/block/by-name/env `$v 2>/dev/null)"; done
echo "== breadcrumbs (`$B +60 MiB)"
dd if=`$B bs=512 skip=122880 count=8 2>/dev/null | tr -d '\000' | strings | head -20
echo "== last Linux log (`$B +56 MiB)"
dd if=`$B bs=1M skip=56 count=1 2>/dev/null | tr -d '\000' | head -c 200000
"@ -Quiet
	[IO.File]::WriteAllLines($f, [string[]]$out, $Utf8)
	Ok "saved: $f"
	$out | Select-String -Pattern 'STAGE2|ABORT|FAIL|INITRD-ML|linux_tries' | Select-Object -First 15 | ForEach-Object { Say "  $_" }
}

function Pick-Backup {
	$root = Join-Path $Here "backups"
	$all = @(Get-ChildItem $root -Directory -Filter "backup-*" -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
	if ($all.Count -eq 0) {
		$p = (Ask "  Folder of your backup (the backup-<serial>-<date> folder)").Trim('" ')
		return $p
	}
	for ($i = 0; $i -lt $all.Count; $i++) { Say ("   {0}) {1}" -f ($i + 1), $all[$i].Name) }
	$k = [int](Ask "  Which backup (number)?") - 1
	if ($k -lt 0 -or $k -ge $all.Count) { Die "no backup chosen" }
	return $all[$k].FullName
}

function Step-Restore {
	Head "Return to stock Android"
	Say "  This restores the original boot settings and inactive boot partition"
	Say "  and makes Android do a factory reset on the next start: Linux, your Linux files"
	Say "  and the rescue system are erased; Android starts as after a factory reset"
	Say "  (still unlocked/rooted as before the installation)."
	$b = Pick-Backup
	if (-not (Test-Path $b)) { Die "no such folder: $b" }
	Say "  Checking the backup..."
	if (-not (Test-Backup $b)) { Die "the backup is incomplete or damaged; it cannot be used" }
	Ok "backup verified: $b"
	$tmp = Join-Path $env:TEMP ("jmsc200a-restore-" + [guid]::NewGuid().ToString("N"))
	New-Item -ItemType Directory -Path $tmp | Out-Null
	foreach ($f in "env.img", "boot_a.img", "boot_b.img", "misc.img") { Copy-Item (Join-Path $b $f) $tmp }
	Copy-Item "$Here\box\jmsc200a-env" $tmp
	Get-Content (Join-Path $b "SHA256SUMS") | Where-Object { $_ -match '\s(env|boot_[ab]|misc)\.img$' } |
		ForEach-Object { $_ } | Set-Content -Encoding ascii "$tmp\SHA256SUMS"
	Copy-Item "$Here\box\restore-stock.sh" "$tmp\restore-stock.sh"
	Say ""
	Say "  Where is the box now?"
	Say "   1) in Linux (it starts Linux normally)"
	Say "   2) in Android (adb works)"
	$w = Ask "  1 or 2"
	Show-Warning
	$a = Ask "  Type I ACCEPT THE RISK to restore, anything else to stop"
	if ($a.Trim() -cne "I ACCEPT THE RISK") { Remove-Item -Recurse -Force $tmp; Say "  Stopped." "Yellow"; exit 0 }
	if ($w -eq "1") {
		$ssh = Get-Command ssh.exe -ErrorAction SilentlyContinue
		$scp = Get-Command scp.exe -ErrorAction SilentlyContinue
		if (-not $ssh -or -not $scp) { Die "Windows OpenSSH client missing (Settings > Apps > Optional features > OpenSSH Client)" }
		$h = (Ask "  Box address [jmsc200a.local]").Trim(); if (-not $h) { $h = "jmsc200a.local" }
		$u = (Ask "  Your Linux user name").Trim()
		Say "  Copying the backup files to the box (enter your Linux password if asked)..."
		& $ssh.Source "$u@$h" "rm -rf /tmp/jmsc200a-restore && mkdir -p /tmp/jmsc200a-restore"
		& $scp.Source -q "$tmp\env.img" "$tmp\boot_a.img" "$tmp\boot_b.img" "$tmp\misc.img" "$tmp\SHA256SUMS" "$u@$($h):/tmp/jmsc200a-restore/"
		if ($LASTEXITCODE -ne 0) { Die "copying to the box failed" }
		Say "  Restoring (sudo asks for your Linux password)..."
		& $ssh.Source -t "$u@$h" "sudo /usr/local/sbin/jmsc200a-restore-stock /tmp/jmsc200a-restore --factory-reset"
		if ($LASTEXITCODE -ne 0) { Die "restore failed (see above); nothing was rebooted" }
		Say "  Restarting the box..."
		& $ssh.Source -t "$u@$h" "sudo systemctl reboot" 2>$null
	} else {
		Get-Adb; Select-Box; Find-Root
		Adb shell "mkdir -p $D/restore" | Out-Null
		foreach ($f in "env.img", "boot_a.img", "boot_b.img", "misc.img", "SHA256SUMS", "restore-stock.sh", "jmsc200a-env") {
			Adb push "$tmp\$f" "$D/restore/$f" | Out-Null
			if ($script:AdbRc -ne 0) { Die "copying $f failed" }
		}
		$out = Invoke-Root "chmod 755 $D/restore/jmsc200a-env && sh $D/restore/restore-stock.sh $D/restore --factory-reset && echo RESTORE-OK && sync && sleep 2 && reboot"
		if (-not ($out -match '^RESTORE-OK')) { Die "restore failed (see above); nothing was rebooted" }
	}
	Remove-Item -Recurse -Force $tmp
	Ok "restored. The box restarts, Android recovery wipes the Linux data, then Android starts."
	Say "  Then set up Android as after a factory reset."
}

# ---------------------------------------------------------------- main
Say "JMSC200A Linux installer, version $Version" "Cyan"
Say "Log: $LogFile"
if ($DryRun) {
	Get-Adb; Select-Box; Find-Root
	Say ""; Say "Dry run complete. Detected root mode: $($script:RootMode)" "Green"
	exit 0
}
if (-not $Action) {
	Show-Warning
	Say ""
	Say "  1) Install Linux (check, backup, install)"
	Say "  2) Only check the box (read-only)"
	Say "  3) Return to stock Android from a backup"
	Say "  4) Collect diagnostics (box running Android)"
	Say "  q) Quit"
	switch ((Ask "Choose").Trim()) {
		"1" { $Action = "install" } "2" { $Action = "check" } "3" { $Action = "restore" } "4" { $Action = "diagnose" }
		default { exit 0 }
	}
}
switch ($Action) {
	"install" { Step-Install }
	"check" { Test-Release; Get-Adb; Select-Box; Find-Root; Step-Check }
	"restore" { Step-Restore }
	"diagnose" { Get-Adb; Select-Box; Find-Root
		Adb push "$Here\box\jmsc200a-env" "$D/jmsc200a-env" | Out-Null
		Invoke-Root "chmod 755 $D/jmsc200a-env" -Quiet | Out-Null
		Step-Diagnose }
}
