<#
.SYNOPSIS
    Auto-detect the installed Decktop/DuoRDP Bundle ID on a USB-connected iPhone
    (handling Sideloadly free-account team suffixes such as com.remotectrl.duordp.<TEAM>)
    and pull Library/Caches/duordp-session.log into dist/.
#>
[CmdletBinding()]
param(
    [string]$OutputPath = "dist/device-duordp-session-latest.log",
    [int]$TailLines = 20
)

$ErrorActionPreference = "Stop"
$py = "C:\Users\Lenovo\AppData\Local\Programs\Python\Python312\python.exe"
$pmd = "$env:APPDATA\Python\Python312\Scripts\pymobiledevice3.exe"

if (-not (Test-Path $pmd)) {
    throw "pymobiledevice3 not found at $pmd"
}

$dir = Split-Path -Parent $OutputPath
if ($dir) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
}

Write-Host "[1/2] Detecting installed com.remotectrl.duordp* bundle ID over USB..." -ForegroundColor Cyan
$bundleId = & $pmd apps list | & $py -c "
import sys, json
apps = json.load(sys.stdin)
matches = sorted(k for k in apps.keys() if k.startswith('com.remotectrl.duordp'))
print(matches[0] if matches else '')
"
$bundleId = ($bundleId | Out-String).Trim()
if (-not $bundleId) {
    throw "No com.remotectrl.duordp* app found on connected iPhone. Ensure USB is connected and unlocked."
}

Write-Host "[2/2] Pulling Library/Caches/duordp-session.log from $bundleId -> $OutputPath ..." -ForegroundColor Cyan
& $pmd apps pull $bundleId Library/Caches/duordp-session.log $OutputPath

$lines = Get-Content $OutputPath -Encoding UTF8
Write-Host "Pulled $($lines.Count) lines to $OutputPath. Last $TailLines lines:" -ForegroundColor Green
$lines | Select-Object -Last $TailLines
