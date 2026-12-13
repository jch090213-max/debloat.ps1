
Clear-Host

Write-Host ""
Write-Host "       ██╗ ██████╗██╗  ██╗" -ForegroundColor Cyan
Write-Host "       ██║██╔════╝██║  ██║" -ForegroundColor Cyan
Write-Host "       ██║██║     ███████║" -ForegroundColor Cyan
Write-Host "  ██   ██║██║     ██╔══██║" -ForegroundColor Cyan
Write-Host "  ╚█████╔╝╚██████╗██║  ██║" -ForegroundColor Cyan
Write-Host "   ╚════╝  ╚═════╝╚═╝  ╚═╝" -ForegroundColor Cyan
Write-Host ""
Write-Host "       JCH TWEAKING SOFTWARE" -ForegroundColor White
Write-Host "       Initialising..." -ForegroundColor DarkGray
Write-Host ""


$DefaultTheme = "Volt"   # Midnight Blue, Pure Black, Light, Hacker Green, Purple Haze, Crimson
$ErrorActionPreference = "Stop"

# ---- Self-elevate to Administrator ----
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    if (-not $PSCommandPath) { throw "Run the saved debloat.ps1 file locally." }
    Start-Process powershell -Verb RunAs -ArgumentList ('-NoProfile -File "{0}"' -f $PSCommandPath)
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

# ---- Extra privacy / clean-up tweaks ----
$cdm = "HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
$cdmKeys = "SubscribedContent-338387Enabled", "SubscribedContent-338388Enabled", "SubscribedContent-338389Enabled", "SubscribedContent-353694Enabled", "SubscribedContent-353696Enabled", "SystemPaneSuggestionsEnabled", "SoftLandingEnabled", "RotatingLockScreenEnabled", "OemPreInstalledAppsEnabled", "PreInstalledAppsEnabled", "SilentInstalledAppsEnabled"
T E "Advertising ID - Disable (stops personalised ad tracking)" {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" Enabled 0
} {
    Set-Reg "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" Enabled 1
}
T E "Tips, Suggestions & Lock Screen Ads - Disable" {
    $cdmKeys | % { Set-Reg $cdm $_ 0 }
} {
    $cdmKeys | % { Set-Reg $cdm $_ 1 }
}
T E "Feedback Requests - Disable (stops 'rate Windows' pop-ups)" {
    Set-Reg "HKCU:\Software\Microsoft\Siuf\Rules" NumberOfSIUFInPeriod 0
} {
    Del-Reg "HKCU:\Software\Microsoft\Siuf\Rules" NumberOfSIUFInPeriod
}
$BloatApps = "Microsoft.BingNews", "Microsoft.BingWeather", "Microsoft.GetHelp", "Microsoft.Getstarted", "Microsoft.MicrosoftSolitaireCollection", "Microsoft.MicrosoftOfficeHub", "Microsoft.WindowsFeedbackHub", "Microsoft.People", "Microsoft.ZuneMusic", "Microsoft.ZuneVideo", "Microsoft.SkypeApp", "Microsoft.MixedReality.Portal"
T B "Preinstalled Apps - Remove: News, Weather, Get Help, Tips, Solitaire, Office hub, Feedback Hub, People, Groove Music, Movies & TV, Skype, Mixed Reality (reinstall from the Microsoft Store if needed)" {
    foreach ($n in $BloatApps) { Get-AppxPackage -Name $n -ErrorAction SilentlyContinue | Remove-AppxPackage -ErrorAction SilentlyContinue }
} $null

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

# ---- Themes (Bg window, Fg text, Accent highlights, Btn buttons, BtnHover active item, Panel cards+sidebar, Log log box) ----
$ThemeKeys = "Bg", "Fg", "Accent", "Btn", "BtnHover", "Panel", "LogBg", "LogFg"
$Themes = [ordered]@{
    "Volt" = @{ Bg="#0D1014"; Fg="#F1F4F7"; Accent="#C0FA57"; Btn="#252B34"; BtnHover="#313B45"; Panel="#181D24"; LogBg="#11151B"; LogFg="#CED8E3" }
    "Glacier" = @{ Bg="#07121D"; Fg="#E5F6FF"; Accent="#5BE5FF"; Btn="#163345"; BtnHover="#21516A"; Panel="#0E2132"; LogBg="#061019"; LogFg="#A4ECFF" }
    "Midnight Blue" = @{ Bg = "#0B1120"; Fg = "#E6EAF2"; Accent = "#4DA3FF"; Btn = "#1B2A47"; BtnHover = "#27406B"; Panel = "#121B2E"; LogBg = "#070B14"; LogFg = "#9FE8A8" }
    "Pure Black"    = @{ Bg = "#000000"; Fg = "#F2F2F2"; Accent = "#FFFFFF"; Btn = "#1E1E1E"; BtnHover = "#3A3A3A"; Panel = "#0F0F0F"; LogBg = "#080808"; LogFg = "#CCCCCC" }
    "Light"         = @{ Bg = "#EEF1F6"; Fg = "#1B1F2A"; Accent = "#0A63C9"; Btn = "#DDE3EE"; BtnHover = "#C5D1E8"; Panel = "#FFFFFF"; LogBg = "#FFFFFF"; LogFg = "#1B5E20" }
    "Hacker Green"  = @{ Bg = "#030803"; Fg = "#C8FFC8"; Accent = "#00E060"; Btn = "#0E2A12"; BtnHover = "#164A1F"; Panel = "#08120A"; LogBg = "#020502"; LogFg = "#00FF66" }
    "Purple Haze"   = @{ Bg = "#120C21"; Fg = "#EDE6FF"; Accent = "#B388FF"; Btn = "#2A1F4A"; BtnHover = "#41306E"; Panel = "#1A1230"; LogBg = "#0C0817"; LogFg = "#D1B8FF" }
    "Crimson"       = @{ Bg = "#140A0C"; Fg = "#F5E6E8"; Accent = "#FF4D5E"; Btn = "#341A1E"; BtnHover = "#512A31"; Panel = "#1E1013"; LogBg = "#0C0507"; LogFg = "#FFB3BB" }
}
$ColorLabels = [ordered]@{
    Bg = "Window background"; Panel = "Cards & sidebar"; Fg = "Text"; Accent = "Highlights"
    Btn = "Buttons"; BtnHover = "Active menu item"; LogBg = "Log background"; LogFg = "Log text"
}
$RiskOf = @{ E = "Standard"; S = "Service"; B = "Removal"; C = "Caution"; A = "Advanced" }
$RiskColor = @{ Standard = "#65DCB5"; Service = "#86C7FF"; Removal = "#FFB020"; Caution = "#FFB020"; Advanced = "#FF5C5C" }

# ---- GUI (all colours come from the brushes in Window.Resources, so themes switch live) ----
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JCH   /   Windows Tuning Studio" Width="1190" Height="810" UseLayoutRounding="True" MinWidth="1000" MinHeight="640"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13"
        Background="{DynamicResource BgBrush}" Foreground="{DynamicResource FgBrush}">
  <Window.Resources>
    <SolidColorBrush x:Key="BgBrush" Color="#0B1120"/>
    <SolidColorBrush x:Key="FgBrush" Color="#E6EAF2"/>
    <SolidColorBrush x:Key="AccentBrush" Color="#4DA3FF"/>
    <SolidColorBrush x:Key="BtnBrush" Color="#1B2A47"/>
    <SolidColorBrush x:Key="BtnHoverBrush" Color="#27406B"/>
    <SolidColorBrush x:Key="PanelBrush" Color="#121B2E"/>
    <SolidColorBrush x:Key="LogBgBrush" Color="#070B14"/>
    <SolidColorBrush x:Key="LogFgBrush" Color="#9FE8A8"/>

    <Style TargetType="Button">
      <Setter Property="Background" Value="{DynamicResource BtnBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="13,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Opacity" Value="0.6"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource BgBrush}"/>
      <Setter Property="FontWeight" Value="Bold"/>
    </Style>
    <Style x:Key="Nav" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Padding" Value="14,12"/>
      <Setter Property="Margin" Value="0,2"/>
      <Setter Property="FontSize" Value="14"/>
    </Style>

    <Style TargetType="TextBox">
      <Setter Property="Background" Value="{DynamicResource BtnBrush}"/>
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Padding" Value="6,4"/>
    </Style>

    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Border x:Name="Box" Width="18" Height="18" CornerRadius="4" BorderThickness="1.5" VerticalAlignment="Top" Margin="0,1,0,0"
                      BorderBrush="{DynamicResource AccentBrush}" Background="Transparent">
                <TextBlock x:Name="Tick" FontFamily="Segoe MDL2 Assets" Text="&#xE73E;" FontSize="11" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"
                           Foreground="{DynamicResource BgBrush}" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Tick" Property="Visibility" Value="Visible"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource FgBrush}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Background="Transparent">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Border x:Name="Track" Width="42" Height="22" CornerRadius="11" BorderThickness="1" VerticalAlignment="Center"
                      BorderBrush="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}">
                <Ellipse x:Name="Knob" Width="14" Height="14" HorizontalAlignment="Left" Margin="3,0,0,0" Fill="{DynamicResource FgBrush}"/>
              </Border>
              <ContentPresenter Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource AccentBrush}"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
                <Setter TargetName="Knob" Property="Fill" Value="{DynamicResource BgBrush}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="9"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Track x:Name="PART_Track" IsDirectionReversed="True" Orientation="Vertical">
          <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0"/></Track.DecreaseRepeatButton>
          <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="{DynamicResource BtnHoverBrush}" CornerRadius="4" Margin="1,0"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0"/></Track.IncreaseRepeatButton>
        </Track>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Kicker" TargetType="TextBlock"><Setter Property="FontSize" Value="11"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="Opacity" Value=".68"/></Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="212"/><ColumnDefinition/></Grid.ColumnDefinitions>
    <Border Background="{DynamicResource PanelBrush}" Padding="14,22,14,16">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top">
          <StackPanel Orientation="Horizontal" Margin="10,0,0,0">
            <Path Fill="{DynamicResource AccentBrush}" Data="M0,29 L13,2 H23 L10,29 Z M15,29 L28,2 H38 L25,29 Z" VerticalAlignment="Center"/>
            <TextBlock Text="JCH" FontSize="29" FontWeight="Black" Margin="10,0"/>
          </StackPanel>
          <TextBlock Text="TUNING STUDIO" Margin="12,1,0,28" Style="{StaticResource Kicker}"/>
          <StackPanel Name="NavPanel"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom">
          <TextBlock Text="WINDOWS TOOLS" Style="{StaticResource Kicker}" Margin="12,0,0,9"/>
          <Button Name="BtnRestore" Style="{StaticResource Nav}" Content="Restore points" FontSize="13" Padding="12,7"/>
          <Button Name="BtnStartup" Style="{StaticResource Nav}" Content="Startup apps" FontSize="13" Padding="12,7"/>
          <Button Name="BtnExplorer" Style="{StaticResource Nav}" Content="Restart Explorer" FontSize="13" Padding="12,7"/>
          <Border BorderBrush="{DynamicResource BtnHoverBrush}" BorderThickness="0,1,0,0" Margin="10,12,10,0" Padding="0,14,0,0">
            <TextBlock FontSize="12"><Run Foreground="{DynamicResource AccentBrush}" Text="●  "/>Administrator</TextBlock>
          </Border>
        </StackPanel>
        <Grid/>
      </DockPanel>
    </Border>
    <Grid Grid.Column="1" Margin="24,22,24,16">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <Border Background="{DynamicResource PanelBrush}" CornerRadius="15" Margin="0,0,0,15">
        <Grid Height="122">
          <Viewbox Stretch="Fill" Margin="172,0,255,0" Opacity=".85">
            <Viewbox.OpacityMask><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#00000000" Offset="0"/><GradientStop Color="Black" Offset=".29"/><GradientStop Color="Black" Offset=".85"/><GradientStop Color="#00000000" Offset="1"/></LinearGradientBrush></Viewbox.OpacityMask>
            <Canvas Width="530" Height="122" ClipToBounds="True"><Path Stroke="{DynamicResource AccentBrush}" Opacity="0.15" StrokeThickness="1.2" Data="M0,95 C120,110 130,-45 260,65 S415,-25 530,20"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.17" StrokeThickness="1.2" Data="M0,97 C120,105 130,-38 260,67 S415,-20 530,24"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.19" StrokeThickness="1.2" Data="M0,99 C120,100 130,-31 260,69 S415,-15 530,28"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.21" StrokeThickness="1.2" Data="M0,101 C120,95 130,-24 260,71 S415,-10 530,32"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.23" StrokeThickness="1.2" Data="M0,103 C120,90 130,-17 260,73 S415,-5 530,36"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.26" StrokeThickness="1.2" Data="M0,105 C120,85 130,-10 260,75 S415,0 530,40"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.28" StrokeThickness="1.2" Data="M0,107 C120,80 130,-3 260,77 S415,5 530,44"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.30" StrokeThickness="1.2" Data="M0,109 C120,75 130,4 260,79 S415,10 530,48"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.32" StrokeThickness="1.2" Data="M0,111 C120,70 130,11 260,81 S415,15 530,52"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.34" StrokeThickness="1.2" Data="M0,113 C120,65 130,18 260,83 S415,20 530,56"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.36" StrokeThickness="1.2" Data="M0,115 C120,60 130,25 260,85 S415,25 530,60"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.38" StrokeThickness="1.2" Data="M0,117 C120,55 130,32 260,87 S415,30 530,64"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.40" StrokeThickness="1.2" Data="M0,119 C120,50 130,39 260,89 S415,35 530,68"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.42" StrokeThickness="1.2" Data="M0,121 C120,45 130,46 260,91 S415,40 530,72"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.44" StrokeThickness="1.2" Data="M0,123 C120,40 130,53 260,93 S415,45 530,76"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.46" StrokeThickness="1.2" Data="M0,125 C120,35 130,60 260,95 S415,50 530,80"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.49" StrokeThickness="1.2" Data="M0,127 C120,30 130,67 260,97 S415,55 530,84"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.51" StrokeThickness="1.2" Data="M0,129 C120,25 130,74 260,99 S415,60 530,88"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.53" StrokeThickness="1.2" Data="M0,131 C120,20 130,81 260,101 S415,65 530,92"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.55" StrokeThickness="1.2" Data="M0,133 C120,15 130,88 260,103 S415,70 530,96"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.57" StrokeThickness="1.2" Data="M0,135 C120,10 130,95 260,105 S415,75 530,100"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.59" StrokeThickness="1.2" Data="M0,137 C120,5 130,102 260,107 S415,80 530,104"/>
            <Path Stroke="{DynamicResource AccentBrush}" Opacity="0.61" StrokeThickness="1.2" Data="M0,139 C120,0 130,109 260,109 S415,85 530,108"/></Canvas></Viewbox>
          <Border HorizontalAlignment="Right" Width="248" Padding="18,0" CornerRadius="12" Margin="0,9,9,9" Background="{DynamicResource BgBrush}">
            <StackPanel VerticalAlignment="Center">
              <TextBlock Name="CpuText" Text="CPU   —" FontSize="12" FontWeight="SemiBold"/>
              <ProgressBar Name="CpuBar" Height="5" Margin="0,7,0,12" BorderThickness="0" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
              <TextBlock Name="RamText" Text="RAM   —" FontSize="12" FontWeight="SemiBold"/>
              <ProgressBar Name="RamBar" Height="5" Margin="0,7,0,0" BorderThickness="0" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
            </StackPanel>
          </Border>
          <StackPanel Margin="21,0,265,0" VerticalAlignment="Center" HorizontalAlignment="Left">
            <TextBlock Name="PageIndex" FontWeight="Bold" Foreground="{DynamicResource AccentBrush}" FontSize="11"/>
            <TextBlock Name="PageTitle" FontWeight="Bold" FontSize="32" Margin="0,2,0,7"/>
            <Border Background="{DynamicResource PanelBrush}" CornerRadius="4" Padding="0,2,5,2">
              <TextBlock Name="SysInfo" FontSize="12" Opacity=".82" TextTrimming="CharacterEllipsis"/>
            </Border>
          </StackPanel>
        </Grid>
      </Border>
      <Grid Grid.Row="1">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
        <DockPanel Name="SearchBar" Margin="0,0,0,14">
          <Button DockPanel.Dock="Right" Name="BtnNone" Content="Clear" Margin="7,0,0,0" ToolTip="Clear selections on both pages"/>
          <Button DockPanel.Dock="Right" Name="BtnGame" Content="Gaming preset" Margin="7,0,0,0"/>
          <Button DockPanel.Dock="Right" Name="BtnRec" Content="Recommended" Margin="12,0,0,0"/>
          <CheckBox DockPanel.Dock="Right" Name="Only" VerticalAlignment="Center" Margin="12,0,0,0" Content="Selected only"/>
          <Border Background="{DynamicResource BtnBrush}" CornerRadius="8" Padding="12,0">
            <DockPanel>
              <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE721;" VerticalAlignment="Center" Margin="0,0,6,0"/>
              <Grid>
                <TextBlock Name="Hint" Text="Search tweaks" VerticalAlignment="Center" Margin="6,0" Opacity=".6" IsHitTestVisible="False"/>
                <TextBox Name="Search" Background="Transparent" BorderThickness="0" VerticalContentAlignment="Center"/>
              </Grid>
            </DockPanel>
          </Border>
        </DockPanel>
        <Grid Grid.Row="1">
          <TextBlock Name="Empty" Text="No matches. Try a different search or filter." Visibility="Collapsed" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          <ScrollViewer Name="PageTweaks" VerticalScrollBarVisibility="Auto"><StackPanel Name="PanelTweaks" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PageServices" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelServices" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PagePerf" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelPerf" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PagePrefs" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelPrefs" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PageLook" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelLook" Margin="0,0,10,0"/></ScrollViewer>
        </Grid>
      </Grid>

      <ProgressBar Name="Prog" Grid.Row="2" Height="3" Margin="0,12,0,10" BorderThickness="0" Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
      <Border Grid.Row="3" Background="{DynamicResource LogBgBrush}" CornerRadius="10" Padding="12,6">
        <StackPanel>
          <DockPanel>
            <Button Name="BtnCopyLog" DockPanel.Dock="Right" Content="Copy log" Padding="10,4" FontSize="12"/>
            <Button Name="Activity" DockPanel.Dock="Left" Content="＋  Activity" Background="Transparent" FontWeight="SemiBold" Padding="0,4,12,4"/>
            <TextBlock Name="LastEvent" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Opacity=".75" FontSize="12" Margin="0,0,10,0"/>
          </DockPanel>
          <TextBox Name="LogBox" Height="88" Visibility="Collapsed" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas" Background="{DynamicResource LogBgBrush}" Foreground="{DynamicResource LogFgBrush}" BorderThickness="0"/>
        </StackPanel>
      </Border>
      <DockPanel Grid.Row="4" Margin="0,14,0,0">
        <Button DockPanel.Dock="Right" Name="BtnRun" Content="Run selected   →" Padding="21,11" Style="{StaticResource Primary}"/>
        <Button DockPanel.Dock="Right" Name="BtnUndo" Content="Undo selected" Margin="0,0,10,0" Padding="17,11"/>
        <TextBlock Name="SelCount" VerticalAlignment="Center" FontWeight="SemiBold"/>
      </DockPanel>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$UI = @{}
foreach ($n in "Only","Hint","Empty","PageTitle","PageIndex","Activity","LastEvent","NavPanel", "SysInfo", "CpuText", "CpuBar", "RamText", "RamBar", "SearchBar", "Search", "PanelTweaks", "PanelServices", "PanelPerf", "PanelPrefs", "PanelLook",
    "PageTweaks", "PageServices", "PagePerf", "PagePrefs", "PageLook", "Prog", "LogBox", "SelCount", "BtnRun", "BtnUndo", "BtnRec", "BtnGame", "BtnNone", "BtnRestore", "BtnStartup", "BtnExplorer", "BtnCopyLog") {
    $UI[$n] = $win.FindName($n)
}
$ColorBoxes = @{}
$global:Syncing = $false

# ---- UI helpers ----
function Brush($hex) { (New-Object Windows.Media.BrushConverter).ConvertFromString($hex) }
$UI.Activity.Add_Click({
    $open = $UI.LogBox.Visibility -eq "Visible"
    $UI.LogBox.Visibility = if ($open) {"Collapsed"} else {"Visible"}
    $UI.Activity.Content = if ($open) {"＋  Activity"} else {"−  Activity"}
    $UI.LogBox.ScrollToEnd()
})
function Log($m) {
    $UI.LastEvent.Text = $m
    $UI.LogBox.AppendText("$(Get-Date -Format HH:mm:ss)   $m`r`n"); $UI.LogBox.ScrollToEnd()
    $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background)
}
function Set-Progress($v) {
    $UI.Prog.Value = $v
    $win.Dispatcher.Invoke([Action] {}, [Windows.Threading.DispatcherPriority]::Background)
}
function Set-Theme($name, [switch]$quiet) {
    $t = $Themes[$name]
    if (-not $t) { return }
    foreach ($k in $ThemeKeys) { $win.Resources["${k}Brush"] = Brush $t[$k] }
    $global:Syncing = $true
    foreach ($k in $ColorBoxes.Keys) { $ColorBoxes[$k].Text = $t[$k] }
    $global:Syncing = $false
    if (-not $quiet) { Log "Theme: $name" }
}
function Confirm($text, $title) { ([Windows.MessageBox]::Show($text, $title, "YesNo", "Warning")) -eq "Yes" }
function New-Label($text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $text; $tb.TextWrapping = "Wrap"; $tb.VerticalAlignment = "Center"
    $tb
}
function New-Card {
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = New-Object Windows.CornerRadius(11)
    $b.Padding = "14,10"; $b.Margin = "0,0,0,6"
    $b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, "PanelBrush")
    $b
}
function Add-Header($panel, $text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.Text = $text.ToUpper(); $tb.FontSize = 12; $tb.FontWeight = "Bold"; $tb.Margin = "2,14,0,8"
    $tb.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty, "AccentBrush")
    $panel.Children.Add($tb) | Out-Null
    $tb
}
function Add-Note($panel, $text) {
    $tb = New-Label $text
    $tb.Opacity = 0.75; $tb.Margin = "2,0,0,8"
    $panel.Children.Add($tb) | Out-Null
}
function Add-ActionCard($panel, $title, $desc, $buttons) {
    $card = New-Card
    $sp = New-Object Windows.Controls.StackPanel
    $h = New-Label $title; $h.FontSize = 15; $h.FontWeight = "Bold"
    $d = New-Label $desc; $d.Opacity = 0.8; $d.Margin = "0,4,0,10"
    $row = New-Object Windows.Controls.WrapPanel
    foreach ($def in $buttons) {
        $b = New-Object Windows.Controls.Button
        $b.Content = $def.Text; $b.Margin = "0,0,8,4"
        if ($def.Primary) { $b.Style = $win.FindResource("Primary") }
        $b.Add_Click($def.Click)
        $row.Children.Add($b) | Out-Null
    }
    $sp.Children.Add($h) | Out-Null; $sp.Children.Add($d) | Out-Null; $sp.Children.Add($row) | Out-Null
    $card.Child = $sp
    $panel.Children.Add($card) | Out-Null
}

# ---- Actions ----
function Update-Count {
    $n = @($Tweaks | ? { $_.Box.IsChecked }).Count
    $services = @($Tweaks | Where-Object { $_.Box.IsChecked -and $_.Cat -in "S","C" }).Count
    $UI.SelCount.Text = "$n selected     /     $($n-$services) tweaks   ·   $services services"
    foreach ($button in $UI.BtnRun,$UI.BtnUndo) {
        $button.IsEnabled = $n -gt 0
        $button.Opacity = if ($n) {1} else {.55}
    }
    Apply-Filter
}
function New-Restore {
    Log "Creating restore point..."
    try { Checkpoint-Computer -Description "Debloater" -RestorePointType MODIFY_SETTINGS; Log "Restore point created." }
    catch { Log "No restore point (System Protection off, or one was made in the last 24h). Continuing." }
}
function Offer-Restart {
    if (Confirm "Restart now to finish applying changes? Save your work first." "Restart") { Restart-Computer -Force }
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
        Update-Stats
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
$global:BoostStopped = @()
function Get-BoostTargets {
    [pscustomobject]@{
        Procs = @(Get-Process -Name $BoostProcs -ErrorAction SilentlyContinue)
        Svcs  = @(Get-Service -Name $BoostSvcs -ErrorAction SilentlyContinue | ? Status -eq "Running")
    }
}
function Start-GameBoost {
    $t = Get-BoostTargets
    foreach ($p in $t.Procs) { try { Stop-Process -Id $p.Id -Force; Log "Closed app: $($p.ProcessName)" } catch { } }
    foreach ($s in $t.Svcs) { try { Stop-Service $s.Name -Force; $global:BoostStopped += $s.Name; Log "Paused service: $($s.DisplayName)" } catch { } }
    Log "Game Boost: closed $($t.Procs.Count) app process(es), paused $($t.Svcs.Count) service(s). Nothing was changed permanently."
}
function Stop-GameBoost {
    foreach ($n in $global:BoostStopped) { try { Start-Service $n; Log "Resumed service: $n" } catch { } }
    $global:BoostStopped = @()
    Log "Game Boost ended. Closed apps (OneDrive etc.) come back when you sign out or restart."
}
function Update-Stats {
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $total = $os.TotalVisibleMemorySize; $used = $total - $os.FreePhysicalMemory
        $pct = [math]::Round($used * 100 / $total)
        $UI.RamBar.Value = $pct
        $UI.RamText.Text = ("RAM   {0:N1} / {1:N1} GB   ({2}%)" -f ($used / 1MB), ($total / 1MB), $pct)
        $cpu = (Get-CimInstance Win32_Processor | Measure-Object -Property LoadPercentage -Average).Average
        $UI.CpuBar.Value = [double]$cpu
        $UI.CpuText.Text = ("CPU   {0}%" -f [math]::Round($cpu))
    } catch { }
}

# ---- Navigation ----
$PageDefs = [ordered]@{ "Tweaks" = "PageTweaks"; "Services" = "PageServices"; "Performance" = "PagePerf"; "Preferences" = "PagePrefs"; "Appearance" = "PageLook" }
$NavButtons = @{}
$icons = @(0xE713,0xE912,0xE945,0xE9E9,0xE790)
function Show-Page($title) {
    $UI.PageTitle.Text = $title
    $UI.PageIndex.Text = "WORKSPACE    /    0$([array]::IndexOf(@($PageDefs.Keys),$title)+1)"
    $UI.Hint.Text = "Search " + $title.ToLower()
    $UI.Search.Clear()
    foreach ($k in $PageDefs.Keys) {
        $on = ($k -eq $title)
        $UI[$PageDefs[$k]].Visibility = if ($on) { "Visible" } else { "Collapsed" }
        if ($on) { $NavButtons[$k].SetResourceReference([Windows.Controls.Control]::BackgroundProperty, "BtnHoverBrush") }
        else { $NavButtons[$k].Background = [Windows.Media.Brushes]::Transparent }
    }
    $UI[$PageDefs[$title]].ScrollToTop()
    $UI.Empty.Visibility = "Collapsed"
    if ($title -in "Tweaks","Services") { Apply-Filter }
    $UI.SearchBar.Visibility = if (@("Tweaks", "Services") -contains $title) { "Visible" } else { "Collapsed" }
}
foreach ($k in $PageDefs.Keys) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $win.FindResource("Nav"); $b.Tag = $k
    $line = New-Object Windows.Controls.StackPanel
    $line.Orientation = "Horizontal"
    $glyph = New-Label ([string][char]$icons[$NavButtons.Count])
    $glyph.FontFamily = "Segoe MDL2 Assets"; $glyph.FontSize = 16; $glyph.Width = 32
    $glyph.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty,"AccentBrush")
    [void]$line.Children.Add($glyph)
    [void]$line.Children.Add((New-Label $k))
    $b.Content = $line
    $b.Add_Click({ param($s, $e) Show-Page $s.Tag })
    $NavButtons[$k] = $b
    $UI.NavPanel.Children.Add($b) | Out-Null
}

# ---- Tweaks + Services pages ----
$Headers = @{}
$Sections = @(
    @{ Cat = "E"; Panel = "PanelTweaks"; Title = "Essential tweaks" },
    @{ Cat = "B"; Panel = "PanelTweaks"; Title = "Bloatware removal" },
    @{ Cat = "A"; Panel = "PanelTweaks"; Title = "Advanced tweaks - read each label" },
    @{ Cat = "S"; Panel = "PanelServices"; Title = "Optional services" },
    @{ Cat = "C"; Panel = "PanelServices"; Title = "Only if you don't use them" }
)
Add-Note $UI.PanelTweaks "Presets replace selections on both pages. Review before running. Some changes cannot be undone."
Add-Note $UI.PanelServices "Select only services you do not use. Run selected also includes checked items on the Tweaks page."
foreach ($sec in $Sections) {
    $panel = $UI[$sec.Panel]
    $Headers[$sec.Cat] = Add-Header $panel $sec.Title
    foreach ($t in ($Tweaks | ? Cat -eq $sec.Cat)) {
        $risk = $RiskOf[$t.Cat]
        $card = New-Card
        $card.Padding = "15,12"; $card.Margin = "0,0,0,6"
        $dp = New-Object Windows.Controls.DockPanel
        $badge = New-Object Windows.Controls.TextBlock
        $badge.Text = $risk.ToUpper(); $badge.FontSize = 10; $badge.FontWeight = "Bold"
        $badge.VerticalAlignment = "Center"; $badge.Margin = "12,0,0,0"; $badge.Foreground = Brush $RiskColor[$risk]
        [Windows.Controls.DockPanel]::SetDock($badge, "Right")
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = New-Label $t.Name
        $cb.Add_Click({ Update-Count })
        $card.BorderThickness = "1"
        $dp.Children.Add($badge) | Out-Null; $dp.Children.Add($cb) | Out-Null
        $card.Child = $dp
        $panel.Children.Add($card) | Out-Null
        $t.Box = $cb
        $t | Add-Member -NotePropertyName Row -NotePropertyValue $card -Force
    }
}
function Apply-Filter {
    $q = $UI.Search.Text.Trim().ToLower()
    $UI.Hint.Visibility = if ($UI.Search.Text.Length) {"Collapsed"} else {"Visible"}
    $shown = 0
    foreach ($t in $Tweaks) {
        if ($t.Box.IsChecked) { $t.Row.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,"AccentBrush") }
        else { $t.Row.BorderBrush = [Windows.Media.Brushes]::Transparent }
        $t.Row.Visibility = if ((-not $UI.Only.IsChecked -or $t.Box.IsChecked) -and (-not $q -or $t.Name.ToLower().Contains($q))) { "Visible" } else { "Collapsed" }
    }
    foreach ($c in $Headers.Keys) {
        $any = @($Tweaks | ? { $_.Cat -eq $c -and $_.Row.Visibility -eq "Visible" }).Count
        if (($UI.PageTitle.Text -eq "Services") -eq ($c -in "S","C")) { $shown += $any }
        $Headers[$c].Visibility = if ($any -gt 0) { "Visible" } else { "Collapsed" }
    }
    $UI.Empty.Visibility = if ($shown -or $UI.PageTitle.Text -notin "Tweaks","Services") {"Collapsed"} else {"Visible"}
}
$UI.Only.Add_Click({ Apply-Filter })
$UI.Search.Add_TextChanged({ Apply-Filter })

# ---- Performance page ----
# Session-only app review. Never stop services, game clients or security tools here.
$sessionApps = @{
    chrome="Google Chrome"; msedge="Microsoft Edge"; brave="Brave"; firefox="Firefox"
    opera="Opera"; vivaldi="Vivaldi"; Spotify="Spotify"; Discord="Discord"; DiscordPTB="Discord PTB"
    Slack="Slack"; Teams="Teams"; "ms-teams"="Microsoft Teams"; Zoom="Zoom"; Telegram="Telegram"
    WhatsApp="WhatsApp"; Skype="Skype"; PhoneExperienceHost="Phone Link"
    Clipchamp="Clipchamp"; Canva="Canva"; Figma="Figma"; Notion="Notion"
    "Adobe Premiere Pro"="Premiere Pro"; Photoshop="Photoshop"; vlc="VLC"
    "wallpaper32"="Wallpaper Engine"; "wallpaper64"="Wallpaper Engine"; Lively="Lively Wallpaper"
}
$sessionIdLocal = [Diagnostics.Process]::GetCurrentProcess().SessionId
$review = @{ Rows=@(); Busy=$false; Baseline=$null; Sample=$null; Delay=0 }
function Get-SessionSnapshot {
    $all = @(Get-Process -ErrorAction Stop)
    $rows = foreach ($proc in $all) {
        try {
            if (!$sessionApps.ContainsKey($proc.ProcessName) -or $proc.SessionId -ne $sessionIdLocal) {continue}
            $started = $proc.StartTime.Ticks
            [pscustomobject]@{
                Id=$proc.Id; Key="$($proc.Id)/$started"; Name=$proc.ProcessName
                Cpu=$proc.TotalProcessorTime.TotalSeconds; Bytes=$proc.WorkingSet64
                Window=($proc.MainWindowHandle -ne [IntPtr]::Zero)
            }
        } catch { continue }
    }
    [pscustomobject]@{ Total=$all.Count; Rows=@($rows); Stamp=[Diagnostics.Stopwatch]::GetTimestamp() }
}
function Get-SessionGroups($first,$last) {
    $seconds = [Math]::Max(0.001, ($last.Stamp-$first.Stamp)/[double][Diagnostics.Stopwatch]::Frequency)
    $old = @{}
    foreach ($item in $first.Rows) { $old[$item.Key] = $item.Cpu }
    foreach ($group in ($last.Rows | Group-Object Name)) {
        $delta=0.0; $bytes=0L
        foreach ($item in $group.Group) {
            if ($old.ContainsKey($item.Key)) { $delta += [Math]::Max(0.0, [double]($item.Cpu - $old[$item.Key])) }
            $bytes += $item.Bytes
        }
        [pscustomobject]@{
            Label=$sessionApps[$group.Name]; Count=$group.Count
            Cpu=[Math]::Round(100*$delta/$seconds/[Environment]::ProcessorCount,1)
            MB=[Math]::Round($bytes/1MB)
            Members=@($group.Group); Windows=@($group.Group | Where-Object Window)
        }
    }
}
function Show-SessionResult($first,$last) {
    $sessionList.Children.Clear()
    $review.Rows=@(Get-SessionGroups $first $last | Sort-Object Cpu,MB -Descending)
    $summary="$($last.Total) total processes   /   $($review.Rows.Count) supported apps"
    if ($null -ne $review.Baseline) {
        $summary+="   /   $($review.Baseline) before → $($last.Total) now"
        $review.Baseline=$null
    }
    $sessionStatus.Text=$summary
    foreach ($entry in $review.Rows) {
        $box=New-Object Windows.Controls.CheckBox
        $box.Margin="0,6,0,6"
        $box.IsEnabled=$true
        $label=("{0}    ·    {1:N1}% CPU    ·    {2:N0} MB    ·    {3} processes" -f $entry.Label,$entry.Cpu,$entry.MB,$entry.Count)
        if ($entry.Count -eq 1) { $label=$label.Replace("1 processes","1 process") }; if (!$entry.Windows.Count) { $label+="    ·    Priority only" }
        $box.Content=New-Label $label
        $box.Add_Click({ Update-SessionButtons })
        $entry | Add-Member -NotePropertyName Box -NotePropertyValue $box
        [void]$sessionList.Children.Add($box)
    }
    if (!$review.Rows.Count) { Add-Note $sessionList "No supported apps found. Games, launchers and system processes are excluded." }
    Log $summary
}
function Update-SessionButtons {
    $scanBtn.IsEnabled=!$review.Busy
    $picked=@($review.Rows | Where-Object { $_.Box.IsChecked -and $_.Windows.Count -gt 0 })
    $closeBtn.IsEnabled=(!$review.Busy -and $picked.Count -gt 0)
    $closeBtn.Content="Close selected apps ($($picked.Count))"
    $closeBtn.Opacity=if ($closeBtn.IsEnabled) {1} else {.5}
    $lowerBtn.IsEnabled=(!$review.Busy -and @($review.Rows | Where-Object { $_.Box.IsChecked }).Count -gt 0)
    $restoreBtn.Content="Restore priority ($($priorityChanges.Count))"
    $restoreBtn.IsEnabled=($priorityChanges.Count -gt 0)
    foreach ($button in $lowerBtn,$restoreBtn) { $button.Opacity=if ($button.IsEnabled) {1} else {.5} }
    $sessionList.IsEnabled=!$review.Busy
}
function Start-SessionScan([int]$waitSeconds=0) {
    $review.Busy=$true
    Update-SessionButtons
    $review.Sample=$null
    try {
        if ($waitSeconds -gt 0) {
            $sessionStatus.Text="Waiting for apps to exit…"
            $sampleTimer.Interval=[TimeSpan]::FromSeconds($waitSeconds)
        } else {
            $sessionStatus.Text="Sampling CPU use for two seconds…"
            $review.Sample=Get-SessionSnapshot
            $sampleTimer.Interval=[TimeSpan]::FromSeconds(2)
        }
        $sampleTimer.Start()
    } catch { $review.Busy=$false; $sessionStatus.Text="Scan failed. Try again."; Update-SessionButtons }
}
$sampleTimer=New-Object Windows.Threading.DispatcherTimer
$sampleTimer.Add_Tick({
    $sampleTimer.Stop()
    if ($null -eq $review.Sample) { Start-SessionScan; return }
    try { Show-SessionResult $review.Sample (Get-SessionSnapshot) }
    catch { $sessionStatus.Text="Scan failed. Try again."; Log $_.Exception.Message }
    finally { $review.Busy=$false; Update-SessionButtons }
})
function Request-SessionClose {
    if ($review.Busy) {return}
    $chosen=@($review.Rows | Where-Object { $_.Box.IsChecked -and $_.Windows.Count -gt 0 })
    if (!$chosen.Count) {return}
    $names=($chosen.Label -join ", ")
    if (!(Confirm "Request a normal close for $names? Save work first. Calls, playback, downloads and browser tabs may be interrupted. Apps may stay in the tray. No forced exits." "Close selected apps")) {return}
    $review.Baseline=@(Get-Process).Count
    foreach ($app in $chosen) {
        foreach ($item in $app.Windows) {
            try {
                $target=Get-Process -Id $item.Id -ErrorAction Stop
                if ($target.SessionId -ne $sessionIdLocal -or $target.ProcessName -ne $item.Name -or "$($target.Id)/$($target.StartTime.Ticks)" -ne $item.Key) {continue}
                if ($target.CloseMainWindow()) {Log "Close requested for $($app.Label)."} else { Log "$($app.Label) stayed open." }
            } catch { Log "Could not reach $($app.Label). It may have already exited." }
        }
    }
    Start-SessionScan 4
}
$sessionCard=New-Card
$sessionStack=New-Object Windows.Controls.StackPanel
$sessionCard.Child=$sessionStack
[void]$UI.PanelPerf.Children.Add($sessionCard)
$sessionHeading=New-Label "Gaming session"
$sessionHeading.FontSize=19; $sessionHeading.FontWeight="Bold"; $sessionHeading.Margin="0,0,0,4"
[void]$sessionStack.Children.Add($sessionHeading)
Add-Note $sessionStack "Scan browsers, chat, media and creative apps. Start with high CPU use. Leave voice chat unchecked if you need it. No services are changed. Minimize JCH to pause its hardware polling."
$sessionStatus=New-Label "Ready to scan   /   No apps selected"
$sessionStatus.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty,"AccentBrush")
$sessionStatus.FontWeight="SemiBold"; $sessionStatus.Margin="0,4,0,8"
[void]$sessionStack.Children.Add($sessionStatus)
$sessionList=New-Object Windows.Controls.StackPanel
[void]$sessionStack.Children.Add($sessionList)
$sessionButtons=New-Object Windows.Controls.WrapPanel
$sessionButtons.Margin="0,8,0,4"
[void]$sessionStack.Children.Add($sessionButtons)
$scanBtn=New-Object Windows.Controls.Button
$scanBtn.Content="Scan apps"; $scanBtn.Style=$win.FindResource("Primary")
$scanBtn.Add_Click({ Start-SessionScan })
$closeBtn=New-Object Windows.Controls.Button
$closeBtn.Margin="8,0,0,0"; $closeBtn.Add_Click({ Request-SessionClose })
[void]$sessionButtons.Children.Add($scanBtn); [void]$sessionButtons.Children.Add($closeBtn)
$priorityChanges=@{}
function Find-SessionProcess($item) {
    $target=Get-Process -Id $item.Id -ErrorAction Stop
    if ($target.SessionId -eq $sessionIdLocal -and $target.ProcessName -eq $item.Name -and $sessionApps.ContainsKey($item.Name) -and "$($target.Id)/$($target.StartTime.Ticks)" -eq $item.Key) {return $target}
}
function Set-SessionPriority {
    $chosen=@($review.Rows | Where-Object { $_.Box.IsChecked })
    if (!$chosen.Count -or $review.Busy) {return}
    if (!(Confirm "Lower normal CPU priority for $($chosen.Label -join ', ')? These apps may respond more slowly or drop audio. Use Restore priority or exit JCH normally to restore it." "Gaming session")) {return}
    $changed=0
    foreach ($app in $chosen) {
        foreach ($item in $app.Members) {
            try {
                $target=Find-SessionProcess $item
                if ($null -eq $target -or $target.PriorityClass -ne "Normal") {continue}
                $target.PriorityClass="BelowNormal"
                $priorityChanges[$item.Key]=$item
                $changed++
            } catch {continue}
        }
    }
    Update-SessionButtons
    Log "Lowered CPU priority for $changed processes. Existing non-normal priorities were left alone."
}
function Restore-SessionPriority {
    foreach ($key in @($priorityChanges.Keys)) {
        try {
            $item=$priorityChanges[$key]
            if (Get-Process -Id $item.Id -ErrorAction SilentlyContinue) {
                $target=Find-SessionProcess $item
                if ($null -ne $target -and $target.PriorityClass -eq "BelowNormal") { $target.PriorityClass="Normal" }
            }
            $priorityChanges.Remove($key)
        } catch {continue}
    }
    Update-SessionButtons
}
$lowerBtn=New-Object Windows.Controls.Button
$lowerBtn.Margin="8,0,0,0"; $lowerBtn.Content="Lower CPU priority"
$lowerBtn.Add_Click({ Set-SessionPriority })
$restoreBtn=New-Object Windows.Controls.Button
$restoreBtn.Margin="8,0,0,0"
$restoreBtn.Add_Click({ Restore-SessionPriority; Log "Priority restore finished. $($priorityChanges.Count) still pending." })
[void]$sessionButtons.Children.Add($lowerBtn); [void]$sessionButtons.Children.Add($restoreBtn)
$win.Add_Closing({ $sampleTimer.Stop(); Restore-SessionPriority })


Update-SessionButtons
Add-ActionCard $UI.PanelPerf "Windows gaming settings" "Check Game Mode, disable background recording if you never use clips, and review startup apps. On dual-GPU PCs, choose the high-performance GPU for your game. These shortcuts open Windows Settings." @(
    @{Text="Game Mode"; Click={Start-Process 'ms-settings:gaming-gamemode'}},
    @{Text="Captures"; Click={Start-Process 'ms-settings:gaming-gamedvr'}},
    @{Text="Graphics"; Click={Start-Process 'ms-settings:display-advancedgraphics'}},
    @{Text="Startup apps"; Click={Start-Process 'ms-settings:startupapps'}}
)


Add-Note $UI.PanelPerf "Advanced tools below can close apps forcibly and change system settings. Save your work first. Skip CPU tuning on laptops."
Add-ActionCard $UI.PanelPerf "Max Performance Mode" "Ultimate Performance plan with the CPU kept at full speed and no core parking, gaming priority tweaks, GPU scheduling, Game Bar recording off, lower network delay, background apps closed and RAM cleaned. Windows will attempt to create a restore point." @(
    @{ Text = "Enable Max Performance"; Primary = $true; Click = {
        $msg = "Max Performance Mode will:`n`n- Switch to the Ultimate Performance power plan (skipped on laptops)`n- Turn on Game Mode`n- Set Windows visual effects to best performance`n- Turn off background apps and power throttling`n- Apply gaming CPU/GPU/network priority tweaks and GPU scheduling`n- Turn off Game Bar background recording and network delay (Nagle)`n- Keep the CPU at full speed with no core parking (desktops only; runs hotter)`n- Close known background apps (OneDrive, Teams, Widgets, etc.) and pause search indexing, Superfetch and telemetry until you restart`n- Clean RAM`n`nSave your work first. Windows will attempt to create a restore point. Continue?"
        if (-not (Confirm $msg "Max Performance Mode")) { return }
        New-Restore
        $set = @($Tweaks | ? { $_.Name -in $MaxSet }); $i = 0
        foreach ($t in $set) {
            Set-Progress ($i * 80 / $set.Count); $i++
            Log "Applying: $($t.Name)"
            try { & $t.Apply } catch { Log "  Failed: $($_.Exception.Message)" }
        }
        try { Set-Pref ($Prefs | ? { $_.N -eq "Game Mode" }) $true; Log "Game Mode on." } catch { Log "Game Mode failed: $($_.Exception.Message)" }
        if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) { Log "Laptop detected: skipping the Ultimate Performance plan and CPU tuning." } else { Enable-Ultimate; Tune-Cpu }
        Set-Progress 90
        Start-GameBoost
        Clean-Ram
        Set-Progress 100
        Log "Max Performance Mode done. Restart your PC for the permanent tweaks to take effect. Press End Game Boost to resume paused services."
        Offer-Restart
    } }
)
Add-ActionCard $UI.PanelPerf "Game Boost" "Closes known background apps (OneDrive, Teams, Widgets, Phone Link, Skype, Adobe helpers) and pauses search indexing, Superfetch, telemetry and error reporting. Shows exactly what it will close first. Nothing is permanent: it all comes back after a restart." @(
    @{ Text = "Start Game Boost"; Primary = $true; Click = {
        $t = Get-BoostTargets
        if (-not $t.Procs -and -not $t.Svcs) { Log "Game Boost: nothing to close right now."; return }
        $list = (@($t.Procs | % { "App: $($_.ProcessName)" } | Select-Object -Unique) + @($t.Svcs | % { "Service: $($_.DisplayName)" })) -join "`n"
        if (-not (Confirm "Game Boost will close these and pause the services until you restart or press End Game Boost. Save your work first.`n`n$list`n`nContinue?" "Game Boost")) { return }
        Start-GameBoost
    } },
    @{ Text = "End Game Boost"; Click = { Stop-GameBoost } }
)
Add-ActionCard $UI.PanelPerf "Memory" "Empties app working sets, flushes modified pages and purges the standby list, then shows how much memory was freed. Clearing cached data can cause stutters. Leave it alone during normal gameplay." @(
    @{ Text = "Clean RAM Now"; Primary = $true; Click = { Clean-Ram } }
)
Add-ActionCard $UI.PanelPerf "Power plans - not for laptops" "Ultimate Performance keeps the CPU responsive at all times. Balanced is the normal Windows default." @(
    @{ Text = "Ultimate Performance"; Click = { Enable-Ultimate } },
    @{ Text = "Balanced (default)"; Click = { powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; Log "Balanced plan active." } }
)

# ---- Preferences page (instant switches) ----
Add-ActionCard $UI.PanelPrefs "O&O ShutUp10++" "Review Windows privacy settings in O&O. The first launch downloads the portable tool from O&O Software. No settings are applied automatically." @(
    @{ Text = "Open O&O ShutUp10++"; Primary = $true; Click = {
    try {
        $folder = Join-Path $env:LOCALAPPDATA "GamingPCDebloater\Tools"
        $exe = Join-Path $folder "OOSU10.exe"

        if (-not (Test-Path $exe)) {
            Log "Downloading O&O ShutUp10++..."
            New-Item -ItemType Directory -Path $folder -Force | Out-Null

            Invoke-WebRequest `
                -Uri "https://dl5.oo-software.com/files/ooshutup10/OOSU10.exe" `
                -OutFile $exe -UseBasicParsing
        }

        $sig = Get-AuthenticodeSignature -FilePath $exe
        if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.GetNameInfo("SimpleName", $false) -ne "O&O Software GmbH") {
            Remove-Item $exe -Force
            throw "Executable signature validation failed."
        }

        Start-Process -FilePath $exe -ErrorAction Stop
        Log "O&O ShutUp10++ launched successfully."
    }
    catch {
        Log "O&O ShutUp10++ failed: $($_.Exception.Message)"
    }
} }
)
Add-Note $UI.PanelPrefs "Switches apply the moment you flip them. Some (file extensions, hidden files, taskbar) need Restart Explorer to show."
foreach ($p in $Prefs) {
    $card = New-Card
    $card.Padding = "15,12"; $card.Margin = "0,0,0,6"
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $win.FindResource("Switch")
    $cb.Content = New-Label $p.N
    $cb.Tag = $p
    $cb.IsChecked = Get-State $p
    $cb.Add_Click({
        param($s, $e)
        try { Set-Pref $s.Tag ([bool]$s.IsChecked); Log "$($s.Tag.N): $(if ($s.IsChecked) { 'on' } else { 'off' })" }
        catch { Log "Failed: $($_.Exception.Message)" }
    })
    $card.Child = $cb
    $UI.PanelPrefs.Children.Add($card) | Out-Null
}

# ---- Appearance page ----
Add-Header $UI.PanelLook "Themes" | Out-Null
Add-Note $UI.PanelLook "Changes how this tool looks (not Windows itself). Your choice resets each launch, so nothing is saved on your PC."
$themeCard = New-Card
$themeRow = New-Object Windows.Controls.WrapPanel
foreach ($n in $Themes.Keys) {
    $b = New-Object Windows.Controls.Button
    $b.BorderBrush = Brush $Themes[$n].Accent; $b.BorderThickness = "1,1,1,3"
    $b.Content = $n; $b.Tag = $n; $b.Margin = "0,0,8,6"
    $b.Add_Click({ param($s, $e) Set-Theme $s.Tag })
    $themeRow.Children.Add($b) | Out-Null
}
$themeCard.Child = $themeRow
$UI.PanelLook.Children.Add($themeCard) | Out-Null

Add-Header $UI.PanelLook "Custom colors" | Out-Null
Add-Note $UI.PanelLook "Type a hex code like #FF8800 or a colour name like Orange. It applies as you type. Pick a theme button to reset."
$colorCard = New-Card
$colorStack = New-Object Windows.Controls.StackPanel
foreach ($k in $ColorLabels.Keys) {
    $row = New-Object Windows.Controls.StackPanel
    $row.Orientation = "Horizontal"; $row.Margin = "0,3,0,3"
    $lbl = New-Object Windows.Controls.TextBlock
    $lbl.Text = $ColorLabels[$k]; $lbl.Width = 150; $lbl.VerticalAlignment = "Center"
    $sw = New-Object Windows.Controls.Border
    $sw.Width = 22; $sw.Height = 22; $sw.Margin = "0,0,10,0"; $sw.BorderThickness = "1"; $sw.BorderBrush = Brush "#888888"
    $sw.CornerRadius = New-Object Windows.CornerRadius(4)
    $sw.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, "${k}Brush")
    $tb = New-Object Windows.Controls.TextBox
    $tb.Width = 110; $tb.Tag = $k
    $tb.Add_TextChanged({
        param($s, $e)
        if ($global:Syncing) { return }
        try {
            $b = (New-Object Windows.Media.BrushConverter).ConvertFromString($s.Text.Trim())
            if ($b) { $win.Resources["$($s.Tag)Brush"] = $b }
        } catch { }   # ignore half-typed codes
    })
    $ColorBoxes[$k] = $tb
    $row.Children.Add($lbl) | Out-Null; $row.Children.Add($sw) | Out-Null; $row.Children.Add($tb) | Out-Null
    $colorStack.Children.Add($row) | Out-Null
}
$colorCard.Child = $colorStack
$UI.PanelLook.Children.Add($colorCard) | Out-Null
Add-ActionCard $UI.PanelLook "Keep my colors" "Copies your colors as one line. Paste it into the `$Themes list in debloat.ps1 on GitHub and it becomes a permanent theme button." @(
    @{ Text = "Copy My Colors"; Click = {
        $parts = foreach ($k in $ThemeKeys) { "$k = `"$($ColorBoxes[$k].Text.Trim())`"" }
        [Windows.Clipboard]::SetText("    `"My Theme`" = @{ " + ($parts -join "; ") + " }")
        Log "Copied. Paste that line into the `$Themes list in debloat.ps1 on GitHub to keep your colors."
    } }
)

# ---- Footer buttons ----
$UI.BtnRun.Add_Click({
    $sel = @($Tweaks | ? { $_.Box.IsChecked })
    if (-not $sel) { Log "Nothing selected."; return }
    $risky = @($sel | ? { @("C", "A") -contains $_.Cat }).Count
    $msg = "Apply $($sel.Count) selected tweak(s)?"
    if ($risky) { $msg += "`n`n$risky of them are marked CAUTION or ADVANCED, so read their labels first." }
    $msg += "`n`nWindows will attempt to create a restore point."
    if (-not (Confirm $msg "Run Selected")) { return }
    New-Restore
    $i = 0; $failed = 0
    foreach ($t in $sel) {
        Set-Progress ($i * 100 / $sel.Count)
        Log "[$($i + 1)/$($sel.Count)] $($t.Name)"
        try { & $t.Apply } catch { $failed++; Log "    Failed: $($_.Exception.Message)" }
        $i++
    }
    Set-Progress 100
    Log "Finished: $($sel.Count - $failed) applied, $failed failed. Restart your PC for everything to take effect."
    Offer-Restart
})
$UI.BtnUndo.Add_Click({
    $sel = @($Tweaks | ? { $_.Box.IsChecked })
    if (-not $sel) { Log "Nothing selected."; return }
    $i = 0
    foreach ($t in $sel) {
        Set-Progress ($i * 100 / $sel.Count); $i++
        if (-not $t.Undo) { Log "No undo for: $($t.Name)"; continue }
        Log "Undoing: $($t.Name)"
        try { & $t.Undo } catch { Log "  Failed: $($_.Exception.Message)" }
    }
    Set-Progress 100
    Log "Finished. Restart your PC for everything to take effect."
})
$UI.BtnRec.Add_Click({
    $Tweaks | % { $_.Box.IsChecked = ((@("E", "S") -contains $_.Cat) -and ($_.Name -notmatch "Disk Cleanup")) }
    Update-Count; Log "Recommended preset selected. Review both pages before running."
})
$UI.BtnGame.Add_Click({
    $Tweaks | % { $_.Box.IsChecked = (((@("E", "S") -contains $_.Cat) -and ($_.Name -notmatch "Disk Cleanup")) -or ($MaxSet -contains $_.Name)) }
    Update-Count; Log "Gaming preset selected. Review advanced items before running."
})
$UI.BtnNone.Add_Click({ $Tweaks | % { $_.Box.IsChecked = $false }; Update-Count })
$UI.BtnRestore.Add_Click({ Start-Process rstrui.exe })
$UI.BtnStartup.Add_Click({ Start-Process "ms-settings:startupapps" })
$UI.BtnExplorer.Add_Click({ if (-not (Confirm "Restart Windows Explorer? Open folder windows may close." "Restart Explorer")) { return }; Stop-Process -Name explorer -Force; Log "Explorer restarted." })
$UI.BtnCopyLog.Add_Click({ [Windows.Clipboard]::SetText($UI.LogBox.Text); Log "Log copied to clipboard." })

# ---- Start up ----
try {
    $cpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpuName = (Get-CimInstance Win32_VideoController | ? { $_.Name -notmatch "Basic|Remote|Virtual" } | Select-Object -First 1).Name
    if (-not $gpuName) { $gpuName = "Unknown GPU" }
    $osName = (Get-CimInstance Win32_OperatingSystem).Caption
    $kind = if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) { "Laptop" } else { "Desktop" }
    $UI.SysInfo.Text = "$($osName -replace '^Microsoft ','')   ·   $kind"
    $UI.SysInfo.ToolTip = "$($cpuInfo.Name.Trim())`n$gpuName`n$osName"
} catch { $UI.SysInfo.Text = "System information unavailable" }

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({ if ($win.WindowState -ne "Minimized") { Update-Stats } })

Show-Page "Tweaks"
Update-Count
Set-Theme $DefaultTheme -quiet
Update-Stats
$timer.Start()
Log "Ready. Select items individually or start with a preset."
$win.MaxHeight = [Windows.SystemParameters]::WorkArea.Height
$win.MaxWidth = [Windows.SystemParameters]::WorkArea.Width
$win.ShowDialog() | Out-Null
