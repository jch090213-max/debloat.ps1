$ScriptUrl = "https://raw.githubusercontent.com/jch090213-max/debloat.ps1/main/debloat.ps1"
$ErrorActionPreference = "Stop"

# ---- Self-elevate to Administrator ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"irm $ScriptUrl | iex`""
    return
}

Add-Type -AssemblyName PresentationFramework

# ---- Helpers ----
function Set-Reg($p, $n, $v, $t = "DWord") {
    if (-not (Test-Path $p)) { New-Item $p -Force | Out-Null }
    Set-ItemProperty $p -Name $n -Value $v -Type $t -Force
}
function Del-Reg($p, $n) { Remove-ItemProperty $p -Name $n -ErrorAction SilentlyContinue }
function Svc($n, $mode) {
    if (Get-Service $n -ErrorAction SilentlyContinue) {
        Set-Service $n -StartupType $mode
        if ($mode -eq "Disabled") { Stop-Service $n -Force -ErrorAction SilentlyContinue }
    }
}
$pol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows"
$adv = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"

# ---- Tweak list: T Category Name {Apply} {Undo}  (E = essential, A = advanced) ----
$Tweaks = @()
function T($cat, $name, [scriptblock]$apply, [scriptblock]$undo) {
    $script:Tweaks += [pscustomobject]@{ Cat = $cat; Name = $name; Apply = $apply; Undo = $undo; Box = $null }
}

# Essential
T E "Activity History - Disable" {
    "EnableActivityFeed", "PublishUserActivities", "UploadUserActivities" | % { Set-Reg "$pol\System" $_ 0 }
} {
    "EnableActivityFeed", "PublishUserActivities", "UploadUserActivities" | % { Del-Reg "$pol\System" $_ }
}
T E "ConsumerFeatures - Disable" { Set-Reg "$pol\CloudContent" DisableWindowsConsumerFeatures 1 } { Del-Reg "$pol\CloudContent" DisableWindowsConsumerFeatures }
T E "Delivery Optimization - Disable" { Set-Reg "$pol\DeliveryOptimization" DODownloadMode 0 } { Del-Reg "$pol\DeliveryOptimization" DODownloadMode }
T E "Disk Cleanup - Run" { Start-Process cleanmgr.exe "/lowdisk" } $null
T E "End Task With Right Click - Enable" { Set-Reg "$adv\TaskbarDeveloperSettings" TaskbarEndTask 1 } { Set-Reg "$adv\TaskbarDeveloperSettings" TaskbarEndTask 0 }
T E "File Explorer Automatic Folder Discovery - Disable" {
    $b = "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags"
    Remove-Item $b -Recurse -Force -ErrorAction SilentlyContinue
    Set-Reg "$b\AllFolders\Shell" FolderType "NotSpecified" String
} {
    Del-Reg "HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\Shell\Bags\AllFolders\Shell" FolderType
}
T E "Hibernation - Disable" { powercfg /hibernate off } { powercfg /hibernate on }
T E "Location Tracking - Disable" {
    Set-Reg "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location" Value "Deny" String
} {
    Set-Reg "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location" Value "Allow" String
}
T E "Telemetry - Disable" {
    Set-Reg "$pol\DataCollection" AllowTelemetry 0
    Svc DiagTrack Disabled; Svc dmwappushservice Disabled
} {
    Del-Reg "$pol\DataCollection" AllowTelemetry
    Svc DiagTrack Automatic; Svc dmwappushservice Manual
}
T E "Temporary Files - Remove" { Remove-Item "$env:TEMP\*", "$env:WINDIR\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue } $null
T E "Widgets - Disable" { Set-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Dsh" AllowNewsAndInterests 0 } { Del-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Dsh" AllowNewsAndInterests }
T E "Windows Platform Binary Table (WPBT) - Disable" {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" DisableWpbtExecution 1
} {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" DisableWpbtExecution 0
}

# Advanced
T A "Background Apps - Disable" {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" GlobalUserDisabled 1
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" BackgroundAppGlobalToggle 0
} {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" GlobalUserDisabled 0
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Search" BackgroundAppGlobalToggle 1
}
$edge = @{ HubsSidebarEnabled = 0; EdgeShoppingAssistantEnabled = 0; StartupBoostEnabled = 0; BackgroundModeEnabled = 0; ShowRecommendationsEnabled = 0; PersonalizationReportingEnabled = 0 }
T A "Microsoft Edge - Debloat" {
    $edge.GetEnumerator() | % { Set-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Edge" $_.Key $_.Value }
} {
    $edge.Keys | % { Del-Reg "HKLM:\SOFTWARE\Policies\Microsoft\Edge" $_ }
}
T A "Disable Reserved Storage" { DISM /Online /Set-ReservedStorageState /State:Disabled | Out-Null } { DISM /Online /Set-ReservedStorageState /State:Enabled | Out-Null }
T A "IPv6 - Disable" { Disable-NetAdapterBinding -Name "*" -ComponentID ms_tcpip6 } { Enable-NetAdapterBinding -Name "*" -ComponentID ms_tcpip6 }
T A "IPv6 - Set IPv4 as Preferred" {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" DisabledComponents 32
} {
    Del-Reg "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters" DisabledComponents
}
T A "Right-Click Menu Previous Layout - Enable (Win 11)" {
    Set-Reg "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" "(default)" "" String
} {
    Remove-Item "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}" -Recurse -Force -ErrorAction SilentlyContinue
}
T A "Storage Sense - Disable" {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy" "01" 0
} {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy" "01" 1
}
T A "svchost.exe Splitting - Disable" {
    $kb = [int]((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1KB)
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control" SvcHostSplitThresholdInKB $kb
} {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control" SvcHostSplitThresholdInKB 3670016
}
T A "System Tray Notifications & Calendar - Disable" {
    Set-Reg "HKCU:\Software\Policies\Microsoft\Windows\Explorer" DisableNotificationCenter 1
} {
    Del-Reg "HKCU:\Software\Policies\Microsoft\Windows\Explorer" DisableNotificationCenter
}
T A "Teredo - Disable" { netsh interface teredo set state disabled | Out-Null } { netsh interface teredo set state default | Out-Null }
T A "Visual Effects - Set to Best Performance" {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" VisualFXSetting 2
} {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" VisualFXSetting 0
}
T A "Windows AI - Disable" {
    Set-Reg "$pol\WindowsCopilot" TurnOffWindowsCopilot 1
    Set-Reg "$pol\WindowsAI" DisableAIDataAnalysis 1
} {
    Del-Reg "$pol\WindowsCopilot" TurnOffWindowsCopilot
    Del-Reg "$pol\WindowsAI" DisableAIDataAnalysis
}
T A "Windows Search Indexing - Disable" { Svc WSearch Disabled } { Svc WSearch Automatic; Start-Service WSearch }

# ---- Preference toggles: P "Name" @(path,name,onValue,offValue[,type]) ... ----
$Prefs = @()
function P($n) { $script:Prefs += @{ N = $n; R = $args } }
$pers = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
P "Dark Theme for Windows" @($pers, "AppsUseLightTheme", 0, 1) @($pers, "SystemUsesLightTheme", 0, 1)
P "Enable Long Paths" @("HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem", "LongPathsEnabled", 1, 0)
P "File Explorer File Extensions" @($adv, "HideFileExt", 0, 1)
P "File Explorer Hidden Files" @($adv, "Hidden", 1, 2)
P "Game Mode" @("HKCU:\Software\Microsoft\GameBar", "AutoGameModeEnabled", 1, 0) @("HKCU:\Software\Microsoft\GameBar", "AllowAutoGameMode", 1, 0)
P "Mouse Acceleration" @("HKCU:\Control Panel\Mouse", "MouseSpeed", "1", "0", "String") @("HKCU:\Control Panel\Mouse", "MouseThreshold1", "6", "0", "String") @("HKCU:\Control Panel\Mouse", "MouseThreshold2", "10", "0", "String")
P "Multiplane Overlay" @("HKLM:\SOFTWARE\Microsoft\Windows\Dwm", "OverlayTestMode", $null, 5)
P "Start Menu Bing Search" @("HKCU:\Software\Microsoft\Windows\CurrentVersion\Search", "BingSearchEnabled", 1, 0)
P "Sticky Keys" @("HKCU:\Control Panel\Accessibility\StickyKeys", "Flags", "510", "506", "String")
P "Taskbar Centered Icons (Win 11)" @($adv, "TaskbarAl", 1, 0)

function Get-State($p) {
    $r = $p.R[0]
    try {
        $cur = (Get-ItemProperty $r[0] -Name $r[1] -ErrorAction Stop).($r[1])
        if ($null -eq $r[2]) { return $false }
        return "$cur" -eq "$($r[2])"
    } catch { return ($null -eq $r[2]) }
}
function Set-Pref($p, $on) {
    foreach ($r in $p.R) {
        $v = if ($on) { $r[2] } else { $r[3] }
        $t = if ($r.Count -gt 4) { $r[4] } else { "DWord" }
        if ($null -eq $v) { Del-Reg $r[0] $r[1] } else { Set-Reg $r[0] $r[1] $v $t }
    }
}

# ---- GUI ----
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="Gaming PC Debloater" Width="1000" Height="780" WindowStartupLocation="CenterScreen"
        Background="#0F1626" Foreground="#E6EAF2">
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/><RowDefinition Height="150"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="*"/><ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>
    <ScrollViewer Grid.Row="0" Grid.Column="0" VerticalScrollBarVisibility="Auto"><StackPanel Name="TweakPanel"/></ScrollViewer>
    <ScrollViewer Grid.Row="0" Grid.Column="1" VerticalScrollBarVisibility="Auto"><StackPanel Name="PrefPanel" Margin="16,0,0,0"/></ScrollViewer>
    <TextBox Name="LogBox" Grid.Row="1" Grid.ColumnSpan="2" Margin="0,8,0,8" IsReadOnly="True" TextWrapping="Wrap"
             VerticalScrollBarVisibility="Auto" FontFamily="Consolas" Background="#0A0F1C" Foreground="#9FE8A8"/>
    <StackPanel Grid.Row="2" Grid.ColumnSpan="2" Orientation="Horizontal">
      <Button Name="BtnRun" Content="Run Tweaks" Padding="14,6" Margin="0,0,8,0"/>
      <Button Name="BtnUndo" Content="Undo Selected Tweaks" Padding="14,6" Margin="0,0,8,0"/>
      <Button Name="BtnEss" Content="Select Essential" Padding="14,6" Margin="0,0,8,0"/>
      <Button Name="BtnClear" Content="Clear" Padding="14,6" Margin="0,0,8,0"/>
      <Button Name="BtnExplorer" Content="Restart Explorer" Padding="14,6"/>
    </StackPanel>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$tp = $win.FindName("TweakPanel"); $pp = $win.FindName("PrefPanel"); $LogBox = $win.FindName("LogBox")

function Log($m) {
    $LogBox.AppendText("$m`r`n"); $LogBox.ScrollToEnd()
    $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background)
}
function Add-Header($panel, $text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $text; $tb.FontSize = 15; $tb.Foreground = "#5CB3FF"; $tb.Margin = "0,10,0,4"
    $panel.Children.Add($tb) | Out-Null
}
function Add-Btn($panel, $text, [scriptblock]$click) {
    $b = New-Object Windows.Controls.Button
    $b.Content = $text; $b.Margin = "0,3,0,3"; $b.Padding = "6,5"
    $b.Add_Click($click); $panel.Children.Add($b) | Out-Null
}

foreach ($cat in "E", "A") {
    Add-Header $tp $(if ($cat -eq "E") { "Essential Tweaks" } else { "Advanced Tweaks - CAUTION" })
    foreach ($t in ($Tweaks | ? Cat -eq $cat)) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = $t.Name; $cb.Margin = "0,3,0,3"
        $t.Box = $cb; $tp.Children.Add($cb) | Out-Null
    }
}

Add-Header $pp "Customize Preferences (applied instantly)"
foreach ($p in $Prefs) {
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Content = $p.N; $cb.Margin = "0,3,0,3"; $cb.Tag = $p
    $cb.IsChecked = Get-State $p
    $cb.Add_Click({
        param($s, $e)
        try { Set-Pref $s.Tag ([bool]$s.IsChecked); Log "$($s.Tag.N): $(if ($s.IsChecked) { 'on' } else { 'off' })" }
        catch { Log "Failed: $($_.Exception.Message)" }
    })
    $pp.Children.Add($cb) | Out-Null
}

Add-Header $pp "Performance Plans - NOT FOR LAPTOPS"
Add-Btn $pp "Ultimate Performance Profile - Enable" {
    try {
        $o = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 | Out-String
        if ($o -match '([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12})') { powercfg /setactive $Matches[1]; Log "Ultimate Performance plan active." }
        else { Log "Could not create the Ultimate Performance plan on this PC." }
    } catch { Log "Failed: $($_.Exception.Message)" }
}
Add-Btn $pp "Back to Balanced Power Plan" {
    powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; Log "Balanced plan active."
}

$win.FindName("BtnRun").Add_Click({
    $sel = @($Tweaks | ? { $_.Box.IsChecked })
    if (-not $sel) { Log "Nothing selected."; return }
    Log "Creating restore point..."
    try { Checkpoint-Computer -Description "Debloater" -RestorePointType MODIFY_SETTINGS; Log "Restore point created." }
    catch { Log "No restore point (System Protection off, or one was made in the last 24h). Continuing." }
    foreach ($t in $sel) {
        Log "Applying: $($t.Name)"
        try { & $t.Apply } catch { Log "  Failed: $($_.Exception.Message)" }
    }
    Log "Finished. Restart your PC for everything to take effect."
})
$win.FindName("BtnUndo").Add_Click({
    $sel = @($Tweaks | ? { $_.Box.IsChecked })
    if (-not $sel) { Log "Nothing selected."; return }
    foreach ($t in $sel) {
        if (-not $t.Undo) { Log "No undo for: $($t.Name)"; continue }
        Log "Undoing: $($t.Name)"
        try { & $t.Undo } catch { Log "  Failed: $($_.Exception.Message)" }
    }
    Log "Finished. Restart your PC for everything to take effect."
})
$win.FindName("BtnEss").Add_Click({ $Tweaks | ? { $_.Cat -eq "E" -and $_.Name -notmatch "Disk Cleanup" } | % { $_.Box.IsChecked = $true } })
$win.FindName("BtnClear").Add_Click({ $Tweaks | % { $_.Box.IsChecked = $false } })
$win.FindName("BtnExplorer").Add_Click({ Stop-Process -Name explorer -Force; Log "Explorer restarted." })

Log "Ready. Tick tweaks on the left and press Run Tweaks. A restore point is created first."
$win.ShowDialog() | Out-Null
