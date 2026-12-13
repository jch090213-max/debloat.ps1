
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

Start-Sleep -Seconds 2

$DefaultTheme = "Midnight Blue"   # Midnight Blue, Pure Black, Light, Hacker Green, Purple Haze, Crimson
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
$RiskOf = @{ E = "Safe"; S = "Safe"; B = "Safe"; C = "Caution"; A = "Advanced" }
$RiskColor = @{ Safe = "#3DDC84"; Caution = "#FFB020"; Advanced = "#FF5C5C" }

# ---- GUI (all colours come from the brushes in Window.Resources, so themes switch live) ----
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Gaming PC Debloater" Width="1200" Height="820" MinWidth="1000" MinHeight="640"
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
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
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
      <Setter Property="Padding" Value="16,11"/>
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
                <TextBlock x:Name="Tick" Text="&#x2713;" FontSize="13" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"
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
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="220"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

    <Border Grid.Column="0" Background="{DynamicResource PanelBrush}">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Margin="22,26,22,18">
          <TextBlock Text="GAMING PC" FontSize="11" FontWeight="Bold" Foreground="{DynamicResource AccentBrush}"/>
          <TextBlock Text="Debloater" FontSize="28" FontWeight="Bold"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="22,10,22,20">
          <TextBlock Text="Running as Administrator" FontSize="11" Foreground="#3DDC84"/>
          <TextBlock Text="v2.0" FontSize="11" Opacity="0.6"/>
        </StackPanel>
        <StackPanel Name="NavPanel" Margin="10,4"/>
      </DockPanel>
    </Border>

    <Grid Grid.Column="1" Margin="22,18,22,14">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="120"/><RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <Border Grid.Row="0" CornerRadius="8" Padding="16,12" Margin="0,0,0,12" Background="{DynamicResource PanelBrush}">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBlock Name="SysInfo" VerticalAlignment="Center" TextWrapping="Wrap" LineHeight="20"/>
          <StackPanel Grid.Column="1" Margin="20,0,0,0" Width="170">
            <TextBlock Name="CpuText" Text="CPU" FontSize="12"/>
            <ProgressBar Name="CpuBar" Height="8" Margin="0,5,0,0" Minimum="0" Maximum="100" BorderThickness="0"
                         Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
          </StackPanel>
          <StackPanel Grid.Column="2" Margin="20,0,0,0" Width="200">
            <TextBlock Name="RamText" Text="RAM" FontSize="12"/>
            <ProgressBar Name="RamBar" Height="8" Margin="0,5,0,0" Minimum="0" Maximum="100" BorderThickness="0"
                         Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
          </StackPanel>
        </Grid>
      </Border>

      <Grid Grid.Row="1">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <DockPanel Name="SearchBar" Grid.Row="0" Margin="0,0,0,10">
          <TextBlock Text="Search" VerticalAlignment="Center" Margin="0,0,10,0" Opacity="0.7"/>
          <TextBox Name="Search"/>
        </DockPanel>
        <Grid Grid.Row="1">
          <ScrollViewer Name="PageTweaks" VerticalScrollBarVisibility="Auto"><StackPanel Name="PanelTweaks" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PageServices" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelServices" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PagePerf" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelPerf" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PagePrefs" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelPrefs" Margin="0,0,10,0"/></ScrollViewer>
          <ScrollViewer Name="PageLook" VerticalScrollBarVisibility="Auto" Visibility="Collapsed"><StackPanel Name="PanelLook" Margin="0,0,10,0"/></ScrollViewer>
        </Grid>
      </Grid>

      <ProgressBar Name="Prog" Grid.Row="2" Height="4" Margin="0,10,0,8" Minimum="0" Maximum="100" BorderThickness="0"
                   Foreground="{DynamicResource AccentBrush}" Background="{DynamicResource BtnBrush}"/>
      <TextBox Name="LogBox" Grid.Row="3" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" FontFamily="Consolas"
               Background="{DynamicResource LogBgBrush}" Foreground="{DynamicResource LogFgBrush}" BorderBrush="{DynamicResource BtnBrush}"/>
      <DockPanel Grid.Row="4" Margin="0,10,0,0">
        <TextBlock Name="SelCount" DockPanel.Dock="Right" VerticalAlignment="Center" Opacity="0.8" Text="0 selected"/>
        <WrapPanel>
          <Button Name="BtnRun" Style="{StaticResource Primary}" Content="Run Selected" Margin="0,0,8,6"/>
          <Button Name="BtnUndo" Content="Undo Selected" Margin="0,0,8,6"/>
          <Button Name="BtnRec" Content="Recommended" Margin="0,0,8,6"/>
          <Button Name="BtnGame" Content="Gaming Preset" Margin="0,0,8,6"/>
          <Button Name="BtnNone" Content="Select None" Margin="0,0,8,6"/>
          <Button Name="BtnRestore" Content="Restore Points" Margin="0,0,8,6"/>
          <Button Name="BtnStartup" Content="Startup Apps" Margin="0,0,8,6"/>
          <Button Name="BtnExplorer" Content="Restart Explorer" Margin="0,0,8,6"/>
          <Button Name="BtnCopyLog" Content="Copy Log" Margin="0,0,8,6"/>
        </WrapPanel>
      </DockPanel>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Parse($xaml)
$UI = @{}
foreach ($n in "NavPanel", "SysInfo", "CpuText", "CpuBar", "RamText", "RamBar", "SearchBar", "Search", "PanelTweaks", "PanelServices", "PanelPerf", "PanelPrefs", "PanelLook",
    "PageTweaks", "PageServices", "PagePerf", "PagePrefs", "PageLook", "Prog", "LogBox", "SelCount", "BtnRun", "BtnUndo", "BtnRec", "BtnGame", "BtnNone", "BtnRestore", "BtnStartup", "BtnExplorer", "BtnCopyLog") {
    $UI[$n] = $win.FindName($n)
}
$ColorBoxes = @{}
$global:Syncing = $false

# ---- UI helpers ----
function Brush($hex) { (New-Object Windows.Media.BrushConverter).ConvertFromString($hex) }
function Log($m) {
    $UI.LogBox.AppendText("$m`r`n"); $UI.LogBox.ScrollToEnd()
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
    $b.CornerRadius = New-Object Windows.CornerRadius(8)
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
    $UI.SelCount.Text = "$n selected"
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
function Show-Page($title) {
    foreach ($k in $PageDefs.Keys) {
        $on = ($k -eq $title)
        $UI[$PageDefs[$k]].Visibility = if ($on) { "Visible" } else { "Collapsed" }
        if ($on) { $NavButtons[$k].SetResourceReference([Windows.Controls.Control]::BackgroundProperty, "BtnHoverBrush") }
        else { $NavButtons[$k].Background = [Windows.Media.Brushes]::Transparent }
    }
    $UI.SearchBar.Visibility = if (@("Tweaks", "Services") -contains $title) { "Visible" } else { "Collapsed" }
}
foreach ($k in $PageDefs.Keys) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $win.FindResource("Nav"); $b.Content = $k; $b.Tag = $k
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
    @{ Cat = "S"; Panel = "PanelServices"; Title = "Safe to disable" },
    @{ Cat = "C"; Panel = "PanelServices"; Title = "Only if you don't use them" }
)
Add-Note $UI.PanelTweaks "Tick what you want and press Run Selected. A restore point is created first, and Undo Selected reverses most tweaks."
Add-Note $UI.PanelServices "Every item says what it turns off. Undo restores the Windows default. Xbox, networking, audio, Windows Update and Defender are never touched."
foreach ($sec in $Sections) {
    $panel = $UI[$sec.Panel]
    $Headers[$sec.Cat] = Add-Header $panel $sec.Title
    foreach ($t in ($Tweaks | ? Cat -eq $sec.Cat)) {
        $risk = $RiskOf[$t.Cat]
        $card = New-Card
        $card.Padding = "12,8"; $card.Margin = "0,0,0,4"
        $dp = New-Object Windows.Controls.DockPanel
        $badge = New-Object Windows.Controls.TextBlock
        $badge.Text = $risk.ToUpper(); $badge.FontSize = 10; $badge.FontWeight = "Bold"
        $badge.VerticalAlignment = "Center"; $badge.Margin = "12,0,0,0"; $badge.Foreground = Brush $RiskColor[$risk]
        [Windows.Controls.DockPanel]::SetDock($badge, "Right")
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Content = New-Label $t.Name
        $cb.Add_Click({ Update-Count })
        $dp.Children.Add($badge) | Out-Null; $dp.Children.Add($cb) | Out-Null
        $card.Child = $dp
        $panel.Children.Add($card) | Out-Null
        $t.Box = $cb
        $t | Add-Member -NotePropertyName Row -NotePropertyValue $card -Force
    }
}
function Apply-Filter {
    $q = $UI.Search.Text.Trim().ToLower()
    foreach ($t in $Tweaks) {
        $t.Row.Visibility = if (-not $q -or $t.Name.ToLower().Contains($q)) { "Visible" } else { "Collapsed" }
    }
    foreach ($c in $Headers.Keys) {
        $any = @($Tweaks | ? { $_.Cat -eq $c -and $_.Row.Visibility -eq "Visible" }).Count
        $Headers[$c].Visibility = if ($any -gt 0) { "Visible" } else { "Collapsed" }
    }
}
$UI.Search.Add_TextChanged({ Apply-Filter })

# ---- Performance page ----
Add-Note $UI.PanelPerf "One-click tools for gaming. Laptops: skip the Ultimate Performance and CPU options, they drain the battery and run hot."
Add-ActionCard $UI.PanelPerf "Max Performance Mode" "Ultimate Performance plan with the CPU kept at full speed and no core parking, gaming priority tweaks, GPU scheduling, Game Bar recording off, lower network delay, background apps closed and RAM cleaned. A restore point is created first." @(
    @{ Text = "Enable Max Performance"; Primary = $true; Click = {
        $msg = "Max Performance Mode will:`n`n- Switch to the Ultimate Performance power plan (skipped on laptops)`n- Turn on Game Mode`n- Set Windows visual effects to best performance`n- Turn off background apps and power throttling`n- Apply gaming CPU/GPU/network priority tweaks and GPU scheduling`n- Turn off Game Bar background recording and network delay (Nagle)`n- Keep the CPU at full speed with no core parking (desktops only; runs hotter)`n- Close known background apps (OneDrive, Teams, Widgets, etc.) and pause search indexing, Superfetch and telemetry until you restart`n- Clean RAM`n`nSave your work first. A restore point is created first. Continue?"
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
Add-ActionCard $UI.PanelPerf "Memory" "Empties app working sets, flushes modified pages and purges the standby list, then shows how much memory was freed. Best used right before launching a game." @(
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
Add-Note $UI.PanelPrefs "These apply the moment you flip them. Some (file extensions, hidden files, taskbar) need Restart Explorer to show."
foreach ($p in $Prefs) {
    $card = New-Card
    $card.Padding = "14,9"; $card.Margin = "0,0,0,4"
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
    $msg += "`n`nA restore point is created first."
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
    Update-Count; Log "Selected the recommended safe set."
})
$UI.BtnGame.Add_Click({
    $Tweaks | % { $_.Box.IsChecked = (((@("E", "S") -contains $_.Cat) -and ($_.Name -notmatch "Disk Cleanup")) -or ($MaxSet -contains $_.Name)) }
    Update-Count; Log "Selected the gaming preset (safe set plus the Max Performance tweaks)."
})
$UI.BtnNone.Add_Click({ $Tweaks | % { $_.Box.IsChecked = $false }; Update-Count })
$UI.BtnRestore.Add_Click({ Start-Process rstrui.exe })
$UI.BtnStartup.Add_Click({ Start-Process "ms-settings:startupapps" })
$UI.BtnExplorer.Add_Click({ Stop-Process -Name explorer -Force; Log "Explorer restarted." })
$UI.BtnCopyLog.Add_Click({ [Windows.Clipboard]::SetText($UI.LogBox.Text); Log "Log copied to clipboard." })

# ---- Start up ----
try {
    $cpuInfo = Get-CimInstance Win32_Processor | Select-Object -First 1
    $gpuName = (Get-CimInstance Win32_VideoController | ? { $_.Name -notmatch "Basic|Remote|Virtual" } | Select-Object -First 1).Name
    if (-not $gpuName) { $gpuName = "Unknown GPU" }
    $osName = (Get-CimInstance Win32_OperatingSystem).Caption
    $kind = if (Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue) { "Laptop" } else { "Desktop" }
    $UI.SysInfo.Text = "$($cpuInfo.Name.Trim())`n$gpuName  |  $osName  |  $kind"
} catch { $UI.SysInfo.Text = "System information unavailable" }

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(3)
$timer.Add_Tick({ Update-Stats })

Show-Page "Tweaks"
Set-Theme $DefaultTheme -quiet
Update-Stats
$timer.Start()
Log "Ready. Pick tweaks, or use Recommended / Gaming Preset, then press Run Selected. A restore point is created first."
$win.ShowDialog() | Out-Null
