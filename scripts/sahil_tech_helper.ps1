param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('menu', 'auto', 'info', 'connect', 'driver', 'backup', 'apks', 'launcher', 'keyboard', 'dns', 'ads', 'images', 'flash', 'reboot', 'scrcpy', 'shell', 'ensure-tools')]
    [string]$Action = 'menu'
)

$ErrorActionPreference = 'Continue'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir   = Split-Path -Parent $ScriptDir
$BinDir    = Join-Path $RootDir 'bin'
$DrvDir    = Join-Path $RootDir 'usb_driver'
$RelDir    = Join-Path $RootDir 'release'
$ApksDir   = Join-Path $RootDir 'apks'
$BakDir    = Join-Path $RootDir 'backups'
$ScrcpyDir = Join-Path $RootDir 'scrcpy'
$StateFile = Join-Path $RootDir 'config.json'

$ReleaseBaseUrl = 'https://github.com/mrsmith404/JMSC200A-Custom-OS/releases/download/v4.1.0'
$PlatformToolsUrl = 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip'
$UsbDriverUrl = 'https://dl.google.com/android/repository/latest_usb_driver_windows.zip'

foreach ($d in @($BinDir, $DrvDir, $RelDir, $ApksDir, $BakDir)) {
    if (-not (Test-Path -LiteralPath $d)) {
        New-Item -ItemType Directory -Force -Path $d | Out-Null
    }
}

$script:Target = '192.168.1.100:5555'
if (Test-Path -LiteralPath $StateFile) {
    try {
        $cfg = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
        if ($cfg.LastTarget) { $script:Target = [string]$cfg.LastTarget }
    } catch {}
}

function Save-Config {
    try {
        @{ LastTarget = $script:Target } | ConvertTo-Json | Set-Content -LiteralPath $StateFile -Encoding UTF8
    } catch {}
}

function Pause-Key {
    Write-Host ''
    Read-Host 'Press Enter to continue' | Out-Null
}

function Get-ToolPath {
    param([string]$Name)
    $local = Join-Path $BinDir $Name
    if (Test-Path -LiteralPath $local) { return $local }
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Ensure-PlatformTools {
    $adb = Get-ToolPath 'adb.exe'
    $fb  = Get-ToolPath 'fastboot.exe'
    if ($adb -and $fb) {
        return @{ Adb = $adb; Fastboot = $fb }
    }
    Write-Host '[*] adb.exe / fastboot.exe not found locally. Downloading Google platform-tools...' -ForegroundColor Cyan
    $zip = Join-Path $RootDir 'platform-tools-latest-windows.zip'
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    if ($curl) {
        & curl.exe -fSL -o $zip $PlatformToolsUrl
    } else {
        Invoke-WebRequest -Uri $PlatformToolsUrl -OutFile $zip -UseBasicParsing
    }
    if (-not (Test-Path -LiteralPath $zip)) {
        throw 'Failed to download Google platform-tools. Check your internet connection.'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path $RootDir '_pt_tmp'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
    Copy-Item -Path (Join-Path $tmp 'platform-tools\*') -Destination $BinDir -Recurse -Force
    Remove-Item -LiteralPath $tmp, $zip -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[OK] Installed platform-tools into $BinDir" -ForegroundColor Green
    return @{ Adb = (Join-Path $BinDir 'adb.exe'); Fastboot = (Join-Path $BinDir 'fastboot.exe') }
}

function Ensure-UsbDriverFiles {
    $inf = Join-Path $DrvDir 'android_winusb.inf'
    if (Test-Path -LiteralPath $inf) { return $inf }
    Write-Host '[*] Downloading official Google USB Driver...' -ForegroundColor Cyan
    $zip = Join-Path $RootDir 'latest_usb_driver_windows.zip'
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    if ($curl) {
        & curl.exe -fSL -o $zip $UsbDriverUrl
    } else {
        Invoke-WebRequest -Uri $UsbDriverUrl -OutFile $zip -UseBasicParsing
    }
    if (-not (Test-Path -LiteralPath $zip)) {
        Write-Host '[WARN] Could not download Google USB Driver.' -ForegroundColor Yellow
        return $null
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path $RootDir '_drv_tmp'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
    Copy-Item -Path (Join-Path $tmp 'usb_driver\*') -Destination $DrvDir -Recurse -Force
    Remove-Item -LiteralPath $tmp, $zip -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "[OK] Google USB Driver saved to $inf" -ForegroundColor Green
    return $inf
}

function Normalize-Target {
    param([string]$InputVal)
    $v = $InputVal.Trim()
    if (-not $v) { return $script:Target }
    if ($v -match '^\d+\.\d+\.\d+\.\d+$') { return "${v}:5555" }
    return $v
}

function Get-OnlineAdbDevices {
    param([string]$Adb)
    $lines = @(& $Adb devices 2>$null | Select-Object -Skip 1)
    $devs = @()
    foreach ($l in $lines) {
        if ($l -match '^(\S+)\s+device\b') {
            $devs += $matches[1]
        }
    }
    return $devs
}

function Ensure-AdbTarget {
    param([string]$Adb, [switch]$Interactive)
    if ($script:Target -match ':\d+$') {
        & $Adb connect $script:Target 2>$null | Out-Null
    }
    $devs = @(Get-OnlineAdbDevices -Adb $Adb)
    if ($devs -contains $script:Target) { return $script:Target }
    if ($devs.Count -gt 0) {
        $script:Target = $devs[0]
        Save-Config
        return $script:Target
    }
    if ($Interactive) {
        Write-Host "[!] No active ADB connection to $($script:Target)." -ForegroundColor Yellow
        $ans = Read-Host 'Enter STB IP (e.g. 192.168.1.100), IP:PORT, or USB serial (Enter to cancel)'
        if (-not $ans) { return $null }
        $t = Normalize-Target -InputVal $ans
        if ($t -match ':\d+$') {
            & $Adb connect $t
        }
        Start-Sleep -Seconds 1
        $devs = @(Get-OnlineAdbDevices -Adb $Adb)
        if ($devs -contains $t) {
            $script:Target = $t
            Save-Config
            return $t
        }
        Write-Host "[ERROR] Could not connect to $t (approve 'Allow USB Debugging?' on TV if shown)." -ForegroundColor Red
    }
    return $null
}

function Test-IsAdmin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-ShellScript {
    param([string]$Adb, [string]$Serial, [string]$Script)
    $norm = $Script -replace "`r`n", "`n"
    return ($norm | & $Adb -s $Serial shell)
}

function Action-Connect {
    param([hashtable]$Tools)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '          CONNECT / CHANGE STB TARGET (AUTO + MANUAL)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host "Current Target: $($script:Target)"
    Write-Host ''
    & $Tools.Adb devices -l
    Write-Host ''
    Write-Host '  [1] Auto-detect connected USB or Wi-Fi STB'
    Write-Host '  [2] Enter IP address / IP:PORT / USB serial manually'
    Write-Host '  [3] Disconnect all network ADB connections'
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose (0-3)'
    if ($c -eq '1') {
        $devs = @(Get-OnlineAdbDevices -Adb $Tools.Adb)
        if ($devs.Count -eq 0 -and ($script:Target -match ':\d+$')) {
            & $Tools.Adb connect $script:Target
            $devs = @(Get-OnlineAdbDevices -Adb $Tools.Adb)
        }
        if ($devs.Count -gt 0) {
            $script:Target = $devs[0]
            Save-Config
            Write-Host "[OK] Active Target set to: $($script:Target)" -ForegroundColor Green
        } else {
            Write-Host '[WARN] No authorized STB detected. Try Option [2] to enter IP manually.' -ForegroundColor Yellow
        }
        Pause-Key
    } elseif ($c -eq '2') {
        $ans = Read-Host "Enter STB IP, IP:PORT, or USB serial [$($script:Target)]"
        $t = Normalize-Target -InputVal $ans
        if ($t -match ':\d+$') {
            & $Tools.Adb connect $t
        }
        $script:Target = $t
        Save-Config
        Write-Host ''
        & $Tools.Adb devices -l
        Pause-Key
    } elseif ($c -eq '3') {
        & $Tools.Adb disconnect
        Pause-Key
    }
}

function Action-Info {
    param([hashtable]$Tools)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '             CONNECTION & FULL DEVICE INFO' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '--- ADB Devices ---' -ForegroundColor Yellow
    & $Tools.Adb devices -l
    Write-Host "`n--- Fastboot Devices ---" -ForegroundColor Yellow
    $fbDevs = & $Tools.Fastboot devices
    if ($fbDevs) { $fbDevs } else { Write-Host '(none)' }
    Write-Host "`n--- Device Manager (USB Android / Fastboot / Amlogic) ---" -ForegroundColor Yellow
    $pnp = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -match 'Android|Fastboot|ADB|Amlogic|download gadget' -or $_.InstanceId -match 'VID_18D1|VID_1B8E' }
    if ($pnp) {
        $pnp | ForEach-Object {
            $prov = (Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_Device_DriverProvider -ErrorAction SilentlyContinue).Data
            [PSCustomObject]@{ Status = $_.Status; Class = $_.Class; FriendlyName = $_.FriendlyName; Provider = $prov; InstanceId = $_.InstanceId }
        } | Format-Table -AutoSize
    } else {
        Write-Host '(no Android/Fastboot USB device connected)'
    }

    $dev = Ensure-AdbTarget -Adb $Tools.Adb
    if ($dev) {
        Write-Host "--- Android STB Info ($dev) ---" -ForegroundColor Yellow
        $sh = @'
echo "Model:          $(getprop ro.product.model) ($(getprop ro.product.name) / $(getprop ro.product.device))"
echo "Display ID:     $(getprop ro.build.display.id)"
echo "Android:        $(getprop ro.build.version.release) (API $(getprop ro.build.version.sdk)) | ABI: $(getprop ro.product.cpu.abilist)"
echo "Security Patch: $(getprop ro.build.version.security_patch) | Flavor: $(getprop ro.build.flavor)"
echo "Verified Boot:  $(getprop ro.boot.verifiedbootstate) | SELinux: $(getenforce) | Slot: $(getprop ro.boot.slot_suffix)"
echo "Kernel:         $(uname -r)"
echo "Default Home:   $(cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN | tail -n 1)"
echo "Default IME:    $(settings get secure default_input_method)"
echo "Private DNS:    $(settings get global private_dns_mode) / $(settings get global private_dns_specifier)"
echo "Voice RecSvc:   $(settings get secure voice_recognition_service)"
echo "Magisk Daemon:  $(ps -A 2>/dev/null | grep -q magiskd && echo RUNNING || echo not running)"
echo "Google GMS:     $(pm list packages | grep -q 'package:com.google.android.gms' && echo INSTALLED || echo not installed)"
echo "Play Store:     $(pm list packages | grep -q 'package:com.android.vending' && echo INSTALLED || echo not installed)"
echo "User Apps:      $(pm list packages -3 | wc -l) | Total: $(pm list packages | wc -l) | Disabled: $(pm list packages -d | wc -l)"
df -h /data
exit
'@
        Invoke-ShellScript -Adb $Tools.Adb -Serial $dev -Script $sh
    }
    Pause-Key
}

function Action-Driver {
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '             INSTALL GOOGLE USB DRIVER (FASTBOOT)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    $inf = Ensure-UsbDriverFiles
    if (-not $inf) { Pause-Key; return }
    if (-not (Test-IsAdmin)) {
        Write-Host '[!] Not running as Administrator.' -ForegroundColor Yellow
        Write-Host 'Run Command Prompt as Administrator and paste:' -ForegroundColor White
        Write-Host "  pnputil /add-driver `"$inf`" /install" -ForegroundColor Cyan
        Write-Host ''
        $elev = Read-Host 'Try opening an Administrator prompt automatically now? [Y/n]'
        if (-not $elev -or $elev -match '^[Yy]') {
            Start-Process -FilePath 'pnputil.exe' -ArgumentList "/add-driver `"$inf`" /install" -Verb RunAs -Wait
            Write-Host '[OK] Driver command completed.' -ForegroundColor Green
        }
    } else {
        & pnputil.exe /add-driver $inf /install
    }
    Write-Host "`nIf fastboot shows '????????????', unplug the USB cable from the PC side for 2 seconds and replug." -ForegroundColor Yellow
    Pause-Key
}

function Action-Backup {
    param([hashtable]$Tools)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '       BACKUP DEVICE INFO, SETTINGS & PACKAGE LISTS' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    $ts = Get-Date -Format 'yyyyMMdd_HHmmss'
    $out = Join-Path $BakDir "info_$ts"
    New-Item -ItemType Directory -Force -Path $out | Out-Null

    Write-Host "[*] Saving device snapshot from $dev -> $out ..." -ForegroundColor Cyan
    & $Tools.Adb -s $dev shell 'getprop' | Set-Content -LiteralPath (Join-Path $out 'getprop.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list global' | Set-Content -LiteralPath (Join-Path $out 'settings_global.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list secure' | Set-Content -LiteralPath (Join-Path $out 'settings_secure.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list system' | Set-Content -LiteralPath (Join-Path $out 'settings_system.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -f | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_all_with_paths.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -3 | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_user.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -d | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_disabled.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN' | Set-Content -LiteralPath (Join-Path $out 'default_home.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'df -h; echo ---; uname -a' | Set-Content -LiteralPath (Join-Path $out 'storage_kernel.txt') -Encoding UTF8
    Write-Host '[OK] Snapshot backup complete (no root required).' -ForegroundColor Green
    Write-Host "`nNote: Raw partition dumps (boot_a.img / super_stock.img) require SELinux Permissive + root." -ForegroundColor Yellow
    Write-Host '      Keep your own stock partition dumps safe in backups\partitions\.' -ForegroundColor Yellow
    Pause-Key
}

function Action-Apks {
    param([hashtable]$Tools)
    while ($true) {
        Clear-Host
        Write-Host '============================================================' -ForegroundColor Cyan
        Write-Host '       PULL / INSTALL APKS (SINGLE & SPLIT APK SAFE)' -ForegroundColor Cyan
        Write-Host '============================================================' -ForegroundColor Cyan
        Write-Host '  [1] Install a single .apk file (drag & drop or paste path)'
        Write-Host '  [2] Install a split-APK folder (install-multiple)'
        Write-Host '  [3] Install ALL .apk files in apks\ folder'
        Write-Host '  [4] Pull an installed app APK(s) from STB to apks\'
        Write-Host '  [5] List & uninstall a user app by number'
        Write-Host '  [0] Back'
        $c = Read-Host 'Choose (0-5)'
        if ($c -eq '0' -or -not $c) { return }
        $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
        if (-not $dev) { Pause-Key; continue }

        if ($c -eq '1') {
            $p = (Read-Host 'APK path').Trim().Trim('"')
            if ($p -and (Test-Path -LiteralPath $p)) {
                & $Tools.Adb -s $dev install -r $p
            } else {
                Write-Host '[ERROR] File not found.' -ForegroundColor Red
            }
            Pause-Key
        } elseif ($c -eq '2') {
            $d = (Read-Host 'Split-APK folder path').Trim().Trim('"')
            if ($d -and (Test-Path -LiteralPath $d -PathType Container)) {
                $files = @(Get-ChildItem -LiteralPath $d -Filter '*.apk' | Sort-Object Name | ForEach-Object { $_.FullName })
                if ($files.Count -gt 0) {
                    Write-Host "[*] Installing $($files.Count) split APKs..." -ForegroundColor Cyan
                    & $Tools.Adb -s $dev install-multiple -r @files
                } else {
                    Write-Host '[ERROR] No .apk files found in that folder.' -ForegroundColor Red
                }
            } else {
                Write-Host '[ERROR] Folder not found.' -ForegroundColor Red
            }
            Pause-Key
        } elseif ($c -eq '3') {
            $files = @(Get-ChildItem -LiteralPath $ApksDir -Filter '*.apk' | Sort-Object Name)
            if ($files.Count -eq 0) {
                Write-Host "[WARN] No .apk files in $ApksDir" -ForegroundColor Yellow
            } else {
                foreach ($f in $files) {
                    Write-Host "[*] Installing $($f.Name) ..." -ForegroundColor Cyan
                    & $Tools.Adb -s $dev install -r $f.FullName
                }
            }
            Pause-Key
        } elseif ($c -eq '4') {
            $pkgs = @(& $Tools.Adb -s $dev shell 'pm list packages -3 | sort' | ForEach-Object { ($_ -replace '^package:', '').Trim() } | Where-Object { $_ })
            for ($i = 0; $i -lt $pkgs.Count; $i++) {
                Write-Host ("  [{0,2}] {1}" -f ($i + 1), $pkgs[$i])
            }
            $sel = Read-Host 'Enter app NUMBER (or exact package name, 0 to cancel)'
            if (-not $sel -or $sel -eq '0') { continue }
            $pkg = if ($sel -match '^\d+$' -and [int]$sel -ge 1 -and [int]$sel -le $pkgs.Count) { $pkgs[[int]$sel - 1] } else { $sel.Trim() }
            $paths = @(& $Tools.Adb -s $dev shell "pm path $pkg" | ForEach-Object { ($_ -replace '^package:', '').Trim() } | Where-Object { $_ -like '*.apk' })
            if ($paths.Count -eq 0) {
                Write-Host "[ERROR] No APK paths found for $pkg" -ForegroundColor Red
            } elseif ($paths.Count -eq 1) {
                $dest = Join-Path $ApksDir "$pkg.apk"
                & $Tools.Adb -s $dev pull $paths[0] $dest
                Write-Host "[OK] Saved to $dest" -ForegroundColor Green
            } else {
                $sub = Join-Path $ApksDir $pkg
                New-Item -ItemType Directory -Force -Path $sub | Out-Null
                foreach ($ap in $paths) {
                    & $Tools.Adb -s $dev pull $ap (Join-Path $sub (Split-Path -Leaf $ap))
                }
                Write-Host "[OK] Pulled $($paths.Count) split APKs to $sub" -ForegroundColor Green
            }
            Pause-Key
        } elseif ($c -eq '5') {
            $pkgs = @(& $Tools.Adb -s $dev shell 'pm list packages -3 | sort' | ForEach-Object { ($_ -replace '^package:', '').Trim() } | Where-Object { $_ })
            for ($i = 0; $i -lt $pkgs.Count; $i++) {
                Write-Host ("  [{0,2}] {1}" -f ($i + 1), $pkgs[$i])
            }
            $sel = Read-Host 'Enter app NUMBER to uninstall (0 to cancel)'
            if ($sel -match '^\d+$' -and [int]$sel -ge 1 -and [int]$sel -le $pkgs.Count) {
                $pkg = $pkgs[[int]$sel - 1]
                $conf = Read-Host "Uninstall $pkg? (y/n)"
                if ($conf -eq 'y' -or $conf -eq 'Y') {
                    & $Tools.Adb -s $dev shell "pm uninstall --user 0 $pkg || pm disable-user --user 0 $pkg"
                }
            }
            Pause-Key
        }
    }
}

function Action-Launcher {
    param([hashtable]$Tools)
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '                 SWITCH DEFAULT LAUNCHER' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host 'Installed HOME activities:' -ForegroundColor Yellow
    $homes = @(& $Tools.Adb -s $dev shell 'pm query-activities --brief -c android.intent.category.HOME -a android.intent.action.MAIN' |
        ForEach-Object { $_.Trim() } | Where-Object { $_ -match '/' -and $_ -notmatch 'FallbackHome' })
    for ($i = 0; $i -lt $homes.Count; $i++) {
        Write-Host ("  [{0}] {1}" -f ($i + 1), $homes[$i])
    }
    Write-Host '  [R] Re-enable Stock Jio Launcher (if disabled)'
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose launcher'
    if ($c -eq '0' -or -not $c) { return }
    if ($c -match '^[Rr]$') {
        & $Tools.Adb -s $dev shell 'pm enable com.iwedia.ui.rjio.launcher.reliance'
        & $Tools.Adb -s $dev shell 'cmd package set-home-activity com.iwedia.ui.rjio.launcher.reliance/com.iwedia.ui.rjio.launcher.ui.intro.IntroActivity'
        & $Tools.Adb -s $dev shell 'input keyevent 3'
    } elseif ($c -match '^\d+$' -and [int]$c -ge 1 -and [int]$c -le $homes.Count) {
        $chosen = $homes[[int]$c - 1]
        & $Tools.Adb -s $dev shell "cmd package set-home-activity $chosen"
        & $Tools.Adb -s $dev shell 'input keyevent 3'
        Write-Host "[OK] Switched default launcher to $chosen" -ForegroundColor Green
    }
    Pause-Key
}

function Action-Keyboard {
    param([hashtable]$Tools)
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '                 SWITCH DEFAULT KEYBOARD (IME)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host "Current IME: $(& $Tools.Adb -s $dev shell 'settings get secure default_input_method')"
    Write-Host ''
    $imes = @(& $Tools.Adb -s $dev shell 'ime list -a -s' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    for ($i = 0; $i -lt $imes.Count; $i++) {
        Write-Host ("  [{0}] {1}" -f ($i + 1), $imes[$i])
    }
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose keyboard'
    if ($c -match '^\d+$' -and [int]$c -ge 1 -and [int]$c -le $imes.Count) {
        $ime = $imes[[int]$c - 1]
        & $Tools.Adb -s $dev shell "ime enable $ime"
        & $Tools.Adb -s $dev shell "ime set $ime"
        Write-Host "[OK] Active keyboard set to $ime" -ForegroundColor Green
    }
    Pause-Key
}

function Action-Dns {
    param([hashtable]$Tools)
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '            AD-BLOCKER (ADGUARD PRIVATE DNS)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    $mode = (& $Tools.Adb -s $dev shell 'settings get global private_dns_mode').Trim()
    $spec = (& $Tools.Adb -s $dev shell 'settings get global private_dns_specifier').Trim()
    Write-Host "Current: mode=$mode | host=$spec"
    Write-Host ''
    Write-Host '  [1] Turn ON  (dns.adguard-dns.com)'
    Write-Host '  [2] Turn OFF (default DNS)'
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose (0-2)'
    if ($c -eq '1') {
        & $Tools.Adb -s $dev shell 'settings put global private_dns_mode hostname; settings put global private_dns_specifier dns.adguard-dns.com'
        Write-Host '[OK] AdGuard Private DNS enabled.' -ForegroundColor Green
    } elseif ($c -eq '2') {
        & $Tools.Adb -s $dev shell 'settings put global private_dns_mode off'
        Write-Host '[OK] Private DNS disabled.' -ForegroundColor Green
    }
    Pause-Key
}

function Action-Ads {
    param([hashtable]$Tools)
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '         STOP / RESTORE JIO ADS & BLOAT (REVERSIBLE)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    $adPkgs = @(
        'com.jio.store',
        'com.iwedia.ui.rjio.launcher.reliance',
        'com.jio.screensaver',
        'com.jio.stbwidget',
        'com.jio.adc.aka',
        'com.jio.adc.embedded',
        'com.jio.stbadservice'
    )
    Write-Host '  [1] Disable Jio ads, screensaver, launcher & JioStore auto-re-enable'
    Write-Host '  [2] Re-enable those packages (restore stock)'
    Write-Host '  [3] View currently disabled packages'
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose (0-3)'
    if ($c -eq '1') {
        foreach ($p in $adPkgs) {
            & $Tools.Adb -s $dev shell "pm disable-user --user 0 $p 2>&1"
        }
        Write-Host '[OK] Done (all reversible). Make sure another launcher is set as default Home.' -ForegroundColor Green
    } elseif ($c -eq '2') {
        foreach ($p in $adPkgs) {
            & $Tools.Adb -s $dev shell "pm enable $p 2>&1"
        }
        Write-Host '[OK] Re-enabled.' -ForegroundColor Green
    } elseif ($c -eq '3') {
        & $Tools.Adb -s $dev shell 'pm list packages -d | sort'
    }
    Pause-Key
}

function Verify-ReleaseChecksums {
    $sumsFile = Join-Path $RelDir 'sha256sums.txt'
    if (-not (Test-Path -LiteralPath $sumsFile)) {
        Write-Host '[WARN] sha256sums.txt missing.' -ForegroundColor Yellow
        return $false
    }
    $ok = $true
    $lines = Get-Content -LiteralPath $sumsFile | Where-Object { $_ -match '^([0-9a-fA-F]{64})\s+(.+)$' }
    foreach ($line in $lines) {
        if ($line -match '^([0-9a-fA-F]{64})\s+(.+)$') {
            $expected = $matches[1].ToLower()
            $fname = $matches[2].Trim()
            $fpath = Join-Path $RelDir $fname
            if (-not (Test-Path -LiteralPath $fpath)) {
                Write-Host "[MISSING]  $fname" -ForegroundColor Yellow
                $ok = $false
            } else {
                $actual = (Get-FileHash -LiteralPath $fpath -Algorithm SHA256).Hash.ToLower()
                if ($actual -eq $expected) {
                    Write-Host "[MATCH]    $fname" -ForegroundColor Green
                } else {
                    Write-Host "[MISMATCH] $fname" -ForegroundColor Red
                    $ok = $false
                }
            }
        }
    }
    return $ok
}

function Ensure-ReleaseImages {
    param([switch]$SkipPause)
    $assets = @('sha256sums.txt', 'boot_a.img', 'odm_ext_custom.img', 'logo_custom.img', 'vbmeta_a.img', 'vbmeta_system_a.img')
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    foreach ($f in $assets) {
        $dst = Join-Path $RelDir $f
        if (-not (Test-Path -LiteralPath $dst)) {
            Write-Host "[*] Downloading $f ..." -ForegroundColor Cyan
            if ($curl) { & curl.exe -fSL -C - -o $dst "$ReleaseBaseUrl/$f" }
            else { Invoke-WebRequest -Uri "$ReleaseBaseUrl/$f" -OutFile $dst -UseBasicParsing }
        }
    }
    $superImg = Join-Path $RelDir 'super_custom.img'
    $superZip = Join-Path $RelDir 'super_custom.img.zip'
    if (-not (Test-Path -LiteralPath $superImg)) {
        if (-not (Test-Path -LiteralPath $superZip)) {
            Write-Host '[*] Downloading super_custom.img.zip (~932 MB)...' -ForegroundColor Cyan
            if ($curl) { & curl.exe -fSL -C - -o $superZip "$ReleaseBaseUrl/super_custom.img.zip" }
            else { Invoke-WebRequest -Uri "$ReleaseBaseUrl/super_custom.img.zip" -OutFile $superZip -UseBasicParsing }
        }
        Write-Host '[*] Extracting super_custom.img.zip...' -ForegroundColor Cyan
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::ExtractToDirectory($superZip, $RelDir)
    }
    Write-Host '[*] Verifying SHA-256 checksums...' -ForegroundColor Cyan
    $ok = Verify-ReleaseChecksums
    if (-not $SkipPause) { Pause-Key }
    return $ok
}

function Wait-FastbootReady {
    param([string]$Fastboot)
    $inf = Ensure-UsbDriverFiles
    $triedAutoDrv = $false
    while ($true) {
        $dev = (& $Fastboot devices | Select-Object -First 1)
        if ($dev -and ($dev -notmatch '\?')) {
            return ($dev -split '\s+')[0]
        }
        $badDrv = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
            $_.InstanceId -match 'VID_18D1' -and (
                $_.Status -ne 'OK' -or
                ((Get-PnpDeviceProperty -InstanceId $_.InstanceId -KeyName DEVPKEY_Device_DriverProvider -ErrorAction SilentlyContinue).Data -notmatch 'Google')
            )
        }
        if ($badDrv -and $inf -and (-not $triedAutoDrv)) {
            $triedAutoDrv = $true
            Write-Host '[*] Fastboot USB device needs Google USB Driver - installing now...' -ForegroundColor Cyan
            if (Test-IsAdmin) {
                & pnputil.exe /add-driver $inf /install
            } else {
                Start-Process -FilePath 'pnputil.exe' -ArgumentList "/add-driver `"$inf`" /install" -Verb RunAs -Wait
            }
            Start-Sleep -Seconds 2
            continue
        }
        if ($dev -match '\?') {
            Write-Host '[!] Fastboot shows ???????????? (normal first-boot quirk).' -ForegroundColor Yellow
            Write-Host '    Unplug USB from the PC side for 2 seconds, replug, or refresh Driver in Device Manager.' -ForegroundColor Yellow
        } else {
            Write-Host '[!] No fastboot device detected yet.' -ForegroundColor Yellow
            Write-Host '    Make sure USB-A to USB-A cable is in the STB BLACK USB 2.0 port (not blue USB 3.1).' -ForegroundColor Yellow
        }
        $ans = Read-Host 'Press Enter to re-check (or type Q to cancel)'
        if ($ans -match '^[Qq]$') { return $null }
    }
}

function Action-Flash {
    param([hashtable]$Tools, [switch]$AutoMode)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '    FLASH JMSC200A CUSTOM OS v4.1.0 (STRICT SAFETY CHECKS)' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host 'WARNING: ONLY for Jio STB model JMSC200A (product: ohm, slot: a, UNLOCKED).' -ForegroundColor Yellow
    Write-Host ''
    $ok = Ensure-ReleaseImages -SkipPause
    if (-not $ok) {
        Write-Host '[ERROR] Checksum verification failed! Aborting flash.' -ForegroundColor Red
        if (-not $AutoMode) { Pause-Key }
        return $false
    }
    $fbDev = (& $Tools.Fastboot devices | Select-Object -First 1)
    if (-not $fbDev) {
        $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
        if (-not $dev) { if (-not $AutoMode) { Pause-Key }; return $false }
        Write-Host "[*] Checking model & unlock state on $dev ..." -ForegroundColor Cyan
        $model = (& $Tools.Adb -s $dev shell 'getprop ro.product.model').Trim()
        $vb = (& $Tools.Adb -s $dev shell 'getprop ro.boot.verifiedbootstate').Trim()
        if ($model -ne 'JMSC200A') {
            Write-Host "[ABORT] Connected model is '$model', NOT JMSC200A!" -ForegroundColor Red
            if (-not $AutoMode) { Pause-Key }
            return $false
        }
        if ($vb -ne 'orange') {
            Write-Host "[ABORT] Bootloader is still locked (verifiedbootstate=$vb)." -ForegroundColor Red
            Write-Host '        Unlock bootloader first using your own unlock tool (e.g. ROOT_AND_BOOTLOADER.bat), then re-run.' -ForegroundColor Yellow
            if (-not $AutoMode) { Pause-Key }
            return $false
        }
        if (-not $AutoMode) {
            $go = Read-Host "Model=$model (UNLOCKED). Reboot to bootloader & flash v4.1.0? (type YES)"
            if ($go -ne 'YES') { Write-Host 'Aborted.'; Pause-Key; return $false }
        }
        & $Tools.Adb -s $dev reboot bootloader
        Start-Sleep -Seconds 6
        & $Tools.Adb kill-server 2>$null | Out-Null
        Start-Sleep -Seconds 2
    }

    $serial = Wait-FastbootReady -Fastboot $Tools.Fastboot
    if (-not $serial) { return $false }

    $u   = (cmd /c "`"$($Tools.Fastboot)`" -s $serial getvar unlocked 2>&1") -join "`n"
    $pr  = (cmd /c "`"$($Tools.Fastboot)`" -s $serial getvar product 2>&1") -join "`n"
    $sl  = (cmd /c "`"$($Tools.Fastboot)`" -s $serial getvar current-slot 2>&1") -join "`n"
    $us  = (cmd /c "`"$($Tools.Fastboot)`" -s $serial getvar is-userspace 2>&1") -join "`n"
    Write-Host "`n$u`n$pr`n$sl`n$us`n"

    if ($u -notmatch 'unlocked:\s*yes') { Write-Host '[ABORT] unlocked: yes not confirmed.' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }
    if ($pr -notmatch 'product:\s*ohm')  { Write-Host '[ABORT] product is not ohm (JMSC200A).' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }
    if ($sl -notmatch 'current-slot:\s*a') { Write-Host '[ABORT] current-slot is not a.' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    if ($us -match 'is-userspace:\s*no') {
        Write-Host '[*] Switching bootloader -> fastbootd...' -ForegroundColor Cyan
        & $Tools.Fastboot -s $serial reboot fastboot
        Start-Sleep -Seconds 8
        $serial = Wait-FastbootReady -Fastboot $Tools.Fastboot
        if (-not $serial) { return $false }
    }

    Write-Host '[*] Canceling any pending snapshot-update...' -ForegroundColor Cyan
    cmd /c "`"$($Tools.Fastboot)`" -s $serial snapshot-update cancel 2>&1" | Out-Null

    $vbmeta    = Join-Path $RelDir 'vbmeta_a.img'
    $vbmetaSys = Join-Path $RelDir 'vbmeta_system_a.img'
    $bootImg   = Join-Path $RelDir 'boot_a.img'
    $odmExt    = Join-Path $RelDir 'odm_ext_custom.img'
    $superImg  = Join-Path $RelDir 'super_custom.img'

    Write-Host '[1/5] Flashing vbmeta_a...' -ForegroundColor Cyan
    & $Tools.Fastboot -s $serial --disable-verity --disable-verification flash vbmeta_a $vbmeta
    if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] Failed flashing vbmeta_a' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    Write-Host '[2/5] Flashing vbmeta_system_a...' -ForegroundColor Cyan
    & $Tools.Fastboot -s $serial --disable-verity --disable-verification flash vbmeta_system_a $vbmetaSys
    if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] Failed flashing vbmeta_system_a' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    Write-Host '[3/5] Flashing boot_a...' -ForegroundColor Cyan
    & $Tools.Fastboot -s $serial flash boot_a $bootImg
    if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] Failed flashing boot_a' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    Write-Host '[4/5] Flashing odm_ext_a...' -ForegroundColor Cyan
    & $Tools.Fastboot -s $serial flash odm_ext_a $odmExt
    if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] Failed flashing odm_ext_a' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    Write-Host '[5/5] Flashing super_custom.img (2 GiB, ~2-3 min - DO NOT UNPLUG)...' -ForegroundColor Yellow
    & $Tools.Fastboot -s $serial flash super $superImg
    if ($LASTEXITCODE -ne 0) { Write-Host '[ERROR] Failed flashing super' -ForegroundColor Red; if (-not $AutoMode) { Pause-Key }; return $false }

    Write-Host "`n[OK] Custom OS v4.1.0 flashed! Rebooting STB..." -ForegroundColor Green
    & $Tools.Fastboot -s $serial reboot
    Write-Host 'Wait 2-4 minutes for first boot (Google TV logo & animation).' -ForegroundColor Cyan
    if (-not $AutoMode) { Pause-Key }
    return $true
}

function Action-Auto {
    param([hashtable]$Tools)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host '   FULL END-TO-END AUTO SETUP (BACKUP -> FLASH -> CONFIG)' -ForegroundColor Green
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host 'This automated pipeline will:'
    Write-Host '  [1/7] Connect to your JMSC200A (USB or Wi-Fi)'
    Write-Host '  [2/7] Save device info, settings & package lists backup'
    Write-Host '  [3/7] Download / verify v4.1.0 ROM images & SHA-256'
    Write-Host '  [4/7] Check model/unlocked, auto-install USB driver if needed & flash via fastbootd'
    Write-Host '  [5/7] Wait for STB to finish booting back into Android'
    Write-Host '  [6/7] Auto-configure CleanYourTV, Gboard, AdGuard DNS, stop Jio ads & install apks\'
    Write-Host '  [7/7] Verify OS build, SELinux, Magisk, Play Store, GMS & Google Voice Search'
    Write-Host ''
    Write-Host 'NOTE: If bootloader is still locked, unlock it first using your own unlock tool,' -ForegroundColor Yellow
    Write-Host '      then run this option again for 100% automated flashing & setup.' -ForegroundColor Yellow
    Write-Host ''
    $go = Read-Host 'Start Full Automated Setup? (type YES)'
    if ($go -ne 'YES') { return }

    Write-Host "`n[1/7] Connecting to STB..." -ForegroundColor Cyan
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }

    Write-Host "`n[2/7] Backing up device info, settings & package lists..." -ForegroundColor Cyan
    $ts = Get-Date -Format 'yyyyMMdd_HHmmss'
    $out = Join-Path $BakDir "auto_info_$ts"
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    & $Tools.Adb -s $dev shell 'getprop' | Set-Content -LiteralPath (Join-Path $out 'getprop.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list global' | Set-Content -LiteralPath (Join-Path $out 'settings_global.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list secure' | Set-Content -LiteralPath (Join-Path $out 'settings_secure.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'settings list system' | Set-Content -LiteralPath (Join-Path $out 'settings_system.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -f | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_all_with_paths.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -3 | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_user.txt') -Encoding UTF8
    & $Tools.Adb -s $dev shell 'pm list packages -d | sort' | Set-Content -LiteralPath (Join-Path $out 'packages_disabled.txt') -Encoding UTF8
    Write-Host "[OK] Saved full info backup to $out" -ForegroundColor Green

    Write-Host "`n[3/7 & 4/7] Verifying images & flashing Custom OS v4.1.0..." -ForegroundColor Cyan
    $flashed = Action-Flash -Tools $Tools -AutoMode
    if (-not $flashed) { Pause-Key; return }

    Write-Host "`n[5/7] Waiting for STB to boot back up (up to 4 minutes)..." -ForegroundColor Cyan
    Start-Sleep -Seconds 25
    $newDev = $null
    for ($i = 1; $i -le 36; $i++) {
        if ($script:Target -match ':\d+$') {
            & $Tools.Adb connect $script:Target 2>$null | Out-Null
        }
        $devs = @(Get-OnlineAdbDevices -Adb $Tools.Adb)
        if ($devs.Count -gt 0) {
            $newDev = $devs[0]
            $bootDone = (& $Tools.Adb -s $newDev shell 'getprop sys.boot_completed' 2>$null).Trim()
            if ($bootDone -eq '1') {
                Write-Host "[OK] STB booted and online: $newDev" -ForegroundColor Green
                break
            }
        }
        Write-Host "  Waiting for boot ($i/36)..."
        Start-Sleep -Seconds 5
    }
    if (-not $newDev) {
        Write-Host '[WARN] STB did not come back on ADB yet (approve USB debugging prompt on TV if shown).' -ForegroundColor Yellow
        Pause-Key
        return
    }

    Write-Host "`n[6/7] Running post-flash auto-configuration on $newDev ..." -ForegroundColor Cyan
    $postSh = @'
# Default launcher: CleanYourTV if installed
if pm list packages | grep -qx 'package:com.gathin.tvhome'; then
    cmd package set-home-activity com.gathin.tvhome/.MainActivity >/dev/null 2>&1
fi
# Default keyboard: Gboard if installed
if ime list -a -s | grep -q 'com.google.android.inputmethod.latin'; then
    ime enable com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME >/dev/null 2>&1
    ime set com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME >/dev/null 2>&1
fi
# AdGuard Private DNS
settings put global private_dns_mode hostname
settings put global private_dns_specifier dns.adguard-dns.com
# Disable Jio ad/bloat re-enablers if present (reversible)
for p in com.jio.store com.iwedia.ui.rjio.launcher.reliance com.jio.screensaver com.jio.stbwidget com.jio.adc.aka com.jio.adc.embedded com.jio.stbadservice; do
    pm list packages | grep -qx "package:$p" && pm disable-user --user 0 "$p" >/dev/null 2>&1 || true
done
input keyevent 3
exit
'@
    Invoke-ShellScript -Adb $Tools.Adb -Serial $newDev -Script $postSh | Out-Null

    # Auto-install single APKs & split-APK subfolders from apks\
    $singleApks = @(Get-ChildItem -LiteralPath $ApksDir -Filter '*.apk' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($f in $singleApks) {
        Write-Host "  [*] Installing $($f.Name) ..." -ForegroundColor Cyan
        & $Tools.Adb -s $newDev install -r $f.FullName
    }
    $splitDirs = @(Get-ChildItem -LiteralPath $ApksDir -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($d in $splitDirs) {
        $splits = @(Get-ChildItem -LiteralPath $d.FullName -Filter '*.apk' -File -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.FullName })
        if ($splits.Count -gt 0) {
            Write-Host "  [*] Installing split APK folder $($d.Name) ($($splits.Count) files)..." -ForegroundColor Cyan
            & $Tools.Adb -s $newDev install-multiple -r @splits
        }
    }

    Write-Host "`n[7/7] Final verification:" -ForegroundColor Green
    $verifySh = @'
echo "Display ID:    $(getprop ro.build.display.id)"
echo "Android:       $(getprop ro.build.version.release) (API $(getprop ro.build.version.sdk)) | Slot: $(getprop ro.boot.slot_suffix)"
echo "Verified Boot: $(getprop ro.boot.verifiedbootstate) | SELinux: $(getenforce)"
echo "Default Home:  $(cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN | tail -n 1)"
echo "Default IME:   $(settings get secure default_input_method)"
echo "Private DNS:   $(settings get global private_dns_mode) / $(settings get global private_dns_specifier)"
echo "Voice RecSvc:  $(settings get secure voice_recognition_service)"
echo "Magisk:        $(ps -A 2>/dev/null | grep -q magiskd && echo RUNNING || echo not running)"
echo "Play Store:    $(pm list packages | grep -q 'package:com.android.vending' && echo INSTALLED || echo missing)"
echo "Google GMS:    $(pm list packages | grep -q 'package:com.google.android.gms' && echo INSTALLED || echo missing)"
df -h /data | tail -n 1
exit
'@
    Invoke-ShellScript -Adb $Tools.Adb -Serial $newDev -Script $verifySh
    Write-Host "`n[OK] FULL END-TO-END SETUP COMPLETE!" -ForegroundColor Green
    Pause-Key
}

function Action-Reboot {
    param([hashtable]$Tools)
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '                      REBOOT OPTIONS' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '  [1] Normal Reboot (ADB)'
    Write-Host '  [2] Reboot to Bootloader / Fastboot (ADB)'
    Write-Host '  [3] Reboot to Fastbootd (ADB)'
    Write-Host '  [4] Reboot to Recovery (ADB - for Factory Reset)'
    Write-Host '  [5] Reboot from Fastboot to Android'
    Write-Host '  [0] Back'
    $c = Read-Host 'Choose (0-5)'
    if ($c -eq '0' -or -not $c) { return }
    if ($c -eq '5') {
        & $Tools.Fastboot reboot
    } else {
        $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
        if (-not $dev) { Pause-Key; return }
        switch ($c) {
            '1' { & $Tools.Adb -s $dev reboot }
            '2' { & $Tools.Adb -s $dev reboot bootloader }
            '3' { & $Tools.Adb -s $dev reboot fastboot }
            '4' { & $Tools.Adb -s $dev reboot recovery }
        }
    }
    Pause-Key
}

function Ensure-Scrcpy {
    $exe = Join-Path $ScrcpyDir 'scrcpy.exe'
    if (Test-Path -LiteralPath $exe) { return $exe }
    Write-Host '[*] scrcpy not found locally. Downloading latest scrcpy (win64)...' -ForegroundColor Cyan
    if (-not (Test-Path -LiteralPath $ScrcpyDir)) { New-Item -ItemType Directory -Force -Path $ScrcpyDir | Out-Null }
    $rel = Invoke-RestMethod 'https://api.github.com/repos/Genymobile/scrcpy/releases/latest'
    $asset = $rel.assets | Where-Object { $_.name -like '*win64*.zip' } | Select-Object -First 1
    if (-not $asset) { Write-Host '[ERROR] Could not find scrcpy win64 release asset.' -ForegroundColor Red; return $null }
    $zip = Join-Path $RootDir 'scrcpy-win64.zip'
    $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
    if ($curl) { & curl.exe -fSL -o $zip $asset.browser_download_url }
    else { Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -UseBasicParsing }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $tmp = Join-Path $RootDir '_scrcpy_tmp'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
    $sub = Get-ChildItem -LiteralPath $tmp -Directory | Select-Object -First 1
    if ($sub) { Copy-Item -Path (Join-Path $sub.FullName '*') -Destination $ScrcpyDir -Recurse -Force }
    Remove-Item -LiteralPath $tmp, $zip -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $exe) { Write-Host '[OK] scrcpy installed.' -ForegroundColor Green; return $exe }
    return $null
}

function Action-Scrcpy {
    param([hashtable]$Tools)
    $exe = Ensure-Scrcpy
    if (-not $exe) {
        Pause-Key
        return
    }
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    $env:ADB = $Tools.Adb
    Write-Host "[*] Launching scrcpy for $dev ..." -ForegroundColor Cyan
    & $exe -s $dev --no-audio -b 16M --max-fps 60 --window-title "Sahil Tech - Jio STB ($dev)"
    Pause-Key
}

function Action-Shell {
    param([hashtable]$Tools)
    $dev = Ensure-AdbTarget -Adb $Tools.Adb -Interactive
    if (-not $dev) { Pause-Key; return }
    Write-Host "[*] Opening ADB shell for $dev (type 'exit' to return)..." -ForegroundColor Cyan
    & $Tools.Adb -s $dev shell
}

# ============================================================
# MAIN ENTRYPOINT
# ============================================================
try {
    $Tools = Ensure-PlatformTools
} catch {
    Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    Pause-Key
    exit 1
}

if ($Action -ne 'menu') {
    switch ($Action) {
        'ensure-tools' { Write-Host "[OK] ADB=$($Tools.Adb)"; Write-Host "[OK] FASTBOOT=$($Tools.Fastboot)"; exit 0 }
        'auto'     { Action-Auto -Tools $Tools }
        'connect'  { Action-Connect -Tools $Tools }
        'info'     { Action-Info -Tools $Tools }
        'driver'   { Action-Driver }
        'backup'   { Action-Backup -Tools $Tools }
        'apks'     { Action-Apks -Tools $Tools }
        'launcher' { Action-Launcher -Tools $Tools }
        'keyboard' { Action-Keyboard -Tools $Tools }
        'dns'      { Action-Dns -Tools $Tools }
        'ads'      { Action-Ads -Tools $Tools }
        'images'   { Ensure-ReleaseImages | Out-Null }
        'flash'    { Action-Flash -Tools $Tools }
        'reboot'   { Action-Reboot -Tools $Tools }
        'scrcpy'   { Action-Scrcpy -Tools $Tools }
        'shell'    { Action-Shell -Tools $Tools }
    }
    exit 0
}

while ($true) {
    Clear-Host
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host '         SAHIL TECH - JMSC200A MASTER TOOLKIT' -ForegroundColor Green
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host "  Folder : $RootDir"
    Write-Host "  Target : $($script:Target)"
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host ''
    Write-Host '  [1]  FULL AUTO (Backup -> Verify -> Driver -> Flash -> Auto-Config -> Check)' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '  --- MANUAL TOOLS ---' -ForegroundColor Yellow
    Write-Host '  [2]  Connect / Change STB Target (Auto or Manual IP/USB)'
    Write-Host '  [3]  Check Connection & Full Device Info (ADB/Fastboot/USB)'
    Write-Host '  [4]  Install Google USB Driver (for Fastboot)'
    Write-Host '  [5]  Backup Device Info, Settings & Package Lists'
    Write-Host '  [6]  Pull / Install APKs (Single & Split APK safe)'
    Write-Host '  [7]  Switch Default Launcher (CleanYourTV / Projectivy / etc.)'
    Write-Host '  [8]  Switch Default Keyboard (Gboard / LeanKeyboard / etc.)'
    Write-Host '  [9]  Ad-Blocker ON / OFF (AdGuard Private DNS)'
    Write-Host '  [10] Stop / Restore Jio Ads & Bloat (Reversible)'
    Write-Host '  [11] Download / Verify v4.1.0 ROM Images & SHA-256'
    Write-Host '  [12] Flash Custom OS v4.1.0 via fastbootd'
    Write-Host '  [13] Reboot Options (Normal / Bootloader / Fastbootd / Recovery)'
    Write-Host '  [14] Control TV with PC Mouse & Keyboard (scrcpy)'
    Write-Host '  [15] Open ADB Shell'
    Write-Host '  [0]  Exit'
    Write-Host ''
    Write-Host '  By Sahil Tech | Portable Windows Edition' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Green
    $ch = Read-Host 'Choose option (0-15)'
    switch ($ch) {
        '1'  { Action-Auto -Tools $Tools }
        '2'  { Action-Connect -Tools $Tools }
        '3'  { Action-Info -Tools $Tools }
        '4'  { Action-Driver }
        '5'  { Action-Backup -Tools $Tools }
        '6'  { Action-Apks -Tools $Tools }
        '7'  { Action-Launcher -Tools $Tools }
        '8'  { Action-Keyboard -Tools $Tools }
        '9'  { Action-Dns -Tools $Tools }
        '10' { Action-Ads -Tools $Tools }
        '11' { Ensure-ReleaseImages | Out-Null }
        '12' { Action-Flash -Tools $Tools }
        '13' { Action-Reboot -Tools $Tools }
        '14' { Action-Scrcpy -Tools $Tools }
        '15' { Action-Shell -Tools $Tools }
        '0'  { exit 0 }
    }
}
