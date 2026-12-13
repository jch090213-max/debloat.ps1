# JCH / Frame Desk 1.0 | Windows PowerShell 5.1 or PowerShell 7 on Windows
# No administrator access required. No downloads or service changes.
param([switch]$SelfTest)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$held = @{}
$session = [Diagnostics.Process]::GetCurrentProcess().SessionId
$game = 'VALORANT-Win64-Shipping'
$mode = @{Active=$false;Seen=$false}
$history = [Collections.Generic.List[double]]::new()
function Set-QuietProcess($proc) {
    if ($proc.SessionId -ne $session -or $held.ContainsKey($proc.Id)) {return}
    if ($proc.PriorityClass -ne 'Normal') {return}
    $null = $proc.StartTime
    $proc.PriorityClass = 'BelowNormal'
    $held[$proc.Id] = $proc
}
function Restore-Session {
    $mode.Active = $false
    foreach ($idKey in @($held.Keys)) {
        $proc = $held[$idKey]
        try {
            $proc.Refresh()
            if (!$proc.HasExited -and $proc.PriorityClass -eq 'BelowNormal') {
                $proc.PriorityClass = 'Normal'
            }
            $held.Remove($idKey)
        } catch {continue}
    }
    return $held.Count
}
function Get-Targets {
    $names = @()
    if ($launchers.Checked) {$names += 'EpicGamesLauncher','EpicWebHelper','steamwebhelper','Battle.net'}
    if ($browsers.Checked) {$names += 'chrome','msedge','brave','firefox'}
    if ($names.Count) {
        Get-Process -Name $names -ErrorAction SilentlyContinue | Where-Object {
            $_.SessionId -eq $session -and $_.Id -ne $PID
        }
    }
}
function Get-FrameReport {
    $path = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'VALORANT\Saved\Logs'
    $logs = Get-ChildItem -LiteralPath $path -Filter 'ShooterGame*.log' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 5
    foreach ($log in $logs) {
        $rows = @(Select-String -LiteralPath $log.FullName -Pattern '^\s*Work \+ Slack Frames (Under|Over) (\d+)fps:\s*(\d+)' -ErrorAction SilentlyContinue)
        for ($i=$rows.Count-1; $i -ge 0; $i--) {
            if ($rows[$i].Matches[0].Groups[2].Value -ne '360') {continue}
            $total = 0L
            for ($j=$i; $j -ge 0; $j--) {
                $g = $rows[$j].Matches[0].Groups
                $total += [long]$g[3].Value
                if ($g[1].Value -eq 'Under') {
                    if ($total -gt 0) {
                        $fast = [long]$rows[$i].Matches[0].Groups[3].Value
                        return ('{0:P1} above 360 FPS  /  {1:N0} frames  /  {2:g}' -f ($fast/$total),$total,$log.LastWriteTime)
                    }
                    break
                }
            }
        }
    }
    return 'No completed frame sample found in recent logs.'
}
function New-Control($kind,$parent,$x,$y,$w,$h,$caption,$size,$color) {
    $c = New-Object ('Windows.Forms.'+$kind)
    $c.SetBounds($x,$y,$w,$h)
    $c.Text = $caption
    $c.Font = [Drawing.Font]::new('Segoe UI',$size)
    $c.ForeColor = [Drawing.ColorTranslator]::FromHtml($color)
    $parent.Controls.Add($c)
    return $c
}
$ink='#EDF4FF'
$muted='#B1C1D7'
$mint='#63E7BC'
$form = [Windows.Forms.Form]::new()
$form.Text = 'JCH  /  Frame Desk'
$form.ClientSize = [Drawing.Size]::new(740,640)
$form.StartPosition='CenterScreen'
$form.FormBorderStyle='FixedSingle'
$form.MaximizeBox=$false
$form.BackColor=[Drawing.ColorTranslator]::FromHtml('#101724')
$form.AutoScroll=$true
function LabelAt($x,$y,$w,$h,$caption,$size=10,$color=$ink) {
    New-Control Label $form $x $y $w $h $caption $size $color
}
function ButtonAt($x,$y,$w,$caption) {
    $b = New-Control Button $form $x $y $w 40 $caption 10 $ink
    $b.FlatStyle='Flat'
    $b.FlatAppearance.BorderSize=0
    $b.BackColor=[Drawing.ColorTranslator]::FromHtml('#283952')
    $b.Cursor=[Windows.Forms.Cursors]::Hand
    return $b
}
$null = LabelAt 28 18 430 24 'JCH    /    PERFORMANCE LAB                                     01' 9 $mint
$null = LabelAt 26 43 440 50 'Frame Desk' 24
$status = LabelAt 480 58 230 26 'MONITORING' 10 $mint
$status.TextAlign='MiddleRight'
$cpu = LabelAt 28 108 215 32 'CPU    ...' 14
$ram = LabelAt 270 108 210 32 'RAM    ...' 14
$gameState = LabelAt 490 108 225 32 'VALORANT    ...' 12
$chart = New-Control Panel $form 30 149 680 72 '' 9 $ink
$chart.BackColor=[Drawing.ColorTranslator]::FromHtml('#19263B')
$chart.Add_Paint({
    param($sender,$eventArgs)
    $pen = [Drawing.Pen]::new([Drawing.Color]::FromArgb(99,231,188),2)
    try {
        for ($i=1;$i -lt $history.Count;$i++) {
            $eventArgs.Graphics.DrawLine($pen,[int](($i-1)*11.5),[int](69-$history[$i-1]*0.66),[int]($i*11.5),[int](69-$history[$i]*0.66))
        }
    } finally {$pen.Dispose()}
})
$null = LabelAt 28 228 680 23 'SYSTEM CPU   /   Last 2 minutes   /   0 to 100%' 9 $muted
$null = LabelAt 28 262 680 29 'Gaming session' 14
$null = LabelAt 28 297 680 27 'Lower CPU priority while VALORANT runs. Close this window normally to restore.' 10 $muted
$launchers = New-Control CheckBox $form 30 326 325 30 'Epic, Steam web helpers and Battle.net' 10 $ink
$launchers.Checked=$true
$browsers = New-Control CheckBox $form 373 326 320 30 'Browsers (may slow video and calls)' 10 $ink
$start = ButtonAt 30 370 205 'Start session'
$start.BackColor=[Drawing.ColorTranslator]::FromHtml($mint)
$start.ForeColor=$form.BackColor
$undo = ButtonAt 245 370 180 'Restore now'
$preview = ButtonAt 435 370 275 'Preview processes'
$detail = LabelAt 28 421 680 47 'Preview first. No apps will be closed. Restore before force-quitting or updating.' 10 $muted
$null = LabelAt 28 478 680 30 'VALORANT   /   Last logged work + slack sample' 13
$report = LabelAt 28 517 680 31 'Read local frame buckets to compare sessions. This is not live FPS.' 10 $muted
$read = ButtonAt 30 561 205 'Read game log'
$effects = ButtonAt 245 561 220 'Windows visual effects'
$startup = ButtonAt 475 561 235 'Startup apps'
function Stop-Boost {
    $failed = Restore-Session
    $status.Text = 'MONITORING'
    $start.Enabled = $launchers.Enabled = $browsers.Enabled = ($failed -eq 0)
    $detail.Text = if ($failed) {"Restore failed for $failed processes. Retry or restart those apps."} else {'Session ended. All tracked priorities restored or released.'}
}
function Update-Boost {
    $running = $null -ne (Get-Process -Name $game -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session | Select-Object -First 1)
    $gameState.Text = if ($running) {'VALORANT   /   LIVE'} else {'VALORANT   /   IDLE'}
    if (!$mode.Active) {return}
    if (!$running) {
        if ($mode.Seen) {Stop-Boost} else {$status.Text='WAITING FOR GAME'}
        return
    }
    $mode.Seen = $true
    $status.Text='SESSION ACTIVE'
    $skipped=0
    foreach ($key in @($held.Keys)) {
        if ($held[$key].HasExited) {$held.Remove($key)}
    }
    foreach ($proc in Get-Targets) {
        try {Set-QuietProcess $proc} catch {$skipped++}
    }
    $detail.Text = "Below normal: $($held.Count)   /   Access skipped: $skipped   /   Auto-restore on game exit."
}
$preview.Add_Click({
    $list = @(Get-Targets | Group-Object ProcessName | ForEach-Object {"$($_.Name) x$($_.Count)"})
    $detail.Text = if ($list.Count) {$list -join '    '} else {'No matching apps running.'}
})
$start.Add_Click({
    if (!$launchers.Checked -and !$browsers.Checked) {$detail.Text='Choose at least one group.';return}
    $mode.Active=$true
    $mode.Seen=$false
    $start.Enabled=$launchers.Enabled=$browsers.Enabled=$false
    $detail.Text='Launch VALORANT normally. Keep this panel open.'
    Update-Boost
})
$undo.Add_Click({Stop-Boost})
$read.Add_Click({try {$report.Text=Get-FrameReport} catch {$report.Text='Log unavailable. Retry after a match.'}})
$effects.Add_Click({try {Start-Process "$env:WINDIR\System32\SystemPropertiesPerformance.exe"} catch {$detail.Text='Windows could not open Performance Options.'}})
$startup.Add_Click({try {Start-Process 'ms-settings:startupapps'} catch {$detail.Text='Windows could not open Startup apps.'}})
$timer = [Windows.Forms.Timer]::new()
$timer.Interval=2000
$timer.Add_Tick({
    try {Update-Boost} catch {$detail.Text='Session check failed. Use Restore now.'}
    try {
        $load = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -OperationTimeoutSec 1).PercentProcessorTime
        if ($null -eq $load) {throw 'No counter'}
        $cpu.Text="CPU    $load%"
        $history.Add([double]$load)
        if ($history.Count -gt 60) {$history.RemoveAt(0)}
        $chart.Invalidate()
    } catch {$cpu.Text='CPU    n/a'}
    try {
        $os=Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 1
        $ram.Text='RAM    {0:P0}' -f (1-$os.FreePhysicalMemory/$os.TotalVisibleMemorySize)
    } catch {$ram.Text='RAM    n/a'}
})
$form.Add_FormClosing({
    param($sender,$eventArgs)
    Stop-Boost
    if ($held.Count) {
        $answer=[Windows.Forms.MessageBox]::Show('Some priorities could not be restored. Close anyway?','Frame Desk','YesNo')
        $eventArgs.Cancel=($answer -ne 'Yes')
    }
})
try {
    if ($SelfTest) {
        $game = "JCH-Nonexistent-Test-Game"
        $form.Opacity=0
        $form.Show()
        $preview.PerformClick()
        $start.PerformClick()
        if (!$mode.Active) {throw 'Start failed'}
        $undo.PerformClick()
        $form.Close()
        Update-Boost
        Get-FrameReport
        if ($held.Count -or $mode.Active) {throw 'Unexpected session'}
        'Panel created. No tuning applied.'
    } else {
        $timer.Start()
        [void]$form.ShowDialog()
    }
} finally {
    $timer.Dispose()
    $null=Restore-Session
    $form.Dispose()
}

