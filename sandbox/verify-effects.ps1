# Runs inside Windows Sandbox after verify-tweaks.ps1. For each tweak with an effect a script can see, applies it through the
# real engine, looks at the effect the way a user would meet it (names Explorer shows, taskbar buttons, the folder a new
# Explorer window opens at, which right-click menu appears), undoes it and looks again. Screenshots back each step up.
# Writes C:\Out\verify-effects.json and C:\Out\effects\*.png. The sandbox is thrown away afterwards.
$ErrorActionPreference = 'Stop'
$repo = 'C:\TabulaRepo'
$script:TabulaBuild = @{ Version = 'sandbox'; Built = 'n/a'; Commit = 'n/a' }
foreach ($f in (Get-ChildItem "$repo\src\Core" -Filter *.ps1 | Sort-Object Name)) { . $f.FullName }
Set-StrictMode -Version 2.0
$script:TabulaRoot = $repo
[void](Initialize-TabulaLog -Path 'C:\Out\verify-effects.log' -Quiet)
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms
Add-Type -Namespace TabulaFx -Name Keys -MemberDefinition @'
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, System.UIntPtr extra);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, uint data, System.UIntPtr extra);
'@

$shots = 'C:\Out\effects'
New-Item -ItemType Directory -Force $shots | Out-Null
$fx = 'C:\TabulaFx'
New-Item -ItemType Directory -Force $fx | Out-Null
Set-Content "$fx\sample.txt" 'sample'
Set-Content "$fx\secret.txt" 'hidden'
(Get-Item "$fx\secret.txt" -Force).Attributes = 'Hidden'

function Save-Shot([string]$Name) {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "$Name.png"), [Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
}
function Get-Tray {
    $c = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ClassNameProperty, 'Shell_TrayWnd')
    [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $c)
}
function Find-TaskbarButton([string]$Pattern) {
    $tray = Get-Tray
    if (-not $tray) { return $null }
    $c = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::Button)
    foreach ($b in $tray.FindAll('Descendants', $c)) { if ($b.Current.AutomationId -match $Pattern -or $b.Current.Name -match $Pattern) { return $b } }
    $null
}
function Restart-Shell {
    # Explorer reads these settings when it starts. Winlogon restarts it after it ends (AutoRestartShell).
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    $deadline = (Get-Date).AddSeconds(45)
    do { Start-Sleep -Milliseconds 500 } until ((Find-TaskbarButton '^StartButton$') -or (Get-Date) -gt $deadline)
    if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe; Start-Sleep 5 }
    Start-Sleep 3
}
function Close-ExplorerWindows { foreach ($w in @((New-Object -ComObject Shell.Application).Windows())) { try { $w.Quit() } catch { } } }
function Get-FxItems {
    # Opens the fixture folder in Explorer and returns the list items it shows, as UI Automation elements.
    Close-ExplorerWindows; Start-Sleep 1
    Start-Process explorer.exe $fx; Start-Sleep 5
    $cond = New-Object Windows.Automation.AndCondition(
        (New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ClassNameProperty, 'CabinetWClass')),
        (New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::NameProperty, 'TabulaFx')))
    $win = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $cond)
    if (-not $win) { return @() }
    $li = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem)
    @($win.FindAll('Descendants', $li))
}

# Each probe returns a short string describing what a user would see.
$probes = @{
    Names       = { $n = @(Get-FxItems | ForEach-Object { $_.Current.Name } | Sort-Object); if ($n.Count) { $n -join ',' } else { 'no items found' } }
    LaunchTo    = {
        Close-ExplorerWindows; Start-Sleep 1
        Start-Process explorer.exe; Start-Sleep 5
        $w = @((New-Object -ComObject Shell.Application).Windows()) | Select-Object -Last 1
        if ($w) { $w.LocationName } else { 'no window' }
    }
    ContextMenu = {
        # A mouse right-click: the Menu key and Shift+F10 open the classic menu even without the tweak.
        $item = @(Get-FxItems | Where-Object { $_.Current.Name -like 'sample*' })[0]
        if (-not $item) { return 'no item to click' }
        $r = $item.Current.BoundingRectangle
        [void][TabulaFx.Keys]::SetCursorPos([int]($r.X + 30), [int]($r.Y + $r.Height / 2))
        [TabulaFx.Keys]::mouse_event(0x08, 0, 0, 0, [UIntPtr]::Zero); [TabulaFx.Keys]::mouse_event(0x10, 0, 0, 0, [UIntPtr]::Zero)
        Start-Sleep 2
        # The classic menu is a Win32 popup menu (window class #32768); the Windows 11 menu is not.
        $c = New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::ClassNameProperty, '#32768')
        if ([Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $c)) { 'classic' } else { 'not classic' }
    }
    StartX      = { $s = Find-TaskbarButton '^StartButton$'; if ($s) { 'x=' + [int]$s.Current.BoundingRectangle.X } else { 'no start button' } }
    TaskView    = { if (Find-TaskbarButton 'TaskView|^Task View') { 'shown' } else { 'hidden' } }
    Widgets     = { if (Find-TaskbarButton 'Widgets') { 'shown' } else { 'hidden' } }
    AdId        = { $id = & powershell.exe -NoProfile -Command "[Windows.System.UserProfile.AdvertisingManager, Windows.System.UserProfile, ContentType = WindowsRuntime]::AdvertisingId"; if ("$id".Trim()) { 'id present' } else { 'id empty' } }
    DoMode      = { try { [string](Get-DOConfig).DownloadMode } catch { 'Get-DOConfig failed: ' + $_.Exception.Message } }
}

# probe, whether Explorer must restart first, and what "on" and "off" look like.
$checks = @(
    @{ id = 'file-extensions'; probe = 'Names'; restart = $true; on = { $args[0] -match 'sample\.txt' }; off = { $args[0] -match 'sample' -and $args[0] -notmatch 'sample\.txt' } }
    @{ id = 'hidden-files'; probe = 'Names'; restart = $true; on = { $args[0] -match 'secret' }; off = { $args[0] -match 'sample' -and $args[0] -notmatch 'secret' } }
    @{ id = 'this-pc-launch'; probe = 'LaunchTo'; restart = $false; on = { $args[0] -eq 'This PC' }; off = { $args[0] -ne 'This PC' } }
    @{ id = 'classic-context-menu'; probe = 'ContextMenu'; restart = $true; on = { $args[0] -eq 'classic' }; off = { $args[0] -eq 'not classic' } }
    @{ id = 'taskbar-left'; probe = 'StartX'; restart = $true; on = { $args[0] -match '^x=(\d+)$' -and [int]$Matches[1] -lt 60 }; off = { $args[0] -match '^x=(\d+)$' -and [int]$Matches[1] -ge 60 } }
    @{ id = 'hide-task-view'; probe = 'TaskView'; restart = $true; on = { $args[0] -eq 'hidden' }; off = { $args[0] -eq 'shown' } }
    @{ id = 'hide-widgets'; probe = 'Widgets'; restart = $true; on = { $args[0] -eq 'hidden' }; off = { $args[0] -eq 'shown' } }
    @{ id = 'disable-ad-id'; probe = 'AdId'; restart = $false; on = { $args[0] -eq 'id empty' }; off = { $args[0] -eq 'id present' } }
    @{ id = 'delivery-optimization-off'; probe = 'DoMode'; restart = $false; on = { $args[0] -match '^(0|HttpOnly|CdnOnly)$' }; off = { $args[0] -notmatch '^(0|HttpOnly|CdnOnly)$' } }
)

$cfg = Get-TabulaConfig
$prof = Get-TabulaProfile
$out = New-Object System.Collections.Generic.List[object]
foreach ($c in $checks) {
    $id = $c.id
    $t = @($cfg['tweaks'] | Where-Object { $_['id'] -eq $id })[0]
    $rec = [ordered]@{ id = $id; build = $prof.Os.Build; probe = $c.probe }
    try {
        if ((Get-TabulaTweakState -Tweak $t -Profile $prof).State -ne 'Unset') { $rec.result = 'inconclusive'; $rec.note = 'not unset to begin with'; $out.Add([pscustomobject]$rec); continue }
        $rec.before = [string](& $probes[$c.probe]); Save-Shot "$id-1-before"
        # Hold is cleared on purpose: this is a disposable machine.
        $item = [pscustomobject]@{ Kind = 'tweak'; Id = $id; Name = [string]$t['name']; Risk = [string]$t['risk']; Item = $t; Hold = $null }
        $rec.apply = @(Invoke-TabulaPlan -Plan @($item) -Profile $prof -NoRestorePoint)[0].Status
        if ($c.restart) { Restart-Shell }
        $rec.on = [string](& $probes[$c.probe]); Save-Shot "$id-2-on"
        [TabulaFx.Keys]::keybd_event(0x1B, 0, 0, [UIntPtr]::Zero); [TabulaFx.Keys]::keybd_event(0x1B, 0, 2, [UIntPtr]::Zero)   # Esc closes an open menu
        $rec.undo = (@(Invoke-TabulaUndo -Tweaks $cfg['tweaks']) | ForEach-Object { @($_) } | ForEach-Object { $_.Status }) -join ','
        if ($c.restart) { Restart-Shell }
        $rec.off = [string](& $probes[$c.probe]); Save-Shot "$id-3-off"
        [TabulaFx.Keys]::keybd_event(0x1B, 0, 0, [UIntPtr]::Zero); [TabulaFx.Keys]::keybd_event(0x1B, 0, 2, [UIntPtr]::Zero)
        $seen = (& $c.off $rec.before) -and (& $c.on $rec.on) -and (& $c.off $rec.off)
        $rec.result = if ($rec.apply -eq 'applied' -and $rec.undo -eq 'reverted' -and $seen) { 'pass' } else { 'effect not seen' }
    }
    catch { $rec.result = 'error'; $rec.note = $_.Exception.Message }
    Close-ExplorerWindows
    $out.Add([pscustomobject]$rec)
}
$out | ConvertTo-Json -Depth 4 | Set-Content -Encoding UTF8 'C:\Out\verify-effects.json'
'verify-effects finished: {0}' -f (($out.ToArray() | Group-Object result | ForEach-Object { '{0} {1}' -f $_.Count, $_.Name }) -join ', ') | Add-Content -Encoding UTF8 'C:\Out\probe.txt'
