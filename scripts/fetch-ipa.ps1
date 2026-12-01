<#
.SYNOPSIS
    Sync CI bot OTA commit from github -> local -> origin, download latest Release IPA,
    and verify both main app and WidgetExtension Info.plist metadata.
#>
[CmdletBinding()]
param(
    [string]$Tag = "v0.1.0",
    [string]$OutputPath = "dist/DuoRDP-unsigned.ipa",
    [switch]$SkipGitSync
)

$ErrorActionPreference = "Stop"
$py = "C:\Users\Lenovo\AppData\Local\Programs\Python\Python312\python.exe"

if (-not $SkipGitSync) {
    Write-Host "[1/3] Syncing github master -> local -> origin..." -ForegroundColor Cyan
    git pull --ff-only github master
    git push origin master
}

$dir = Split-Path -Parent $OutputPath
if ($dir) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
}

$url = "https://github.com/woxieao/RemoteCtrl/releases/download/$Tag/DuoRDP-unsigned.ipa"
Write-Host "[2/3] Downloading $url -> $OutputPath ..." -ForegroundColor Cyan
curl.exe -fL $url -o $OutputPath

Write-Host "[3/3] Verifying IPA metadata..." -ForegroundColor Cyan
& $py -c "
import zipfile, plistlib, os, sys
p = sys.argv[1]
print('IPA bytes:', os.path.getsize(p))
with zipfile.ZipFile(p) as z:
    for inner in ['Payload/DuoRDP.app/Info.plist', 'Payload/DuoRDP.app/PlugIns/DuoRDPWidget.appex/Info.plist']:
        info = plistlib.loads(z.read(inner))
        print(inner, '-> display:', info.get('CFBundleDisplayName'), 'bundle:', info.get('CFBundleIdentifier'), 'ver:', info.get('CFBundleShortVersionString'), 'build:', info.get('CFBundleVersion'))
" $OutputPath
