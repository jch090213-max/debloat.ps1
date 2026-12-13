$ScriptUrl = "https://raw.githubusercontent.com/jch090213-max/debloat.ps1/main/debloat.ps1"
$DefaultTheme = "Midnight Blue"   # Midnight Blue, Pure Black, Light, Hacker Green, Purple Haze, Crimson
$ErrorActionPreference = "Stop"

# ---- Self-elevate to Administrator ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -NoExit -ExecutionPolicy Bypass -Command `"irm $ScriptUrl | iex`""
    return
}

Add-Type -AssemblyName PresentationFramework

# ---- RAM cleaner (empties working sets, flushes modified pages, purges the standby list) ----
if (-not ([System.Management.Automation.PSTypeName]'MemCleaner').Type) {
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class MemCleaner {
    [DllImport("ntdll.dll")] static extern int RtlAdjustPrivilege(int privilege, bool enable, bool currentThread, out bool wasEnabled);
    [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int infoClass, ref int info, int length);
    public static int Run(int command) {
        bool old;
        RtlAdjustPrivilege(13, true, false, out old);
        return NtSetSystemInformation(80, ref command, 4);
    }
}
'@
}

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
$sysprof = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"

# ---- Tweak list: T Category Name {Apply} {Undo}
#      E = essential, S = safe services/tasks, C = services only if you don't use them, A = advanced ----
$Tweaks = @()
function T($cat, $name, [scriptblock]$apply, [scriptblock]$undo) {
    $script:Tweaks += [pscustomobject]@{ Cat = $cat; Name = $name; Apply = $apply; Undo = $undo; Box = $null }
}

# ======== Essential ========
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
T E "Telemetry - Disable (sends usage data to Microsoft)" {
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

# ======== Services & background tasks (every item says what it turns off) ========
function SvcT($cat, $svc, $label, $default) {
    T $cat $label ([scriptblock]::Create("Svc '$svc' Disabled")) ([scriptblock]::Create("Svc '$svc' $default"))
}

# Safe: nothing most PCs use. Undo restores the Windows default.
SvcT S Fax "Fax Service - faxing, nobody uses it" Manual
SvcT S MapsBroker "Downloaded Maps Manager - offline maps" Automatic
SvcT S RetailDemo "Retail Demo Service - store display demo mode" Manual
SvcT S WMPNetworkSvc "Media Player Network Sharing - streaming media to other devices" Manual
SvcT S WerSvc "Windows Error Reporting - sends crash reports to Microsoft" Manual
SvcT S lfsvc "Geolocation Service - lets apps know your location" Manual
SvcT S PhoneSvc "Phone Service - Phone Link calling features" Manual
SvcT S WalletService "Wallet Service - Microsoft Wallet payments" Manual
SvcT S SEMgrSvc "Payments and NFC Manager - tap-to-pay hardware" Manual
SvcT S wisvc "Windows Insider Service - Insider preview builds" Manual
SvcT S WpcMonSvc "Parental Controls - Microsoft Family monitoring" Manual

$Tasks = @(
    @("\Microsoft\Windows\Application Experience\", "Microsoft Compatibility Appraiser"),
    @("\Microsoft\Windows\Application Experience\", "ProgramDataUpdater"),
    @("\Microsoft\Windows\Customer Experience Improvement Program\", "Consolidator"),
    @("\Microsoft\Windows\Customer Experience Improvement Program\", "UsbCeip"),
    @("\Microsoft\Windows\Windows Error Reporting\", "QueueReporting")
)
function Set-Tasks($on) {
    foreach ($t in $Tasks) {
        $x = Get-ScheduledTask -TaskPath $t[0] -TaskName $t[1] -ErrorAction SilentlyContinue
        if ($x) { if ($on) { Enable-ScheduledTask -InputObject $x | Out-Null } else { Disable-ScheduledTask -InputObject $x | Out-Null } }
    }
}
T S "Telemetry Scheduled Tasks - compatibility appraiser and customer experience data collection" { Set-Tasks $false } { Set-Tasks $true }

# Caution: fine for many people, but breaks something if you use it.
SvcT C Spooler "Print Spooler - printing (ONLY if you never print)" Automatic
SvcT C SysMain "SysMain / Superfetch - preloads apps into RAM (ONLY on SSD PCs)" Automatic
SvcT C TabletInputService "Touch Keyboard & Handwriting - on-screen keyboard (ONLY if no touchscreen)" Manual
SvcT C TermService "Remote Desktop Services - connecting in remotely (ONLY if you never use it)" Manual
SvcT C SCardSvr "Smart Card - smart card readers (ONLY if you don't use any)" Manual

# ======== Advanced ========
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
T A "Windows Search Indexing - Disable (file search gets slower)" { Svc WSearch Disabled } { Svc WSearch Automatic; Start-Service WSearch }
T A "Gaming Priority Tweaks - Enable (CPU/GPU priority for games, no network throttling)" {
    Set-Reg $sysprof NetworkThrottlingIndex 0xffffffff
    Set-Reg $sysprof SystemResponsiveness 0
    Set-Reg "$sysprof\Tasks\Games" "GPU Priority" 8
    Set-Reg "$sysprof\Tasks\Games" "Priority" 6
    Set-Reg "$sysprof\Tasks\Games" "Scheduling Category" "High" String
    Set-Reg "$sysprof\Tasks\Games" "SFIO Priority" "High" String
} {
    Set-Reg $sysprof NetworkThrottlingIndex 10
    Set-Reg $sysprof SystemResponsiveness 20
    Set-Reg "$sysprof\Tasks\Games" "Priority" 2
    Set-Reg "$sysprof\Tasks\Games" "Scheduling Category" "Medium" String
    Set-Reg "$sysprof\Tasks\Games" "SFIO Priority" "Normal" String
}
T A "Hardware-Accelerated GPU Scheduling - Enable (needs a supported GPU and driver)" {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" HwSchMode 2
} {
    Del-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers" HwSchMode
}
T A "Power Throttling - Disable (desktops only)" {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling" PowerThrottlingOff 1
} {
    Del-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling" PowerThrottlingOff
}

T A "Game DVR / Background Recording - Disable (Game Bar capture off, Xbox services untouched)" {
    Set-Reg "HKCU:\System\GameConfigStore" GameDVR_Enabled 0
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" AppCaptureEnabled 0
    Set-Reg "$pol\GameDVR" AllowGameDVR 0
} {
    Set-Reg "HKCU:\System\GameConfigStore" GameDVR_Enabled 1
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR" AppCaptureEnabled 1
    Del-Reg "$pol\GameDVR" AllowGameDVR
}
T A "Network Latency (Nagle's Algorithm) - Disable" {
    Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces" | % {
        Set-Reg $_.PSPath TcpAckFrequency 1
        Set-Reg $_.PSPath TCPNoDelay 1
    }
} {
    Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces" | % {
        Del-Reg $_.PSPath TcpAckFrequency
        Del-Reg $_.PSPath TCPNoDelay
    }
}
T A "CPU Power Tuning - Full Speed, No Core Parking (desktops only, CPU runs hotter)" {
    Enable-Ultimate; Tune-Cpu
} {
    powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
}
T A "Memory Integrity / VBS - Disable (LOWERS SECURITY, small FPS gain, needs restart)" {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" Enabled 0
} {
    Set-Reg "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity" Enabled 1
}

# Tweaks the one-click Max Performance button applies
$MaxSet = @(
    "Background Apps - Disable",
    "Visual Effects - Set to Best Performance",
    "Gaming Priority Tweaks - Enable (CPU/GPU priority for games, no network throttling)",
    "Hardware-Accelerated GPU Scheduling - Enable (needs a supported GPU and driver)",
    "Power Throttling - Disable (desktops only)",
    "Game DVR / Background Recording - Disable (Game Bar capture off, Xbox services untouched)",
    "Network Latency (Nagle's Algorithm) - Disable"
)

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

# ---- Themes for this tool's window (Bg window, Fg text, Accent headers/borders, Btn buttons, Log log box) ----
$Themes = [ordered]@{
    "Midnight Blue" = @{ Bg = "#0F1626"; Fg = "#E6EAF2"; Accent = "#5CB3FF"; Btn = "#1B2A47"; BtnHover = "#27406B"; LogBg = "#0A0F1C"; LogFg = "#9FE8A8" }
    "Pure Black"    = @{ Bg = "#000000"; Fg = "#F2F2F2"; Accent = "#FFFFFF"; Btn = "#1A1A1A"; BtnHover = "#333333"; LogBg = "#0A0A0A"; LogFg = "#CCCCCC" }
    "Light"         = @{ Bg = "#F3F5F9"; Fg = "#1B1F2A"; Accent = "#0A63C9"; Btn = "#E1E6F0"; BtnHover = "#CCD6EA"; LogBg = "#FFFFFF"; LogFg = "#1B5E20" }
    "Hacker Green"  = @{ Bg = "#050A05"; Fg = "#C8FFC8"; Accent = "#00FF66"; Btn = "#0E2A12"; BtnHover = "#164A1F"; LogBg = "#020502"; LogFg = "#00FF66" }
    "Purple Haze"   = @{ Bg = "#171028"; Fg = "#EDE6FF"; Accent = "#B388FF"; Btn = "#2A1F4A"; BtnHover = "#41306E"; LogBg = "#0F0A1C"; LogFg = "#D1B8FF" }
    "Crimson"       = @{ Bg = "#1A0D0F"; Fg = "#F5E6E8"; Accent = "#FF4D5E"; Btn = "#341A1E"; BtnHover = "#512A31"; LogBg = "#100708"; LogFg = "#FFB3BB" }
}

# ---- GUI (all colours come from the brushes in Window.Resources, so themes switch live) ----
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Gaming PC Debloater" Width="1050" Height="820" WindowStartupLocation="CenterScreen"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}">
  <Window.Resources>
    <SolidColorBrush x:Key="BgBrush" Color="#0F1626"/>
    <SolidColorBrush x:Key="FgBrush" Color="#E6EAF2"/>
    <SolidColorBrush x:Key="AccentBrush" Color="#5CB3FF"/>
    <SolidColorBrush x:Key="BtnBrush" Color="#1B2A47"/>
    <SolidColorBrush x:Key="BtnHoverBrush" Color="#27406B"/>
    <SolidColorBrush x:Key="LogBgBrush" Color="#0A0F1C"/>
    <SolidColorBrush x:Key="LogFgBrush" Color="#9FE8A8"/>
    <Style TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource BtnBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter Property="Background" Value="{DynamicResource BtnHoverBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="12">
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/><RowDefinition Height="150"/><RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="1.2*"/><ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>
    <ScrollViewer Grid.Row="0" Grid.Column="0" VerticalScrollBarVisibility="Auto"><StackPanel Name="TweakPanel"/></ScrollViewer>
    <ScrollViewer Grid.Row="0" Grid.Column="1" VerticalScrollBarVisibility="Auto"><StackPanel Name="PrefPanel" Margin="16,0,0,0"/></ScrollViewer>
    <TextBox Name="LogBox" Grid.Row="1" Grid.ColumnSpan="2" Margin="0,8,0,8" IsReadOnly="True" TextWrapping="Wrap"
             VerticalScrollBarVisibility="Auto" FontFamily="Consolas"
             Background="{DynamicResource LogBgBrush}" Foreground="{DynamicResource LogFgBrush}" BorderBrush="{DynamicResource AccentBrush}"/>
    <WrapPanel Grid.Row="2" Grid.ColumnSpan="2">
      <Button Name="BtnRun" Content="Run Tweaks" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnUndo" Content="Undo Selected Tweaks" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnEss" Content="Select Essential" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnSvc" Content="Select Safe Services" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnClear" Content="Clear" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnStartup" Content="Startup Apps" Padding="14,6" Margin="0,0,8,6"/>
      <Button Name="BtnExplorer" Content="Restart Explorer" Padding="14,6" Margin="0,0,8,6"/>
    </WrapPanel>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$tp = $win.FindName("TweakPanel"); $pp = $win.FindName("PrefPanel"); $LogBox = $win.FindName("LogBox")
$ColorBoxes = @{}
$script:Syncing = $false

function Log($m) {
    $LogBox.AppendText("$m`r`n"); $LogBox.ScrollToEnd()
    $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background)
}
function Set-Theme($name, [switch]$quiet) {
    $t = $Themes[$name]
    if (-not $t) { return }
    $conv = New-Object Windows.Media.BrushConverter
    foreach ($k in "Bg", "Fg", "Accent", "Btn", "BtnHover", "LogBg", "LogFg") {
        $win.Resources["${k}Brush"] = $conv.ConvertFromString($t[$k])
    }
    $script:Syncing = $true
    foreach ($k in $ColorBoxes.Keys) { $ColorBoxes[$k].Text = $t[$k] }
    $script:Syncing = $false
    if (-not $quiet) { Log "Theme: $name" }
}
function Add-Header($panel, $text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $text; $tb.FontSize = 15; $tb.Margin = "0,10,0,4"
    $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, "AccentBrush")
    $panel.Children.Add($tb) | Out-Null
}
function Add-Btn($panel, $text, [scriptblock]$click) {
    $b = New-Object Windows.Controls.Button
    $b.Content = $text; $b.Margin = "0,3,0,3"; $b.Padding = "6,5"
    $b.Add_Click($click); $panel.Children.Add($b) | Out-Null
}
function Confirm($text, $title) {
    ([Windows.MessageBox]::Show($text, $title, "YesNo", "Warning")) -eq "Yes"
}
function New-Restore {
    Log "Creating restore point..."
    try { Checkpoint-Computer -Description "Debloater" -RestorePointType MODIFY_SETTINGS; Log "Restore point created." }
    catch { Log "No restore point (System Protection off, or one was made in the last 24h). Continuing." }
}
function Clean-Ram {
    try {
        $before = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
        $res = 0
        foreach ($c in 2, 3, 4) { $res = [MemCleaner]::Run($c) }
        Start-Sleep -Seconds 1
        $after = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
        if ($res -ne 0) { Log "RAM clean returned status $res (some steps may have been refused)." }
        Log ("RAM cleaned: free memory {0:N0} MB -> {1:N0} MB. Windows refills its cache over time, so this helps most right before launching a game." -f ($before / 1KB), ($after / 1KB))
    } catch { Log "RAM clean failed: $($_.Exception.Message)" }
}
function Enable-Ultimate {
    try {
        $o = powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 | Out-String
        if ($o -match '([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12})') { powercfg /setactive $Matches[1]; Log "Ultimate Performance plan active." }
        else { Log "Could not create the Ultimate Performance plan on this PC." }
    } catch { Log "Failed: $($_.Exception.Message)" }
}

# Keeps the CPU at full speed with no core parking on the ACTIVE plan (Balanced is never touched)
function Tune-Cpu {
    $c = "SCHEME_CURRENT"
    powercfg /setacvalueindex $c SUB_PROCESSOR PROCTHROTTLEMIN 100
    powercfg /setacvalueindex $c SUB_PROCESSOR PROCTHROTTLEMAX 100
    powercfg /setacvalueindex $c SUB_PROCESSOR CPMINCORES 100
    powercfg /setacvalueindex $c SUB_PROCESSOR PERFBOOSTMODE 2
    powercfg /setacvalueindex $c SUB_PCIEXPRESS ASPM 0
    powercfg /setacvalueindex $c 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
    powercfg /setactive $c
    Log "CPU tuned: full clock speed, no core parking, PCIe and USB power saving off."
}

# Game Boost: closes known background apps and pauses services until restart. Nothing is changed permanently.
$BoostProcs = "OneDrive", "Teams", "ms-teams", "Widgets", "WidgetService", "YourPhone", "PhoneExperienceHost", "Cortana", "Skype", "SkypeApp", "SkypeBackgroundHost", "AdobeIPCBroker", "CCXProcess", "CCLibrary", "AdobeUpdateService"
$BoostSvcs = "WSearch", "SysMain", "DiagTrack", "WerSvc", "MapsBroker"
$script:BoostStopped = @()
function Get-BoostTargets {
    [pscustomobject]@{
        Procs = @(Get-Process -Name $BoostProcs -ErrorAction SilentlyContinue)
        Svcs  = @(Get-Service -Name $BoostSvcs -ErrorAction SilentlyContinue | ? Status -eq "Running")
    }
}
function Start-GameBoost {
    $t = Get-BoostTargets
    foreach ($p in $t.Procs) { try { Stop-Process -Id $p.Id -Force; Log "Closed app: $($p.ProcessName)" } catch { } }
    foreach ($s in $t.Svcs) { try { Stop-Service $s.Name -Force; $script:BoostStopped += $s.Name; Log "Paused service: $($s.DisplayName)" } catch { } }
    Log "Game Boost: closed $($t.Procs.Count) app process(es), paused $($t.Svcs.Count) service(s). Nothing was changed permanently."
}
function Stop-GameBoost {
    foreach ($n in $script:BoostStopped) { try { Start-Service $n; Log "Resumed service: $n" } catch { } }
    $script:BoostStopped = @()
    Log "Game Boost ended. Closed apps (OneDrive etc.) come back when you sign out or restart."
}

$heads = [ordered]@{
    E = "Essential Tweaks"
    S = "Services & Background Tasks - Safe to Disable"
    C = "Services - Only If You Don't Use Them (CAUTION)"
    A = "Advanced Tweaks - CAUTION"
}
foreach ($cat in $heads.Keys) {
    Add-Header $tp $heads[$cat]
    foreach ($t in ($Tweaks | ? Cat -eq $cat)) {
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = $t.Name; $cb.Margin = "0,3,0,3"
        $t.Box = $cb; $tp.Children.Add($cb) | Out-Null
    }
}

Add-Header $pp "Theme (this tool's look, resets each launch)"
$themeRow = New-Object Windows.Controls.WrapPanel
foreach ($n in $Themes.Keys) {
    $b = New-Object Windows.Controls.Button
    $b.Content = $n; $b.Tag = $n; $b.Margin = "0,3,6,3"; $b.Padding = "8,4"
    $b.Add_Click({ param($s, $e) Set-Theme $s.Tag })
    $themeRow.Children.Add($b) | Out-Null
}
$pp.Children.Add($themeRow) | Out-Null

# ---- Custom colour editor: type a hex code (#FF8800) or a colour name (Orange); it applies as you type ----
Add-Header $pp "Custom Colors (hex like #FF8800, or a name like Orange)"
$ColorLabels = [ordered]@{
    Bg = "Window background"; Fg = "Text"; Accent = "Headers & borders"; Btn = "Buttons"
    BtnHover = "Button hover"; LogBg = "Log background"; LogFg = "Log text"
}
foreach ($k in $ColorLabels.Keys) {
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = "Horizontal"; $row.Margin = "0,2,0,2"

    $lbl = New-Object Windows.Controls.TextBlock
    $lbl.Text = $ColorLabels[$k]; $lbl.Width = 140; $lbl.VerticalAlignment = "Center"

    $sw = New-Object Windows.Controls.Border
    $sw.Width = 20; $sw.Height = 20; $sw.Margin = "0,0,8,0"; $sw.BorderThickness = "1"; $sw.BorderBrush = "#888888"
    $sw.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, "${k}Brush")

    $tb = New-Object Windows.Controls.TextBox
    $tb.Width = 100; $tb.Tag = $k
    $tb.SetResourceReference([Windows.Controls.TextBox]::BackgroundProperty, "BtnBrush")
    $tb.SetResourceReference([Windows.Controls.TextBox]::ForegroundProperty, "FgBrush")
    $tb.SetResourceReference([Windows.Controls.TextBox]::BorderBrushProperty, "AccentBrush")
    $tb.SetResourceReference([Windows.Controls.TextBox]::CaretBrushProperty, "FgBrush")
    $tb.Add_TextChanged({
        param($s, $e)
        if ($script:Syncing) { return }
        try {
            $b = (New-Object Windows.Media.BrushConverter).ConvertFromString($s.Text.Trim())
            if ($b) { $win.Resources["$($s.Tag)Brush"] = $b }
        } catch { }   # ignore half-typed codes
    })
    $ColorBoxes[$k] = $tb

    $row.Children.Add($lbl) | Out-Null; $row.Children.Add($sw) | Out-Null; $row.Children.Add($tb) | Out-Null
    $pp.Children.Add($row) | Out-Null
}
Add-Btn $pp "Copy My Colors (to keep them)" {
    $parts = foreach ($k in $ColorLabels.Keys) { "$k = `"$($ColorBoxes[$k].Text.Trim())`"" }
    [Windows.Clipboard]::SetText("    `"My Theme`" = @{ " + ($parts -join "; ") + " }")
    Log "Copied. Paste that line into the `$Themes list in debloat.ps1 on GitHub to keep your colors."
}

Add-Header $pp "One-Click Performance"
Add-Btn $pp "MAX PERFORMANCE MODE" {
    $msg = "Max Performance Mode will:`n`n- Switch to the Ultimate Performance power plan (skipped on laptops)`n- Turn on Game Mode`n- Set Windows visual effects to best performance`n- Turn off background apps and power throttling`n- Apply gaming CPU/GPU/network priority tweaks and GPU scheduling`n- Turn off Game Bar background recording and network delay (Nagle)`n- Keep the CPU at full speed with no core parking (desktops only; runs hotter)`n- Close known background apps (OneDrive, Teams, Widgets, etc.) and pause search indexing, Superfetch and telemetry until you restart`n- Clean RAM`n`nSave your work first. A restore point is created first. Continue?"
    if (-not (Confirm $msg "Max Performance Mode")) { return }
    New-Restore
    foreach ($t in ($Tweaks | ? { $_.Name -in $MaxSet })) {
        Log "Applying: $($t.Name)"
        try { & $t.Apply } catch { Log "  Failed: $($_.Exception.Message)" }
    }
    try { Set-Pref ($Prefs | ? { $_.N -eq "Game Mode" }) $true; Log "Game Mode on." } catch { Log "Game Mode failed: $($_.Exception.Message)" }
    if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) { Log "Laptop detected: skipping the Ultimate Performance plan." } else { Enable-Ultimate; Tune-Cpu }
    Start-GameBoost
    Clean-Ram
    Log "Max Performance Mode done. Restart your PC for the permanent tweaks to take effect. Press End Game Boost to resume paused services."
}
Add-Btn $pp "Clean RAM Now" { Clean-Ram }
Add-Btn $pp "Game Boost - Close Background Apps & Pause Services" {
    $t = Get-BoostTargets
    if (-not $t.Procs -and -not $t.Svcs) { Log "Game Boost: nothing to close right now."; return }
    $list = (@($t.Procs | % { "App: $($_.ProcessName)" } | Select-Object -Unique) + @($t.Svcs | % { "Service: $($_.DisplayName)" })) -join "`n"
    if (-not (Confirm "Game Boost will close these and pause the services until you restart or press End Game Boost. Save your work first.`n`n$list`n`nContinue?" "Game Boost")) { return }
    Start-GameBoost
}
Add-Btn $pp "End Game Boost - Resume Paused Services" { Stop-GameBoost }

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
Add-Btn $pp "Ultimate Performance Profile - Enable" { Enable-Ultimate }
Add-Btn $pp "Back to Balanced Power Plan" { powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; Log "Balanced plan active." }

$win.FindName("BtnRun").Add_Click({
    $sel = @($Tweaks | ? { $_.Box.IsChecked })
    if (-not $sel) { Log "Nothing selected."; return }
    if (-not (Confirm "Apply $($sel.Count) selected tweak(s)? A restore point is created first." "Run Tweaks")) { return }
    New-Restore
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
$win.FindName("BtnSvc").Add_Click({ $Tweaks | ? { $_.Cat -eq "S" } | % { $_.Box.IsChecked = $true } })
$win.FindName("BtnClear").Add_Click({ $Tweaks | % { $_.Box.IsChecked = $false } })
$win.FindName("BtnStartup").Add_Click({ Start-Process "ms-settings:startupapps" })
$win.FindName("BtnExplorer").Add_Click({ Stop-Process -Name explorer -Force; Log "Explorer restarted." })

Set-Theme $DefaultTheme -quiet
Log "Ready. Tick tweaks on the left and press Run Tweaks, or use MAX PERFORMANCE MODE on the right. A restore point is created first."
$win.ShowDialog() | Out-Null
