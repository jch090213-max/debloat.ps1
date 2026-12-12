$ScriptUrl = "https://raw.githubusercontent.com/jch090213-max/debloat.ps1/main/debloat.ps1"

# Self-elevate to Administrator
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"irm $ScriptUrl | iex`""
    return
}

$Bloat = @(
    "Microsoft.BingNews", "Microsoft.BingWeather", "Microsoft.GetHelp",
    "Microsoft.Getstarted", "Microsoft.MicrosoftSolitaireCollection",
    "Microsoft.MicrosoftOfficeHub", "Microsoft.WindowsFeedbackHub",
    "Microsoft.People", "Microsoft.ZuneMusic", "Microsoft.ZuneVideo"
)

function New-Restore {
    Write-Host "Creating restore point..."
    try { Checkpoint-Computer -Description "Debloater" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; Write-Host "Done." }
    catch { Write-Host "Could not create one (System Protection off, or one was made in the last 24h)." }
}

function Remove-Bloat {
    foreach ($name in $Bloat) {
        $pkg = Get-AppxPackage -Name $name
        if ($pkg) { Write-Host "Removing $name..."; $pkg | Remove-AppxPackage }
    }
}

function Set-HighPerformance {
    Write-Host "Setting High Performance power plan..."
    powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
}

function Enable-GameMode {
    Write-Host "Enabling Game Mode..."
    $path = "HKCU:\Software\Microsoft\GameBar"
    if (-not (Test-Path $path)) { New-Item $path -Force | Out-Null }
    Set-ItemProperty $path -Name AllowAutoGameMode -Value 1 -Type DWord
    Set-ItemProperty $path -Name AutoGameModeEnabled -Value 1 -Type DWord
}

function Clear-Temp {
    Write-Host "Cleaning temp files..."
    Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
}

Clear-Host
Write-Host "=== Gaming PC Debloater ===`n"
Write-Host "  1. Remove bloat apps"
Write-Host "  2. Set High Performance power plan"
Write-Host "  3. Enable Game Mode"
Write-Host "  4. Clean temp files"
Write-Host "  a. All of the above"
Write-Host "  q. Quit`n"

$choice = (Read-Host "Choose (e.g. 1,3 or a)").ToLower() -replace " ", ""
if ($choice -in @("", "q")) { Write-Host "Nothing changed."; return }

$picks = if ($choice -eq "a") { "1","2","3","4" } else { $choice -split "," | Where-Object { $_ -in "1","2","3","4" } }
if (-not $picks) { Write-Host "Nothing valid selected. Nothing changed."; return }

New-Restore
foreach ($p in $picks) {
    switch ($p) {
        "1" { Remove-Bloat }
        "2" { Set-HighPerformance }
        "3" { Enable-GameMode }
        "4" { Clear-Temp }
    }
}
Write-Host "`nDone. Restart your PC to finish. You can close this window."
