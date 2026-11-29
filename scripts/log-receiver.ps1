param(
    [int]$Port = 19876
)

# Windows-side UDP real-time log receiver for DuoRDP iPhone diagnostics
# Usage: .\scripts\log-receiver.ps1 -Port 19876

$ErrorActionPreference = "Stop"
$udpClient = New-Object System.Net.Sockets.UdpClient($Port)
$remoteEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)

Write-Host "DuoRDP LAN Log Receiver listening on UDP port $Port ..." -ForegroundColor Cyan
Write-Host "In DuoRDP Debug HUD, set Log Host to this PC's LAN IP and port $Port." -ForegroundColor DarkGray
Write-Host "Press Ctrl+C to stop.`n" -ForegroundColor DarkGray

try {
    while ($true) {
        $bytes = $udpClient.Receive([ref]$remoteEP)
        $line = [System.Text.Encoding]::UTF8.GetString($bytes).TrimEnd()
        $ts = (Get-Date).ToString("HH:mm:ss.fff")
        if ($line -match "\[ERROR\]") {
            Write-Host "[$ts] $line" -ForegroundColor Red
        } elseif ($line -match "\[WARN\]") {
            Write-Host "[$ts] $line" -ForegroundColor Yellow
        } elseif ($line -match "\[FOCUS\]") {
            Write-Host "[$ts] $line" -ForegroundColor Magenta
        } else {
            Write-Host "[$ts] $line" -ForegroundColor Gray
        }
    }
} finally {
    $udpClient.Close()
}
