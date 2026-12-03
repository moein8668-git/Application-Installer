<#
.SYNOPSIS
    Application Launcher (WPF UI) - installs a checklist of apps/tweaks from config.json.
.DESCRIPTION
    - "Sequential" tasks run one after another, in config order.
    - "Parallel" tasks all start together after the sequential ones finish.
    - Session and package logs go to %TEMP%,
      because the installer is meant to live on a read-only ISO.
    Developer switch: -DryRunSnapshotDir <folder> starts nothing, renders PNG snapshots of the window and exits.
#>
param([string]$DryRunSnapshotDir, [switch]$LaunchWindow)

function Show-AppMessage([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    Add-Type -AssemblyName PresentationFramework
    $layout = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="460" SizeToContent="Height" ResizeMode="NoResize" WindowStyle="None"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="14"
        Background="{DynamicResource Surface}" Foreground="{DynamicResource Text}">
  <Border BorderThickness="1" BorderBrush="{DynamicResource Border}" Padding="24">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <StackPanel x:Name="Heading" Orientation="Horizontal" Background="Transparent">
        <TextBlock x:Name="Symbol" FontFamily="Segoe MDL2 Assets" FontSize="21" VerticalAlignment="Center" Margin="0,0,12,0"/>
        <TextBlock x:Name="Caption" FontSize="20" FontWeight="SemiBold"/>
      </StackPanel>
      <ScrollViewer Grid.Row="1" Margin="0,16,0,22" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <TextBlock x:Name="Body" TextWrapping="Wrap"/>
      </ScrollViewer>
      <WrapPanel x:Name="Actions" Grid.Row="2" HorizontalAlignment="Right"/>
    </Grid>
  </Border>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Parse($layout)
    $dialog.MaxHeight = [Windows.SystemParameters]::WorkArea.Height * 0.85
    $dialog.MaxWidth = [Windows.SystemParameters]::WorkArea.Width
    $owner = $script:win
    if ($owner -and $owner.IsVisible) {
        $dialog.Owner = $owner
        $dialog.ShowInTaskbar = $false
        $dialog.WindowStartupLocation = 'CenterOwner'
    }
    if ($owner) {
        $dialog.Resources.MergedDictionaries.Add($owner.Resources)
        $dialog.Icon = $owner.Icon
        $dialog.FontFamily = $owner.FontFamily
    } else {
        # Startup errors can precede the main window and its resource dictionary.
        $palette = @{ Surface='#1E2128'; Text='#E8EAEE'; Border='#2F343F'; Accent='#2DD4BF'; Warn='#D29922'; Err='#F85149' }
        foreach ($key in $palette.Keys) { $dialog.Resources[$key] = [Windows.Media.BrushConverter]::new().ConvertFromString($palette[$key]) }
    }
    $dialog.Title = "Application Installer - $icon"
    $dialog.FindName('Caption').Text = $icon
    $dialog.FindName('Body').Text = $text
    $symbol = $dialog.FindName('Symbol')
    $symbol.Text = [char](@{ Error=0xEA39; Warning=0xE7BA; Information=0xE946; Question=0xE897 }[$icon])
    $brush = switch ($icon) { 'Error' { 'Err' } 'Warning' { 'Warn' } default { 'Accent' } }
    $symbol.Foreground = $dialog.FindResource($brush)
    $dialog.FindName('Heading').add_MouseLeftButtonDown({ $dialog.DragMove() })
    $choices = switch ($buttons) { 'YesNoCancel' { 'Yes','No','Cancel' } 'YesNo' { 'Yes','No' } default { 'OK' } }
    $dismiss = @($choices)[-1]
    $dialog.Tag = $dismiss
    foreach ($choice in $choices) {
        $button = [Windows.Controls.Button]::new()
        $button.Content = $choice
        $button.MinWidth = 72
        $button.Margin = [Windows.Thickness]::new(6,0,0,0)
        $button.IsDefault = $choice -eq $dismiss
        $styleKey = if ($button.IsDefault) { 'Primary' } else { 'Outline' }
        $style = $dialog.TryFindResource($styleKey)
        if ($style) { $button.Style = $style }
        else {
            $button.Background = $dialog.FindResource('Accent')
            $button.Foreground = [Windows.Media.Brushes]::Black
            $button.Padding = [Windows.Thickness]::new(14,6,14,6)
        }
        $button.add_Click({ param($sender,$eventArgs) $dialog.Tag = $sender.Content; $dialog.Close() })
        [void]$dialog.FindName('Actions').Children.Add($button)
        if ($button.IsDefault) { [Windows.Input.FocusManager]::SetFocusedElement($dialog,$button) }
    }
    $dialog.add_PreviewKeyDown({
        param($sender,$eventArgs)
        if ($eventArgs.Key -eq 'Escape') { $eventArgs.Handled = $true; $sender.Close() }
    })
    [void]$dialog.ShowDialog()
    return [string]$dialog.Tag
}

if ($LaunchWindow) {
    $ErrorActionPreference = 'Stop'
    $path = Join-Path $PSScriptRoot 'config.json'
    if (-not (Test-Path -LiteralPath $path)) { $path = Join-Path $PSScriptRoot 'config.example.json' }
    $style = 'Normal'
    try {
        $config = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($config.settings.hideConsole -eq $true) { $style = 'Hidden' }
    } catch { } # The application reports missing or invalid configuration.
    $options = @{
        FilePath = Join-Path $PSHOME 'powershell.exe'
        ArgumentList = '-STA -NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
        WorkingDirectory = $PSScriptRoot
        WindowStyle = $style
    }
    $options.Verb = 'RunAs'
    try { Start-Process @options }
    catch { [void](Show-AppMessage $_.Exception.Message 'OK' 'Error') }
    return
}

# ---------------------------------------------------------------- STEP 0: need an STA thread for WPF
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $argList = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($DryRunSnapshotDir) { $argList += @('-DryRunSnapshotDir', "`"$DryRunSnapshotDir`"") }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Wait
    exit
}

try {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
} catch {
    Write-Host "Failed to load WPF: $_"
    Read-Host 'Press Enter to exit'
    exit
}

if ($Host.Name -eq 'ConsoleHost') { $Host.UI.RawUI.WindowTitle = 'Application Launcher - log window' }
$script:DryRun = [bool]$DryRunSnapshotDir

if (-not ('TaskVm' -as [type])) {
Add-Type -TypeDefinition @'
using System.ComponentModel;
public class TaskVm : INotifyPropertyChanged {
    public event PropertyChangedEventHandler PropertyChanged;
    void N(string p) { var h = PropertyChanged; if (h != null) h(this, new PropertyChangedEventArgs(p)); }
    bool _sel; string _status = ""; string _kind = ""; bool _missing;
    public string Id { get; set; }
    public string Name { get; set; }
    public string Type { get; set; }
    public string File { get; set; }
    public object Task { get; set; }
    public int Attempts { get; set; }
    public bool DefaultSelected { get; set; }
    public bool Selected { get { return _sel; } set { if (_sel != value) { _sel = value; N("Selected"); } } }
    public bool Missing { get { return _missing; } set { if (_missing != value) { _missing = value; N("Missing"); } } }
    public string Status { get { return _status; } set { _status = value; N("Status"); } }
    public string Kind { get { return _kind; } set { _kind = value; N("Kind"); } }
}
public class LogVm {
    public string Time { get; set; }
    public string Level { get; set; }
    public string Message { get; set; }
}
public static class Dwm {
    [System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, ExactSpelling = true)]
    public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);

    [System.Runtime.InteropServices.DllImport("dwmapi.dll")]
    public static extern int DwmSetWindowAttribute(System.IntPtr hwnd, int attr, ref int value, int size);
}
'@
}

# Give the WPF window a taskbar identity separate from its PowerShell host.
[void][Dwm]::SetCurrentProcessExplicitAppUserModelID('Moein.ApplicationInstaller.Launcher')

# ---------------------------------------------------------------- logging (screen + console + file in %TEMP%)
$script:logItems = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$script:win = $null
$script:LogDir = Join-Path $env:TEMP 'AppInstaller_Logs'
try { if (-not (Test-Path -LiteralPath $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null } } catch { }
$script:SessionLogPath = Join-Path $script:LogDir ("session_{0}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))

function Write-AppLog {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'RUN')][string]$Level = 'INFO'
    )
    $time = Get-Date -Format 'HH:mm:ss'
    $line = "[$time] [$Level] $Message"
    Write-Host $line
    try { Add-Content -LiteralPath $script:SessionLogPath -Value $line -Encoding UTF8 } catch { }
    $l = New-Object LogVm
    $l.Time = $time; $l.Level = $Level; $l.Message = $Message
    $script:logItems.Add($l)
    if ($script:win) {
        $scroll = $script:win.FindName('LogScroll')
        if ($scroll) { $scroll.ScrollToEnd() }
    }
}

# ---------------------------------------------------------------- config
function Show-FatalMessage([string]$text) {
    [void](Show-AppMessage $text 'OK' 'Error')
}

$configPath = Join-Path $PSScriptRoot 'config.json'
if (-not (Test-Path -LiteralPath $configPath)) {
    $configPath = Join-Path $PSScriptRoot 'config.example.json'
}
try {
    if (Test-Path -LiteralPath $configPath) {
        $configJson = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
        # Both sections must EXIST, but either one may be an empty array ([]).
        if ($null -eq $configJson.sequential -or $null -eq $configJson.parallel) {
            throw "Invalid config format - missing required sections (sequential or parallel)."
        }
        # Force real arrays (ConvertFrom-Json returns a single object for 1-item lists)
        $configJson.sequential = @($configJson.sequential)
        $configJson.parallel   = @($configJson.parallel)
    } else {
        $configJson = [pscustomobject]@{ sequential = @(); parallel = @() }
        $script:configMissingWarning = 'No configuration found. Use the configuration editor to add tasks.'
    }
} catch {
    Show-FatalMessage "Config Error: $_"
    exit
}

# ---- schema v2: settings, presets, task ids (all optional - old configs keep working)
function Get-TaskSlug([string]$text) {
    $s = ([string]$text).ToLower() -replace '[^a-z0-9]+', '-'
    $s = $s.Trim('-')
    if ($s) { return $s } else { return 'task' }
}
function Get-TaskKey($t) {
    if ($t.PSObject.Properties['id'] -and $t.id) { return [string]$t.id }
    return (Get-TaskSlug $t.name)
}
$script:Settings = @{ autoStartSeconds = 30; defaultPreset = 'Standard'; sequentialDelayMs = 0 }
$script:UserPresets = @()
if ($configJson.PSObject.Properties['settings'] -and $configJson.settings) {
    $st = $configJson.settings
    $script:Settings.backgroundImage = [string]$st.backgroundImage
    $script:Settings.backgroundColor = [string]$st.backgroundColor
    if ($st.PSObject.Properties['autoStartSeconds'] -and $null -ne $st.autoStartSeconds) {
        $n = 0
        if ([int]::TryParse([string]$st.autoStartSeconds, [ref]$n) -and $n -ge 0) { $script:Settings.autoStartSeconds = [Math]::Min($n, 600) }
    }
    if ($st.PSObject.Properties['defaultPreset'] -and $st.defaultPreset) { $script:Settings.defaultPreset = [string]$st.defaultPreset }
    # Pause (milliseconds) after each Sequential task, before the next task starts. 0 = no pause.
    if ($st.PSObject.Properties['sequentialDelayMs'] -and $null -ne $st.sequentialDelayMs) {
        $d = 0L
        if ([long]::TryParse([string]$st.sequentialDelayMs, [ref]$d) -and $d -ge 0) { $script:Settings.sequentialDelayMs = [int][Math]::Min($d, 600000) }
    }
}
if ($configJson.PSObject.Properties['presets'] -and $configJson.presets) {
    $script:UserPresets = @($configJson.presets | Where-Object { $_ -and $_.name })
}

function Get-ConfigValidationResults {
    param($Config, [string]$Root)
    $results = New-Object System.Collections.Generic.List[string]
    $validTypes = @('reg', 'exe', 'msi', 'bat', 'cmd')

    if (-not $Config) {
        $results.Add('[ERROR] Config object is empty.')
        return $results
    }

    foreach ($section in @('sequential', 'parallel')) {
        $tasks = @($Config.$section)
        if ($tasks.Count -eq 0) {
            $results.Add("[INFO] Section '$section' has no tasks.")
            continue
        }

        $index = 0
        foreach ($task in $tasks) {
            $index++
            $label = if ($task.name) { $task.name } else { "$section #$index" }

            if (-not $task.name) { $results.Add("[ERROR] $section entry #$index`: missing 'name'.") }
            if (-not $task.file) {
                $results.Add("[ERROR] $label`: missing 'file' path.")
            } else {
                $fullPath = Resolve-MediaFile $Root $task.file
                if (-not [IO.File]::Exists($fullPath)) {
                    $results.Add("[WARN]  $label`: file not found -> $($task.file)")
                } else {
                    $results.Add("[OK]    $label`: $($task.file)")
                }
            }
            if (-not $task.type) {
                $results.Add("[WARN]  $label`: missing 'type' (reg/exe/msi/bat/cmd).")
            } elseif ($task.type -notin $validTypes) {
                $results.Add("[WARN]  $label`: unknown type '$($task.type)'.")
            }
        }
    }

    # ids + presets
    $allTasks = @(@($Config.sequential) + @($Config.parallel) | Where-Object { $_ })
    $keys = @($allTasks | ForEach-Object { Get-TaskKey $_ })
    foreach ($dup in @($keys | Group-Object | Where-Object { $_.Count -gt 1 })) {
        $results.Add("[ERROR] Duplicate task id '$($dup.Name)' - presets cannot tell these tasks apart.")
    }
    $presetNames = @('Standard', 'Everything')
    foreach ($p in @($script:UserPresets)) {
        $presetNames += [string]$p.name
        foreach ($id in @($p.tasks)) {
            if ($id -and ($keys -notcontains [string]$id)) { $results.Add("[WARN]  Preset '$($p.name)': unknown task id '$id' (ignored).") }
        }
    }
    if ($presetNames -notcontains $script:Settings.defaultPreset) {
        $results.Add("[WARN]  settings.defaultPreset '$($script:Settings.defaultPreset)' does not exist - using Standard.")
    }

    $warnCount = @($results | Where-Object { $_ -match '^\[WARN\]' }).Count
    $errCount = @($results | Where-Object { $_ -match '^\[ERROR\]' }).Count
    $okCount = @($results | Where-Object { $_ -match '^\[OK\]' }).Count
    $results.Add('')
    $results.Add("Summary: $errCount error(s), $warnCount warning(s), $okCount file(s) found.")
    if ($errCount -gt 0) {
        $results.Add('[INFO]  Fix errors in config.json before deploying to target machines.')
    }
    return $results
}

function Write-ValidationResults {
    param($Results)
    foreach ($line in $Results) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $level = 'INFO'
        if ($line -match '^\[ERROR\]') { $level = 'ERROR' }
        elseif ($line -match '^\[WARN\]') { $level = 'WARN' }
        elseif ($line -match '^\[OK\]') { $level = 'OK' }
        Write-AppLog ($line -replace '^\[(ERROR|WARN|OK|INFO)\]\s*', '') -Level $level
    }
}

# ---------------------------------------------------------------- engine helpers
function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-TaskIgnoreExitCode {
    param($Task)
    if ($Task.PSObject.Properties['ignoreExitCode'] -and $Task.ignoreExitCode) { return $true }
    return $false
}

function Get-PackageLogPath {
    # Logs must go to a WRITABLE place: the installer lives on a read-only ISO.
    param($Task)
    try {
        $safe = ([string]$Task.name) -replace '[^\w\.\-]', '_'
        if ([string]::IsNullOrWhiteSpace($safe)) { $safe = 'package' }
        return (Join-Path $script:LogDir "$safe.log")
    } catch {
        return $null
    }
}

# Windows Installer (MSI) error codes we know how to explain.
# https://learn.microsoft.com/en-us/windows/win32/msi/error-codes
$script:MsiFailureMessages = @{
    1601 = 'Windows Installer service is not accessible (service busy or damaged)'
    1602 = 'Installation was cancelled by the user'
    1603 = 'Fatal error during installation (often: pending reboot, missing prerequisite, or a conflicting/old version). See the package log in %TEMP%\AppInstaller_Logs'
    1604 = 'Installation suspended - not finished'
    1605 = 'This action is only valid for products that are currently installed'
    1612 = 'The installation source for this product is not available'
    1619 = 'Package could not be opened (file missing, corrupt, or not reachable)'
    1620 = 'Package is invalid or corrupt'
    1622 = 'Error opening the installation log file'
    1624 = 'Error applying transforms'
    1625 = 'Installation is blocked by a system policy'
    1633 = 'This package does not support this platform (32-bit vs 64-bit mismatch?)'
    1639 = 'Invalid command-line argument - check "args" in config.json'
    1640 = 'Installation from a Terminal Server session is not permitted'
    1642 = 'The upgrade patch cannot be applied - source product not installed'
    1645 = 'Windows Installer does not permit installation from a Remote Desktop session'
}

# Classify a finished process. Returns @{ State; Message }
#   State: Success | Reboot | Retry | Failed
# Applies to every task type (3010/1641/1618 are common for EXE installers too).
function Get-ExitCodeResult {
    param($Task, [int]$ExitCode, [bool]$IgnoreExit)

    # Per-task override: "successCodes": [0, 5, 1638]
    if ($Task.PSObject.Properties['successCodes'] -and $Task.successCodes) {
        if (@($Task.successCodes) -contains $ExitCode) {
            return @{ State = 'Success'; Message = "finished (exit code $ExitCode accepted by config)" }
        }
    }

    if ($ExitCode -eq 0) {
        return @{ State = 'Success'; Message = 'installed successfully' }
    }

    # Always-meaningful reboot codes (even when the task ignores exit codes)
    if ($ExitCode -eq 3010) { return @{ State = 'Reboot'; Message = 'installed - RESTART REQUIRED (exit 3010)' } }
    if ($ExitCode -eq 1641) { return @{ State = 'Reboot'; Message = 'installed - installer started a restart (exit 1641)' } }

    if ($IgnoreExit) {
        return @{ State = 'Success'; Message = "finished (exit code $ExitCode, ignored)" }
    }

    switch ($ExitCode) {
        1618 { return @{ State = 'Retry'; Message = 'another installation is already running (exit 1618)' } }
        1601 { return @{ State = 'Retry'; Message = 'Windows Installer service not ready (exit 1601)' } }
    }

    if ($Task.type -eq 'msi') {
        if ($ExitCode -eq 1638) {
            return @{ State = 'Success'; Message = 'already installed (same or newer version present, exit 1638)' }
        }
        if ($script:MsiFailureMessages.ContainsKey($ExitCode)) {
            return @{ State = 'Failed'; Message = "MSI error ${ExitCode}: $($script:MsiFailureMessages[$ExitCode])" }
        }
    }

    return @{ State = 'Failed'; Message = "failed with exit code $ExitCode" }
}

$script:MaxRetries = 3
$script:RetryDelaySeconds = 20

function Get-TaskWindowStyle {
    param($Task)
    if ($Task.PSObject.Properties['hiddenWindow'] -and $Task.hiddenWindow) {
        return [System.Diagnostics.ProcessWindowStyle]::Hidden
    }
    switch ($Task.type) {
        'reg' { return [System.Diagnostics.ProcessWindowStyle]::Hidden }
        default { return [System.Diagnostics.ProcessWindowStyle]::Normal }
    }
}

function Start-TaskProcess {
    param(
        [Parameter(Mandatory)]$Task,
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$Directory,
        [string]$Arguments
    )

    if ($script:DryRun) { throw 'Dry run: nothing is started.' }
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        throw "File not found: $FilePath"
    }

    $windowStyle = Get-TaskWindowStyle -Task $Task

    switch ($Task.type) {
        "reg" {
            # Quote the path: Windows PowerShell 5.1 does NOT add quotes, so paths with spaces would break.
            return Start-Process -FilePath "regedit.exe" -ArgumentList @("/s", "`"$FilePath`"") -PassThru -WindowStyle $windowStyle
        }
        "exe" {
            if ($Arguments) {
                return Start-Process -FilePath $FilePath -WorkingDirectory $Directory -ArgumentList $Arguments -PassThru -WindowStyle $windowStyle
            }
            $startParams = @{
                FilePath         = $FilePath
                WorkingDirectory = $Directory
                PassThru         = $true
                WindowStyle      = $windowStyle
            }
            if (-not (Test-IsAdministrator)) { $startParams['Verb'] = 'RunAs' }
            return Start-Process @startParams
        }
        "msi" {
            $msiArgs = "/i `"$FilePath`""
            if ($Arguments) { $msiArgs += " $Arguments" }
            # Never let an MSI reboot the PC in the middle of a run (exit 1641) unless the config asks for it.
            if ($msiArgs -notmatch '(?i)/(norestart|forcerestart|promptrestart)') { $msiArgs += ' /norestart' }
            # Verbose MSI log per package (the ISO is read-only, so logs go to TEMP). Makes 1603 etc. diagnosable.
            if ($msiArgs -notmatch '(?i)\s/l[\*\w!+]*(\s|$)') {
                $msiLog = Get-PackageLogPath -Task $Task
                if ($msiLog) { $msiArgs += " /L*v `"$msiLog`"" }
            }
            return Start-Process -FilePath "msiexec.exe" -ArgumentList $msiArgs -PassThru -WindowStyle $windowStyle
        }
        "bat" {
            $argList = if ($Arguments) { @('/c', "`"$FilePath`" $Arguments") } else { @('/c', "`"$FilePath`"") }
            return Start-Process -FilePath "cmd.exe" -ArgumentList $argList -WorkingDirectory $Directory -PassThru -WindowStyle $windowStyle
        }
        "cmd" {
            return Start-Process -FilePath $FilePath -WorkingDirectory $Directory -PassThru -WindowStyle $windowStyle
        }
        default {
            $startParams = @{
                FilePath         = $FilePath
                WorkingDirectory = $Directory
                PassThru         = $true
                WindowStyle      = $windowStyle
            }
            if ($Arguments) { $startParams['ArgumentList'] = $Arguments }
            return Start-Process @startParams
        }
    }
}

# ---------------------------------------------------------------- UI (XAML)
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Application Installer" Width="1060" Height="740" MinWidth="880" MinHeight="600"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" SnapsToDevicePixels="True"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13"
        Background="{DynamicResource Bg}" Foreground="{DynamicResource Text}">
  <Window.Resources>
    <SolidColorBrush x:Key="Bg" Color="#16181D"/>
    <SolidColorBrush x:Key="Surface" Color="#1E2128"/>
    <SolidColorBrush x:Key="SurfaceAlt" Color="#272B34"/>
    <SolidColorBrush x:Key="Border" Color="#2F343F"/>
    <SolidColorBrush x:Key="Text" Color="#E8EAEE"/>
    <SolidColorBrush x:Key="TextMuted" Color="#8D95A3"/>
    <SolidColorBrush x:Key="Accent" Color="#2DD4BF"/>
    <SolidColorBrush x:Key="AccentSoft" Color="#222DD4BF"/>
    <SolidColorBrush x:Key="AccentText" Color="#06201C"/>
    <SolidColorBrush x:Key="Ok" Color="#3FB950"/>
    <SolidColorBrush x:Key="Warn" Color="#D29922"/>
    <SolidColorBrush x:Key="Err" Color="#F85149"/>

    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>

    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Grid Background="Transparent">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.Thumb>
                  <Thumb>
                    <Thumb.Template>
                      <ControlTemplate TargetType="Thumb">
                        <Border CornerRadius="4" Background="{DynamicResource TextMuted}" Opacity="0.4" Margin="2,0"/>
                      </ControlTemplate>
                    </Thumb.Template>
                  </Thumb>
                </Track.Thumb>
              </Track>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border CornerRadius="3" Background="{DynamicResource SurfaceAlt}"/>
              <Border x:Name="PART_Track">
                <Border x:Name="PART_Indicator" HorizontalAlignment="Left" CornerRadius="3" Background="{DynamicResource Accent}"/>
              </Border>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource AccentText}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="9" Background="{DynamicResource Accent}" BorderBrush="Transparent" BorderThickness="3" Padding="23,8">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.75"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Text}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="6" Background="Transparent" BorderBrush="Transparent" BorderThickness="2" Padding="8,3">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="{DynamicResource SurfaceAlt}"/>
                <Setter Property="Foreground" Value="{DynamicResource Text}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter Property="Foreground" Value="{DynamicResource Text}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="6" Background="Transparent" BorderBrush="Transparent" BorderThickness="2" Padding="14,4">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="{DynamicResource Text}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="{DynamicResource Text}"/>
                <Setter Property="Foreground" Value="{DynamicResource Bg}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="TabItemStyle" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="0,0,26,0"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="Ring" CornerRadius="6" BorderBrush="Transparent" BorderThickness="2" Padding="4,2,4,0">
              <Border x:Name="U" BorderBrush="Transparent" BorderThickness="0,0,0,3" Padding="0,5,0,7">
                <ContentPresenter VerticalAlignment="Center"/>
              </Border>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="{DynamicResource Text}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="U" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter Property="Foreground" Value="{DynamicResource Text}"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,0,2"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="8" Background="Transparent" BorderBrush="Transparent" BorderThickness="2" Padding="10,8">
              <StackPanel Orientation="Horizontal">
                <TextBlock x:Name="I" FontFamily="{StaticResource Icons}" FontSize="16" Text="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" VerticalAlignment="Center" Width="26"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="{DynamicResource Text}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="{DynamicResource SurfaceAlt}"/>
                <Setter Property="Foreground" Value="{DynamicResource Text}"/>
                <Setter TargetName="I" Property="Foreground" Value="{DynamicResource Accent}"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Ring" CornerRadius="6" BorderBrush="Transparent" BorderThickness="2" Padding="4,2" Background="Transparent">
              <StackPanel Orientation="Horizontal">
                <Border x:Name="Track" Width="34" Height="20" CornerRadius="10"
                        Background="{DynamicResource SurfaceAlt}" BorderBrush="{DynamicResource Border}" BorderThickness="1" VerticalAlignment="Center">
                  <Ellipse x:Name="Knob" Width="12" Height="12" Fill="{DynamicResource TextMuted}" HorizontalAlignment="Left" Margin="3,0,0,0"/>
                </Border>
                <ContentPresenter Margin="12,0,0,0" VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource Accent}"/>
                <Setter TargetName="Track" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter TargetName="Knob" Property="Fill" Value="{DynamicResource AccentText}"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Ring" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="RowToggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="Height" Value="48"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Row" Background="{TemplateBinding Background}" BorderBrush="{DynamicResource Border}" BorderThickness="0,0,0,1">
              <Border x:Name="Ring" CornerRadius="7" BorderBrush="Transparent" BorderThickness="2" Margin="3,2" Padding="14,0,14,0">
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="*"/>
                  </Grid.ColumnDefinitions>
                  <Border x:Name="Track" Width="34" Height="20" CornerRadius="10"
                          Background="{DynamicResource SurfaceAlt}" BorderBrush="{DynamicResource Border}" BorderThickness="1" VerticalAlignment="Center">
                    <Ellipse x:Name="Knob" Width="12" Height="12" Fill="{DynamicResource TextMuted}" HorizontalAlignment="Left" Margin="3,0,0,0"/>
                  </Border>
                  <ContentPresenter Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center" HorizontalAlignment="Stretch"/>
                </Grid>
              </Border>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="{DynamicResource Accent}"/>
                <Setter TargetName="Track" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter TargetName="Knob" Property="Fill" Value="{DynamicResource AccentText}"/>
                <Setter TargetName="Knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="Knob" Property="Margin" Value="0,0,3,0"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Ring" Property="Background" Value="{DynamicResource SurfaceAlt}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="Ring" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter TargetName="Ring" Property="Background" Value="{DynamicResource SurfaceAlt}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <DataTrigger Binding="{Binding Kind}" Value="Running">
          <Setter Property="Background" Value="{DynamicResource AccentSoft}"/>
        </DataTrigger>
      </Style.Triggers>
    </Style>

    <DataTemplate x:Key="RowContent">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="64"/>
          <ColumnDefinition Width="150"/>
        </Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="{Binding Name}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
          <TextBlock Text="file missing" FontSize="11" Margin="10,1,0,0" VerticalAlignment="Center" Foreground="{DynamicResource Warn}">
            <TextBlock.Style>
              <Style TargetType="TextBlock">
                <Setter Property="Visibility" Value="Collapsed"/>
                <Style.Triggers>
                  <DataTrigger Binding="{Binding Missing}" Value="True"><Setter Property="Visibility" Value="Visible"/></DataTrigger>
                </Style.Triggers>
              </Style>
            </TextBlock.Style>
          </TextBlock>
        </StackPanel>
        <Border Grid.Column="1" HorizontalAlignment="Left" VerticalAlignment="Center" CornerRadius="4" Background="{DynamicResource SurfaceAlt}" Padding="6,2">
          <TextBlock Text="{Binding Type}" FontSize="10.5" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}"/>
        </Border>
        <StackPanel Grid.Column="2" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <Grid Width="14" Height="14" Margin="0,0,8,0" VerticalAlignment="Center">
            <Grid.Style>
              <Style TargetType="Grid">
                <Setter Property="Visibility" Value="Collapsed"/>
                <Style.Triggers>
                  <DataTrigger Binding="{Binding Kind}" Value="Running"><Setter Property="Visibility" Value="Visible"/></DataTrigger>
                </Style.Triggers>
              </Style>
            </Grid.Style>
            <!-- Animated through StrokeDashOffset (a plain double). A RotateTransform declared inside a template gets frozen
                 and throws "Cannot animate ... on an immutable object instance" when the list becomes visible. -->
            <Ellipse Stroke="{DynamicResource Accent}" StrokeThickness="2" StrokeDashArray="6 16" StrokeDashCap="Round">
              <Ellipse.Style>
                <Style TargetType="Ellipse">
                  <Style.Triggers>
                    <DataTrigger Binding="{Binding Kind}" Value="Running">
                      <DataTrigger.EnterActions>
                        <BeginStoryboard x:Name="SpinSb">
                          <Storyboard>
                            <DoubleAnimation Storyboard.TargetProperty="StrokeDashOffset" From="0" To="-22" Duration="0:0:0.9" RepeatBehavior="Forever"/>
                          </Storyboard>
                        </BeginStoryboard>
                      </DataTrigger.EnterActions>
                      <DataTrigger.ExitActions>
                        <StopStoryboard BeginStoryboardName="SpinSb"/>
                      </DataTrigger.ExitActions>
                    </DataTrigger>
                  </Style.Triggers>
                </Style>
              </Ellipse.Style>
            </Ellipse>
          </Grid>
          <TextBlock Text="{Binding Status}" FontSize="12" VerticalAlignment="Center">
            <TextBlock.Style>
              <Style TargetType="TextBlock">
                <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
                <Style.Triggers>
                  <DataTrigger Binding="{Binding Kind}" Value="Running"><Setter Property="Foreground" Value="{DynamicResource Accent}"/><Setter Property="FontWeight" Value="SemiBold"/></DataTrigger>
                  <DataTrigger Binding="{Binding Kind}" Value="Ok"><Setter Property="Foreground" Value="{DynamicResource Ok}"/></DataTrigger>
                  <DataTrigger Binding="{Binding Kind}" Value="Warn"><Setter Property="Foreground" Value="{DynamicResource Warn}"/></DataTrigger>
                  <DataTrigger Binding="{Binding Kind}" Value="Err"><Setter Property="Foreground" Value="{DynamicResource Err}"/></DataTrigger>
                </Style.Triggers>
              </Style>
            </TextBlock.Style>
          </TextBlock>
        </StackPanel>
      </Grid>
    </DataTemplate>

    <DataTemplate x:Key="TaskRow">
      <CheckBox Style="{StaticResource RowToggle}" IsChecked="{Binding Selected, Mode=TwoWay}" Content="{Binding}" ContentTemplate="{StaticResource RowContent}"/>
    </DataTemplate>

    <DataTemplate x:Key="LogRow">
      <Grid Margin="0,2">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="64"/>
          <ColumnDefinition Width="58"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <TextBlock Text="{Binding Time}" Foreground="{DynamicResource TextMuted}" FontFamily="Cascadia Mono, Consolas" FontSize="12"/>
        <TextBlock Grid.Column="1" Text="{Binding Level}" FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold">
          <TextBlock.Style>
            <Style TargetType="TextBlock">
              <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
              <Style.Triggers>
                <DataTrigger Binding="{Binding Level}" Value="RUN"><Setter Property="Foreground" Value="{DynamicResource Accent}"/></DataTrigger>
                <DataTrigger Binding="{Binding Level}" Value="OK"><Setter Property="Foreground" Value="{DynamicResource Ok}"/></DataTrigger>
                <DataTrigger Binding="{Binding Level}" Value="WARN"><Setter Property="Foreground" Value="{DynamicResource Warn}"/></DataTrigger>
                <DataTrigger Binding="{Binding Level}" Value="ERROR"><Setter Property="Foreground" Value="{DynamicResource Err}"/></DataTrigger>
              </Style.Triggers>
            </Style>
          </TextBlock.Style>
        </TextBlock>
        <TextBlock Grid.Column="2" Text="{Binding Message}" TextWrapping="Wrap" FontFamily="Cascadia Mono, Consolas" FontSize="12"/>
      </Grid>
    </DataTemplate>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="212"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <Rectangle x:Name="BackdropTint" Grid.ColumnSpan="2" IsHitTestVisible="False" Opacity="0.32"/>
    <Image x:Name="Backdrop" Grid.ColumnSpan="2" Stretch="UniformToFill" IsHitTestVisible="False"/>

    <!-- Navigation rail -->
    <Border Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="0,0,1,0">
      <DockPanel Margin="14,22,14,16" LastChildFill="False">
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,0,0,26">
          <Image x:Name="Logo" Width="36" Height="36" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="App Installer" FontSize="16" FontWeight="SemiBold"/>
            <TextBlock Text="version 2.3" FontSize="11.5" Foreground="{DynamicResource TextMuted}" Margin="0,2,0,0"/>
          </StackPanel>
        </StackPanel>
        <StackPanel DockPanel.Dock="Top">
          <RadioButton x:Name="NavInstall" Style="{StaticResource Nav}" Tag="&#xE896;" Content="Install" GroupName="nav" IsChecked="True"/>
          <RadioButton x:Name="NavLog"     Style="{StaticResource Nav}" Tag="&#xE8FD;" Content="Log" GroupName="nav"/>
          <RadioButton x:Name="NavAbout" Style="{StaticResource Nav}" Tag="&#xE946;" Content="About" GroupName="nav"/>
        </StackPanel>
        <Button x:Name="ThemeBtn" DockPanel.Dock="Bottom" Style="{StaticResource Ghost}">
          <StackPanel Orientation="Horizontal" Margin="2,4">
            <TextBlock x:Name="ThemeIcon" FontFamily="{StaticResource Icons}" FontSize="15" Text="&#xE706;" Width="26" VerticalAlignment="Center"/>
            <TextBlock x:Name="ThemeText" Text="Light theme" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
      </DockPanel>
    </Border>

    <Grid Grid.Column="1" Margin="34,26,34,22">

      <!-- INSTALL -->
      <Grid x:Name="PageInstall">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <StackPanel Grid.Row="0" Margin="0,0,0,16">
          <TextBlock Text="Install on this PC" FontSize="26" FontWeight="SemiBold"/>
          <TextBlock x:Name="SubTitle" Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
        </StackPanel>

        <DockPanel Grid.Row="1" Margin="0,0,0,10">
          <TextBlock x:Name="CountdownText" DockPanel.Dock="Right" Margin="16,0,0,0" VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}"/>
          <Border HorizontalAlignment="Left" CornerRadius="8" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="3">
            <ScrollViewer x:Name="PresetScroll" VerticalScrollBarVisibility="Disabled" HorizontalScrollBarVisibility="Hidden" Focusable="False">
              <StackPanel x:Name="PresetBar" Orientation="Horizontal"/>
            </ScrollViewer>
          </Border>
        </DockPanel>

        <DockPanel Grid.Row="2" Margin="0,0,0,10">
          <Button x:Name="TabNone" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="None"/>
          <Button x:Name="TabAll"  DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="All"/>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="TabSeq" Style="{StaticResource TabItemStyle}" GroupName="listtab" IsChecked="True"/>
            <RadioButton x:Name="TabPar" Style="{StaticResource TabItemStyle}" GroupName="listtab"/>
            <TextBlock x:Name="TabHint" Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center" Margin="6,0,0,2"/>
          </StackPanel>
        </DockPanel>

        <ScrollViewer x:Name="ListScroll" Grid.Row="3" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
          <StackPanel x:Name="ListHost" Margin="0,0,6,0">
            <Border x:Name="SeqCard" CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True">
              <ItemsControl x:Name="SeqList" ItemTemplate="{StaticResource TaskRow}" Focusable="False"/>
            </Border>
            <Border x:Name="ParCard" CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True" Visibility="Collapsed">
              <ItemsControl x:Name="ParList" ItemTemplate="{StaticResource TaskRow}" Focusable="False"/>
            </Border>
          </StackPanel>
        </ScrollViewer>

        <Grid Grid.Row="4" Margin="0,18,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel VerticalAlignment="Center" Margin="0,0,28,0">
            <TextBlock x:Name="StatusText" Text="Ready" Margin="0,0,0,8" TextTrimming="CharacterEllipsis"/>
            <ProgressBar x:Name="Progress" Minimum="0" Maximum="100" Value="0"/>
          </StackPanel>
          <Button x:Name="InstallBtn" Grid.Column="1" Style="{StaticResource Primary}" Content="Install"/>
        </Grid>
      </Grid>

      <!-- LOG -->
      <Grid x:Name="PageLog" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <DockPanel Margin="0,0,0,16">
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Top">
            <Button x:Name="CheckFiles" Style="{StaticResource Ghost}" Content="Check files"/>
            <Button x:Name="ClearLog" Style="{StaticResource Ghost}" Content="Clear"/>
          </StackPanel>
          <StackPanel>
            <TextBlock Text="Log" FontSize="26" FontWeight="SemiBold"/>
            <TextBlock x:Name="LogHint" Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
          </StackPanel>
        </DockPanel>
        <Border Grid.Row="1" CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True">
          <ScrollViewer x:Name="LogScroll" VerticalScrollBarVisibility="Auto" Padding="18,14">
            <ItemsControl x:Name="LogList" ItemTemplate="{StaticResource LogRow}" Focusable="False"/>
          </ScrollViewer>
        </Border>
      </Grid>
      <StackPanel x:Name="PageAbout" Visibility="Collapsed">
        <TextBlock Text="About" FontSize="26" FontWeight="SemiBold"/>
        <TextBlock Text="Application Installer" FontSize="20" FontWeight="SemiBold" Margin="0,22,0,8"/>
        <TextBlock Text="Version 2.3.5g" Foreground="{DynamicResource TextMuted}" Margin="0,0,0,4"/>
        <TextBlock Text="Created by moein" Foreground="{DynamicResource TextMuted}"/>
        <TextBlock TextWrapping="Wrap" MaxWidth="520" HorizontalAlignment="Left" Margin="0,18,0,12"
                   Text="Prepare a list of local Windows installers once and reuse it on multiple PCs. The editor manages packages and presets. The launcher runs the selected tasks in order or in parallel and records their results."/>
        <TextBlock Text="Licensed under the GNU General Public License, version 3 (GPL-3.0-only)." TextWrapping="Wrap"/>
        <TextBlock Margin="0,14,0,0"><Hyperlink x:Name="RepoLink" Foreground="{DynamicResource Accent}" NavigateUri="https://github.com/moein8668-git/Application-Installer">View the project on GitHub</Hyperlink></TextBlock>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

try {
    $win = [Windows.Markup.XamlReader]::Parse($xaml)
} catch {
    Show-FatalMessage "Failed to build the window: $($_.Exception.Message)"
    exit
}
$script:win = $win
function Get-El($n) { $win.FindName($n) }

# Embedded window icon and navigation logo
function ConvertFrom-EmbeddedImage([string]$Base64) {
    $stream = [IO.MemoryStream]::new([Convert]::FromBase64String($Base64))
    try {
        $decoder = [Windows.Media.Imaging.BitmapDecoder]::Create($stream, 'None', 'OnLoad')
        $frame = $decoder.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
        $frame.Freeze()
        return $frame
    } finally { $stream.Dispose() }
}
$win.Icon = ConvertFrom-EmbeddedImage @'
AAABAAEAgIAAAAEACACYTAAAFgAAACgAAACAAAAAAAEAAAEACAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAA8MioAOzEpAD81LQA5
LycANSsjADEnIABLQjsAWlFKAGdgWAB9dm8AurWvAOfk3wDr6eQA8O7pANbTzgD29O8A6ufiAI+KggApHxgAn5qTAP///wAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAABAQEBAQEBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBAQEBAQEBAQEBAQEB
AQEBAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAAQEBAQEAAQAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQEBAQEB
AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEB
AQEBAQEBAQEAAAEBAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQMBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQAAAAEBAQEBAQAAAAAA
AAAAAAAAAAAAAQEBAAAAAAAAAAAAAAEBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAEBAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwEDAwMDAQEBAQEBAQEBAwMDAwEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAB
AQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQMDAwMDAwMDAwMDAwMDAwMD
AwMDAwMDAwMDAwEBAQEBAQEBAQEDAwMDAwMBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAABAQEBAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAQEBAQEBAQEBAwMD
AwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAADAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMBAQEBAQEBAQMDAwMDAwMDAwEBAQAAAAAAAAAAAAAAAAEB
AAAAAAAAAAEAAQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwMDAwMDAwMDAwMD
AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAQABAQEAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMD
AwMDAwMDAwMDAwMDAwMDAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAEBAAEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAADAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAQEBAAAA
AAAAAAAAAAAAAAAAAAAAAQAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwMDAwMD
AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMEAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMD
AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADBAQEBAQEBAQEBAQEAwQDBAQEBAMEAwQDBAMEAwQDBAMEAwMDAwMDAwMDAwMDAwMDAwMD
AwMDAQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AwQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAwMDAwMDAwMDAwMBAQEBAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMEBAQEBAQEBAQEBAQEBAQEBAQEBAQE
BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAwMDAwMDAwMDAwMBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE
BAQEAwMDAwMDAwMDAwEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAwQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAwMDAwMDAwMDAQEBAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEBQQEBAQEBAQEBAQEBAQE
BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAUEBAQEBAQEBAQEAwMDAwMDAwMBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADBQQEBAQEBAQFBAQFBQUFBQUFBQQEBAQEBAQEBAQEBAQEBAQEBAQE
BQUEBAQEBAQEBAQEBAMEAwMDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAABAUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUEBAQEBAQEBAQDAwMDAwMD
AwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQFBQUFBQUFBQUF
BQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBAQEBAQEAwQDAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUF
BQUFBQUFBQUFBQUFBQUFBQUFBAQEBAQEBAMDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAABAUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUSBQUFBQUFBQUFBAQE
BAQEAwMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgMFEhIS
EhISEhISEhISEhISEhISEhISEhISEhISEhISEhISEhISEhISEhIFBQUFBQUFBQUFBQUEBAQEBAQDAwMDAwMDAQEAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgASEgUGBgYGBgYGBgYGBgYGBgYGBgYGBgYGBgYG
BgYGBgYGBgYGBgYGBgYGAgUSEgUFBQUFBQUFBQUEBAQEBAMDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBQgTDgsQEBAQCxAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAsQEBALDhMHEhIF
BQUFBQUFBQQEBAQEAwMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
BQgKDw8NDBAQEBAQEBAQEBAQEAwQEBAQEAwMEBAQEBAMEBAQEBAQEBAQEBAQEBANDw0KBhIFBQUFBQUFBAQEBAQDAwMDAwMDAQEA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAUJDQ8LCxAQEBAQEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBAQEAsQEBAQEAsLEA8MCBIFBQUFBQUFBAQEBAMDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIFCQ8QCxAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAsMDRAQ
EBALDQwLCxANCBIFBQUFBQUEBAQDBAMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAACBAgNCxAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDxAODRAQEA0OEA8QCwwQBhIFBQUFBQQEBAQE
AwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMCDg0LEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAsTBwAKDwsPCgMHEwsQCw8KEgUFBQUFBAQEAwQDAwMDAwMBAQAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBQkPCxAQEBAQEBAQDA0MDQwMDQwNDA0MDQwNDA0MDQwNDA0MDQwQ
EBANDgMEBAYODQ4GBAQADgwQCwwGEgUFBQUEBAQEBAMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAIFCg0LEBAQEBAQEA0ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODg4ODgsNEBALBgMCAwYHBgMCBAYLEBANDxES
BQUFBQQEBAMEAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQIODBAQEBAQ
EAsNCgICAgICAgICAgICAgICAgICAgICAgICBgMHCw4LDwsGBAAABAUDAAEEBgsPCwoMChIFBQUFBAQEBAQDAwMDAwMBAQAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBwsQEBAQEBAQCw8REgUSEhISEhISEhISEhISEhIS
EhISEhISEg4TBQcRCAMAAQEAAAABAQAEBwkHEgkLBQUFBQUEBAQDBAMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQDAsTERERERERERERERERERERERERERERERETDgMDBBIFAAEBAQAAAAEB
AQAEEgQABBMGEgUFBQQEBAQEAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAC
BAcMEBAQEBAQEBAQDA8PDw8PDw8PDw8PDw8PDw8PDw8PDw8PDw8KBAMCAgABAQAABAUEAAABAQACAgMBEwISBQUFBAQEAwQDAwMD
AwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQCwsLCwsLCwsL
CwsLCwsLCwsLCwsLCwsLCw8TAwABAQEAAwQGBwYFAwEBAQEABBMLBAUFBQUEBAQEBAMDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDA8IBQIB
AAMCCgsMCwoCBAABAAQHDwsEEgUFBAQEBAMEAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEA0LCgYEAAEAAAoPEBAQDwoDAAEBAwITDg4IEgQF
BAQEBAQDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAMEQIEAwEBAAUJDwsQEBALDwkFAAEBAQUDCQsDBQQEBAQDBAMDAwMDAwEBAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ
EAwHBQIAAQECEhMPCxAQEAsPExICAQEBAgQGDgISBAQEBAQEAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAACBAcQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDQcSAwABAQISEw8LEBAQCw8REgIB
AQEDEgYOAAUEBAQEBAQDAwMDAwMBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQ
EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAMCggGAwABAAUIDwsLEAsLDwgEAAEAAwIICgoFBQUEBAQEBAMDAwMDAwEB
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBANDwsHBQABAAUTDw0NDQ8TBQABAAQGDg0RAAUEBQQEBAMEAwMDAwMDAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDRAQEBAQEAsQDQcFAAEBAwQJ
Cg4KCQQDAQEABAYQDhISBQUFBAQEBAQDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAIEBwwQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAwODRAQEBAQEA0JBQIBAQEBAAUEAgQFAAEBAQECBQgOAAUFBQUEBAQE
BAMDAwMDAwEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBAPEQUTDwsQEAsPChICAgAAAQEAAgEDAAIBAQEAAAICEhEGEgUFBQQEBAQEAwMDAwMDAQEBAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDxEFAQURDwsQEAwO
BgUFBQUDAAEBAQEBAQEAAwUEBQUCCgISBQUFBAQEBAQDAwMDAwMBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEA8RBQIAABIRDwsQCw8KBgkKEwABAAEAAgABAQADEQoRBhML
BBIFBQUEBAQEBAQDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBAPERIAAAEBAAURDwsQEAwQDQ8NBgQAAgUFBQAABAYNDw8MDQ4DEgUFBQQEBAQEBAMDAwMDAQEAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBALDxEFAgAA
AAEAAAURDwsQEBALEA4GAwIECBEJBAIDBg4QCxAMDgESBQUFBAQEBAQEAwMDAwMBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQEBAQEBAQCw8RBQIAAAABAQEAAAURDwsQEBAMDgIFEggNDw0I
EgUCDgwQEA0OAQUFBQUEBAQEBAQDAwMDAwEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AgQHDBAQEBAQEBAQEBAQEBAQEBAQEAsPEQUCAAAAAAEBAQEAAAURDxAQEBAMDgkHDg0LDA4ICQoMEBAQDQ4BBQUFBQQEBAQEAwMD
AwMDAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAL
DxEFAgAAAAAAAQEBAQEAAAURDwsQEBANDwwMCxAQDA0PDRAQEBANDgEFBQUFBAQEBAQEAwMDAwMBAQEAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQEBAQCw8REgIAAAAAAAEBAQEBAAEAAgURDwsQ
EAsLEBAQEBAQEAsLEBAQEAwOAQUFBQUEBAQEBAQDAwMDAwEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEAsPEQUAAAAAAAAAAQEBAQEAAQAAABIRDxAQEBAQEBAQEBAQEBAQEBAQDQ4BBQUF
BQQEBAQEBAMDAwMDAQEAAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQ
EBAQEBAQDxEFAgIAAgAAAAABAQEBAQEAAgAAAgUTDwsQEBAQEBAQEBAQEBAQEBAMDgEFBQUFBAQEBAQDAwMDAwMBAQEBAQAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQEA0REgQEBAUFBAIAAAEBAQEB
AgQFBQUEBBIRDQsQEBAQEBAQEBAQEBAQEA0OAQUFBQUEBAQEAwQDAwMDAwEBAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQDAoKCgoKCgoRBAAAAAEBAQAEEQoKCgoKCgoNEBAQEBAQEBAQEBAQ
EBAQDQ4BBQUFBQQEBAQEBAMDAwMDAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcM
EBAQEBAQEBAQEBAQEBAQDQ8NDQ0NDwoFAgAAAQEBAAUKDw0NDQ0PDRAQEBAQEBAQEBAQEBAQEBANDgEFBQUFBAQEBAQEAwMDAwMB
AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQEBALCwsLCwsN
CgUCAAAAAAACBQoNCwsLCwsQEBAQEBAQEBAQEBAQEBAQEA0OAQUFBQUEBAQEBAQDAwMDAwMAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQEBAQCw8KBAIAAAAAAAIFCg8LEBAQEBAQEBAQ
EBAQEBAQEBAQEBAQDQ4BBQUFBQQEBAQEBAMDAwMDAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBALDwoEAgAAAAAAAAUKDQsQEBAQEBAQEBAQEBAQEBAQEBAQEBANDgEFBQUFBAQE
BAQEAwMDAwEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQEBAQEBAQEBAQ
EBAQEBAQEAsPCgQCAAAAAAAABQoPCxAQEBAQEBAQEBAQEBAQEBAQEBAQEA0OAQUFBQUEBAQEBAQEAwMBAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQEBAQCw8KBAIAAAAAAAAFCg8L
EBAQEBAQEBAQEBAQEBAQEBAQEBAQDQ4BBQUFBQQEBAQEBAMDAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBALDwoEAgAAAAABAAUKDwsQEBAQEBAQEBAQEBAQEBAQEBAQEBAN
DgEFBQUFBAQEBAMEAwEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIEBwwQEBAQ
EBAQEBAQEBAQEBAQEBAQEAsPCgQCAAAAAAEABQoPCxAQEBAQEBAQEBAQEBAQEBAQEBAQEA0OAQUFBQUEBAQEBAQBAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQEBAQCw8KBAIA
AAAAAQAFCg8LEBAQEBAQEBAQEBAQEBAQEBAQEBAQDQ4BBQUFBQQEBAQEAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcMEBAQEBAQEBAQEBAQEBAQEBAQEBALDwoFAgAAAAEBAAUKDwsQEBAQEBAQEBAQEBAQ
EBAQEBAQEBANDgEFBQUFBAQEBAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAIEBwwQEBAQEBAQEBAQEBAQEBAQEBAQEAsPCgQCAAICAgACBQoPCxAQEBAQEBAQEBAQEBAQEBAQEBAQEA0OAQUFBQUEBAQDAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQEBAQEBAQEBAQ
EBAQCw8KBQMEBQUEBAMSCg8LEBAQEBAQEBAQEBAQEBAQEBAQEBAQDQ4BBQUFBAQEAwAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBAcQEBAQEBAQEBAQEBAQEBAQEBAQEBAQDAsKCgoKCgoKCgoODBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBANDgESBQUEBAMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAIEBxAQEBAQEBAQEBAQEBAQEBAQEBAQEAsNCgIGBgYGBgYGAgoNCxAQEBAQEBAQEBAQEBAQEBAQEBAQEAwOABIF
BQQDAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgQHDBAQEBAQEBAQ
EBAQEBAQEBAQEBAQEAwOExMTExMTExMTDg0QEBAQEBAQEBAQEBAQEBAQEBAQEBAQDQ4CBQUFAwAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAEAAAABAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAcLEBAQEBAQEBAQEBAQEBAQEBAQEBAQDQ4JERERERER
EQkODRAQEBAQEBAQEBAQEBAQEBAQEBAQEBAMDgMFBQMAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAEBAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAg4MEBAQEBAQEBAQEBAQEBAQEBAQEAsPChISEhISEhISEgoPCxAQEBAQEBAQEBAQEBAQEBAQ
EBAQCw0KEgUDAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAABAQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAIF
Cg0LEBAQEBAQEBAQEBAQEBAQEBAQEAwQDg4ODg4ODg4OCwwQEBAQEBAQEBAQEBAQEBAQEBAQEBALDxESAQAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAQEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgUJDwsQEBAQEBAQEBAQEBAQEBAQEBAQ
EAwNDQ0NDQ0NDQ0MEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBANBxICAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AQEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwIODRAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBALDwoFAgEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAACBQkPCxAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQCwwMBwQCAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACBREPCwsQEBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEAsQDQkFAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABREPDQsLEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ
EBAQEBAQEBAQEBAQEBAQEAsLDQwJBQIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAABQkODw0MEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAMDQ8OCAUC
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAC
BQIJCgsMDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDQ0NDA4KCQAEAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAEBAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAwUEBgcICAgICAgICAgICAgICAgI
CAgICAgICAgICAgICAgICAgICAgICAgHBgUFAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAQEA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAgADBAQFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBAQE
BAQDAgIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAACAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAABAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAABAQEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAQAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==
'@
$logo = Get-El 'Logo'
$logo.Source = ConvertFrom-EmbeddedImage @'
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
'@
$logo.Visibility = 'Visible'

# ---------------------------------------------------------------- themes
$themes = @{
    Dark = @{
        Bg='#16181D'; Surface='#1E2128'; SurfaceAlt='#272B34'; Border='#2F343F'; Text='#E8EAEE'; TextMuted='#8D95A3'
        Accent='#2DD4BF'; AccentSoft='#222DD4BF'; AccentText='#06201C'; Ok='#3FB950'; Warn='#D29922'; Err='#F85149'
    }
    Light = @{
        Bg='#F3F4F6'; Surface='#FFFFFF'; SurfaceAlt='#EEF0F3'; Border='#DCE0E6'; Text='#14181F'; TextMuted='#5B6574'
        Accent='#0F766E'; AccentSoft='#1A0F766E'; AccentText='#FFFFFF'; Ok='#1A7F37'; Warn='#9A6700'; Err='#CF222E'
    }
}
$script:Theme = 'Dark'
$conv = New-Object Windows.Media.BrushConverter

function Set-DwmDark([bool]$dark) {
    try {
        $hwnd = (New-Object Windows.Interop.WindowInteropHelper($win)).Handle
        if ($hwnd -eq [IntPtr]::Zero) { return }
        $v = if ($dark) { 1 } else { 0 }
        [void][Dwm]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4)   # dark title bar (Win10 2004+ / Win11)
    } catch { }
}

Add-Type -AssemblyName System.Drawing
# Return a portable path beneath the launcher, or null for invalid input.
function Resolve-MediaFile([string]$Root, [string]$RelativePath, [switch]$Background) {
    if ([string]::IsNullOrWhiteSpace($RelativePath) -or [IO.Path]::IsPathRooted($RelativePath)) { return }
    $parts = $RelativePath -split '[\\/]'
    if ($Background -and ($parts.Count -ne 1 -or [IO.Path]::GetExtension($RelativePath) -notin '.png','.jpg','.jpeg','.bmp')) { return }
    $path = $Root
    foreach ($part in $parts) {
        if (!$part -or $part.TrimEnd(' ','.') -ne $part -or $part.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
        $path = [IO.Path]::Combine($path,$part)
        if (([IO.File]::Exists($path) -or [IO.Directory]::Exists($path)) -and
            ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) { return }
    }
    return $path
}

# Shared WPF appearance. Keep images in memory so the source file can be replaced.
function Get-BackgroundBitmap([string]$file) {
    $file = Resolve-MediaFile $PSScriptRoot $file -Background
    if (!$file) { throw 'Choose a PNG, JPEG or BMP file next to the launcher.' }
    $stream = [IO.File]::OpenRead($file)
    try {
        $image = New-Object Windows.Media.Imaging.BitmapImage
        $image.BeginInit()
        $image.CacheOption = 'OnLoad'
        $image.DecodePixelWidth = 1600
        $image.StreamSource = $stream
        $image.EndInit()
        $image.Freeze()
        return $image
    } finally { $stream.Dispose() }
}

function Get-ImageAccent($image) {
    $transform = New-Object Windows.Media.ScaleTransform (32.0 / $image.PixelWidth), (32.0 / $image.PixelHeight)
    $small = [Windows.Media.Imaging.TransformedBitmap]::new($image, $transform)
    $sample = [Windows.Media.Imaging.FormatConvertedBitmap]::new($small, [Windows.Media.PixelFormats]::Bgra32, $null, 0)
    $stride = 4 * $sample.PixelWidth
    $bytes = New-Object byte[] ($stride * $sample.PixelHeight)
    $sample.CopyPixels($bytes, $stride, 0)
    # Group similar hues; favor frequently occurring, vivid, opaque colors.
    $bins = @{}
    for ($i = 0; $i -lt $bytes.Length; $i += 4) {
        if ($bytes[$i+3] -lt 128) { continue }
        $c = [Drawing.Color]::FromArgb($bytes[$i+2], $bytes[$i+1], $bytes[$i])
        $bin = [int][Math]::Floor($c.GetHue() / 30)
        if (-not $bins.ContainsKey($bin)) { $bins[$bin] = @{W=0.0; R=0.0; G=0.0; B=0.0} }
        $b = $bins[$bin]
        $weight = 0.05 + $c.GetSaturation()
        $b.W += $weight
        $b.R += $weight * $c.R
        $b.G += $weight * $c.G
        $b.B += $weight * $c.B
    }
    $best = $bins.Values | Sort-Object { $_.W } -Descending | Select-Object -First 1
    if ($best) { return [Windows.Media.Color]::FromRgb(($best.R/$best.W), ($best.G/$best.W), ($best.B/$best.W)) }
}

function Update-AppAppearance {
    $panel = Get-El 'Backdrop'
    $panel.Source = $null
    $panel.Opacity = 0.24
    $color = $null
    if ($script:Settings.backgroundColor -match '^#[0-9A-Fa-f]{6}$') {
        $color = [Windows.Media.ColorConverter]::ConvertFromString($script:Settings.backgroundColor)
        # Tint lightly so theme text remains readable even with a very bright or dark selection.
        (Get-El 'BackdropTint').Fill = [Windows.Media.SolidColorBrush]::new($color)
    } else { (Get-El 'BackdropTint').Fill = $null }
    $file = $script:Settings.backgroundImage
    if ($file) {
        try {
            if ($script:CachedImagePath -ne $file) {
                $script:CachedImage = Get-BackgroundBitmap $file
                $script:CachedAccent = Get-ImageAccent $script:CachedImage
                $script:CachedImagePath = $file
            }
            $panel.Source = $script:CachedImage
            if ($null -ne $script:CachedAccent) { $color = $script:CachedAccent }
        } catch { return }
    }
    if ($null -eq $color) { return }
    $dark = $script:Theme -eq 'Dark'
    $channels = foreach ($v in $color.R,$color.G,$color.B) {
        if ($dark) { [byte](120 + 0.53 * $v) } else { [byte](0.50 * $v) }
    }
    $accent = [Windows.Media.Color]::FromRgb($channels[0],$channels[1],$channels[2])
    $win.Resources['Accent'] = [Windows.Media.SolidColorBrush]::new($accent)
    $accent.A = 44
    $win.Resources['AccentSoft'] = [Windows.Media.SolidColorBrush]::new($accent)
    $win.Resources['AccentText'] = $conv.ConvertFromString($(if ($dark) { '#000000' } else { '#FFFFFF' }))
}
(Get-El 'RepoLink').add_Click({ Start-Process 'https://github.com/moein8668-git/Application-Installer' })

function Set-Theme([string]$name) {
    $script:Theme = $name
    foreach ($k in $themes[$name].Keys) {
        $win.Resources[$k] = $conv.ConvertFromString($themes[$name][$k])
    }
    $themeIcon = Get-El 'ThemeIcon'; $themeText = Get-El 'ThemeText'
    if ($name -eq 'Dark') { $themeIcon.Text = [string][char]0xE706; $themeText.Text = 'Light theme' }
    else                  { $themeIcon.Text = [string][char]0xE708; $themeText.Text = 'Dark theme' }
    Update-AppAppearance
    Set-DwmDark ($name -eq 'Dark')
}

# ---------------------------------------------------------------- task data (from config.json)
function Test-TaskFileExists($t) {
    if (-not $t.file) { return $false }
    return [IO.File]::Exists((Resolve-MediaFile $PSScriptRoot $t.file))
}
function New-TaskVm($t) {
    $vm = New-Object TaskVm
    $vm.Task = $t
    $vm.Id = Get-TaskKey $t
    $vm.Name = [string]$t.name
    $vm.Type = ([string]$t.type).ToUpper()
    $vm.File = [string]$t.file
    $vm.DefaultSelected = [bool]$t.selected
    $vm.Selected = [bool]$t.selected
    $vm.Missing = -not (Test-TaskFileExists $t)
    return $vm
}
$seq = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$par = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
foreach ($t in @($configJson.sequential)) { $seq.Add((New-TaskVm $t)) }
foreach ($t in @($configJson.parallel))   { $par.Add((New-TaskVm $t)) }
(Get-El 'SeqList').ItemsSource = $seq
(Get-El 'ParList').ItemsSource = $par
(Get-El 'LogList').ItemsSource = $script:logItems
(Get-El 'LogHint').Text = "Saved to $($script:SessionLogPath)"

function Get-All { @($seq) + @($par) }

# ---------------------------------------------------------------- tabs, selection, presets
$script:applyingPreset = $false
$script:running = $false

function Update-Counts {
    $all = Get-All
    $selected = @($all | Where-Object { $_.Selected })
    $n = $selected.Count
    $missing = @($selected | Where-Object { $_.Missing }).Count
    $sub = "$n of $($all.Count) items selected"
    if ($missing -gt 0) { $sub += "  -  $missing selected file(s) missing, see Log" }
    if ($script:configMissingWarning) { $sub = $script:configMissingWarning }
    (Get-El 'SubTitle').Text = $sub
    $sSel = @($seq | Where-Object { $_.Selected }).Count
    $pSel = @($par | Where-Object { $_.Selected }).Count
    (Get-El 'TabSeq').Content = "Sequential   $sSel of $($seq.Count)"
    (Get-El 'TabPar').Content = "Parallel   $pSel of $($par.Count)"
    $btn = Get-El 'InstallBtn'
    if (-not $script:running) {
        $btn.Content = if ($n -gt 0) { "Install $n selected" } else { 'Nothing selected' }
        $btn.IsEnabled = ($n -gt 0)
    }
}

function Show-ListTab([string]$which) {
    $isSeq = ($which -eq 'Seq')
    (Get-El 'SeqCard').Visibility = if ($isSeq) { 'Visible' } else { 'Collapsed' }
    (Get-El 'ParCard').Visibility = if ($isSeq) { 'Collapsed' } else { 'Visible' }
    (Get-El 'TabHint').Text = if ($isSeq) { 'One after another, in this order' } else { 'All start at the same time, after the sequential ones' }
    (Get-El 'ListScroll').ScrollToTop()
}
(Get-El 'TabSeq').add_Checked({ Show-ListTab 'Seq' })
(Get-El 'TabPar').add_Checked({ Show-ListTab 'Par' })
function Get-ActiveList { if ((Get-El 'TabSeq').IsChecked) { $seq } else { $par } }
(Get-El 'TabAll').add_Click({  foreach ($v in (Get-ActiveList)) { $v.Selected = $true } })
(Get-El 'TabNone').add_Click({ foreach ($v in (Get-ActiveList)) { $v.Selected = $false } })

$script:presetButtons = @{}
$script:reservedPresets = @('Standard', 'Everything', 'Custom')
$script:UserPresets = @($script:UserPresets | Where-Object { $script:reservedPresets -notcontains [string]$_.name })

function Apply-Preset([string]$p) {
    if ($p -eq 'Custom') { return }
    $script:applyingPreset = $true
    $user = $script:UserPresets | Where-Object { [string]$_.name -eq $p } | Select-Object -First 1
    $ids = @()
    if ($user) { $ids = @($user.tasks | ForEach-Object { [string]$_ }) }
    foreach ($vm in (Get-All)) {
        if ($p -eq 'Everything') { $vm.Selected = $true }
        elseif ($user)           { $vm.Selected = ($ids -contains $vm.Id) }
        else                     { $vm.Selected = $vm.DefaultSelected }
    }
    $script:applyingPreset = $false
    Update-Counts
}

function Select-Preset([string]$p) {
    if (-not $script:presetButtons.ContainsKey($p)) { $p = 'Standard' }
    $b = $script:presetButtons[$p]
    if ($b.IsChecked) { Apply-Preset $p } else { $b.IsChecked = $true }
}

$presetBar = Get-El 'PresetBar'
# Many presets: the bar scrolls sideways (mouse wheel, or keyboard focus / selection brings the button into view)
(Get-El 'PresetScroll').add_PreviewMouseWheel({
    param($s, $e)
    $s.ScrollToHorizontalOffset($s.HorizontalOffset - $e.Delta)
    $e.Handled = $true
})
$presetNames = @('Standard', 'Everything') + @($script:UserPresets | ForEach-Object { [string]$_.name }) + @('Custom')
foreach ($pn in $presetNames) {
    $rb = New-Object Windows.Controls.RadioButton
    $rb.Style = $win.FindResource('Seg')
    $rb.Content = $pn
    $rb.Tag = $pn
    $rb.GroupName = 'preset'
    $up = $script:UserPresets | Where-Object { [string]$_.name -eq $pn } | Select-Object -First 1
    if ($up -and $up.PSObject.Properties['description'] -and $up.description) { $rb.ToolTip = [string]$up.description }
    elseif ($pn -eq 'Standard')   { $rb.ToolTip = 'The default selection from config.json' }
    elseif ($pn -eq 'Everything') { $rb.ToolTip = 'Select every task' }
    elseif ($pn -eq 'Custom')     { $rb.ToolTip = 'Your own selection (set automatically when you change a toggle)' }
    $rb.add_Checked({ param($s, $e) $s.BringIntoView(); if (-not $script:applyingPreset) { Apply-Preset ([string]$s.Tag) } })
    [void]$presetBar.Children.Add($rb)
    $script:presetButtons[$pn] = $rb
}
foreach ($vm in (Get-All)) {
    $vm.add_PropertyChanged({
        param($s, $e)
        if ($e.PropertyName -ne 'Selected') { return }
        if (-not $script:applyingPreset) {
            Stop-Countdown
            $c = $script:presetButtons['Custom']
            if (-not $c.IsChecked) { $script:applyingPreset = $true; $c.IsChecked = $true; $script:applyingPreset = $false }
        }
        Update-Counts
    })
}
(Get-El 'ClearLog').add_Click({ $script:logItems.Clear() })
(Get-El 'CheckFiles').add_Click({
    foreach ($vm in (Get-All)) { $vm.Missing = -not (Test-TaskFileExists $vm.Task) }
    Update-Counts
    Write-AppLog '--- File check ---' -Level 'INFO'
    Write-ValidationResults -Results (Get-ConfigValidationResults -Config $configJson -Root $PSScriptRoot)
})

# ---------------------------------------------------------------- navigation + theme
$pages = @{ NavInstall = 'PageInstall'; NavLog = 'PageLog'; NavAbout = 'PageAbout' }
foreach ($nav in $pages.Keys) {
    (Get-El $nav).add_Checked({
        param($s, $e)
        foreach ($k in $pages.Keys) { (Get-El $pages[$k]).Visibility = 'Collapsed' }
        (Get-El $pages[$s.Name]).Visibility = 'Visible'
    })
}
(Get-El 'ThemeBtn').add_Click({ Set-Theme $(if ($script:Theme -eq 'Dark') { 'Light' } else { 'Dark' }) })

# ---------------------------------------------------------------- keyboard: Enter toggles the focused row (Space already does)
$script:userScrolled = $false
$script:currentVm = $null
$win.add_PreviewKeyDown({
    param($s, $e)
    Stop-Countdown
    if ($script:running -and $e.Key -in @('Tab', 'Up', 'Down', 'PageUp', 'PageDown', 'Home', 'End')) { $script:userScrolled = $true }
    if ($e.Key -eq 'Return') {
        $f = [Windows.Input.Keyboard]::FocusedElement
        if ($f -is [Windows.Controls.CheckBox]) { $f.IsChecked = -not $f.IsChecked; $e.Handled = $true }
    }
})

# ---------------------------------------------------------------- follow the running task (unless the user scrolled)
$sv = Get-El 'ListScroll'
$sv.add_PreviewMouseWheel({ if ($script:running) { $script:userScrolled = $true } })
$sv.add_PreviewMouseLeftButtonDown({
    param($s, $e)
    $d = $e.OriginalSource
    while ($d -is [Windows.Media.Visual]) {
        if ($d -is [Windows.Controls.Primitives.ScrollBar]) { if ($script:running) { $script:userScrolled = $true }; break }
        $d = [Windows.Media.VisualTreeHelper]::GetParent($d)
    }
})

# Auto-scroll is cosmetic: it must never be able to fail a task.
function Follow-Task($vm) {
    try { Follow-TaskCore $vm } catch { Write-AppLog "Auto-scroll skipped: $($_.Exception.Message)" -Level 'WARN' }
}
function Follow-TaskCore($vm) {
    $script:currentVm = $vm
    if ($script:userScrolled) { return }
    if ((Get-El 'PageInstall').Visibility -ne 'Visible') { return }
    $inSeq = $seq.Contains($vm)
    $tab = Get-El $(if ($inSeq) { 'TabSeq' } else { 'TabPar' })
    if (-not $tab.IsChecked) { $tab.IsChecked = $true }
    $win.UpdateLayout()
    $list = Get-El $(if ($inSeq) { 'SeqList' } else { 'ParList' })
    $cp = $list.ItemContainerGenerator.ContainerFromItem($vm)
    if (-not $cp) { return }
    $listHost = Get-El 'ListHost'
    $y = $cp.TransformToAncestor($listHost).Transform((New-Object Windows.Point(0, 0))).Y
    $target = $y - (($sv.ViewportHeight - $cp.ActualHeight) / 2)
    $sv.ScrollToVerticalOffset([Math]::Max(0, $target))
}
$st = Get-El 'StatusText'
$st.Cursor = [Windows.Input.Cursors]::Hand
$st.ToolTip = 'Click to jump to the running task and keep following it'
$st.add_MouseLeftButtonUp({
    if ($script:running -and $script:currentVm) { $script:userScrolled = $false; Follow-Task $script:currentVm }
})

# ---------------------------------------------------------------- install engine
function Set-VmStatus($Vm, [string]$Text, [string]$Kind) { $Vm.Status = $Text; $Vm.Kind = $Kind }

function Set-ProgressSafe {
    param([Parameter(Mandatory)][int]$Percent)
    $clamped = [Math]::Max(0, [Math]::Min(100, $Percent))
    try { (Get-El 'Progress').Value = $clamped } catch { }
}

function Set-StatusLine([string]$text) { (Get-El 'StatusText').Text = $text }

function Add-InstallResult {
    param($Task, [string]$State, [int]$ExitCode, [string]$Message)
    $script:installState.Results.Add(@{
        Name    = [string]$Task.name
        State   = $State
        Code    = $ExitCode
        Message = $Message
    })
}

# Finishes one task. Returns: 'Success' | 'Reboot' | 'Failed' | 'Retry'
# 'Retry' means the task was NOT finished (e.g. exit 1618) and the caller must re-queue it.
function Complete-InstallTask {
    param(
        $Vm,
        [int]$ExitCode,
        [bool]$IgnoreExit,
        [string]$ErrorMessage = $null
    )

    $task = $Vm.Task

    if ($ErrorMessage) {
        Set-VmStatus $Vm 'Failed' 'Err'
        Write-AppLog "$($Vm.Name): $ErrorMessage" -Level 'ERROR'
        Add-InstallResult -Task $task -State 'Failed' -ExitCode $ExitCode -Message $ErrorMessage
        return 'Failed'
    }

    $result = Get-ExitCodeResult -Task $task -ExitCode $ExitCode -IgnoreExit $IgnoreExit

    if ($result.State -eq 'Retry') {
        $attempt = [int]$Vm.Attempts
        if ($attempt -lt $script:MaxRetries) {
            $Vm.Attempts = $attempt + 1
            Set-VmStatus $Vm "Retry $($attempt + 1)/$($script:MaxRetries)" 'Warn'
            Write-AppLog "$($Vm.Name): $($result.Message) - will retry later (attempt $($attempt + 1) of $($script:MaxRetries))" -Level 'WARN'
            return 'Retry'
        }
        $result = @{ State = 'Failed'; Message = "$($result.Message) - gave up after $($script:MaxRetries) retries" }
    }

    switch ($result.State) {
        'Success' {
            $text = if ($ExitCode -eq 0) { 'Installed' }
                    elseif ($result.Message -like 'already installed*') { 'Already there' }
                    else { "OK ($ExitCode)" }
            Set-VmStatus $Vm $text 'Ok'
            Write-AppLog "$($Vm.Name): $($result.Message)" -Level 'OK'
        }
        'Reboot' {
            Set-VmStatus $Vm 'Restart needed' 'Warn'
            $script:installState.RebootNeeded = $true
            Write-AppLog "$($Vm.Name): $($result.Message)" -Level 'WARN'
        }
        default {
            Set-VmStatus $Vm 'Failed' 'Err'
            Write-AppLog "$($Vm.Name): $($result.Message)" -Level 'ERROR'
        }
    }

    Add-InstallResult -Task $task -State $result.State -ExitCode $ExitCode -Message $result.Message
    return $result.State
}

function Stop-InstallEngine {
    $script:InstallTimer.Stop()
    $state = $script:installState
    $state.Phase = 'idle'
    $script:running = $false

    $results = $state.Results.ToArray()
    $okCount     = @($results | Where-Object { $_.State -eq 'Success' }).Count
    $rebootItems = @($results | Where-Object { $_.State -eq 'Reboot' })
    $failedItems = @($results | Where-Object { $_.State -eq 'Failed' })

    $summary = "Finished: $okCount OK, $($rebootItems.Count) need restart, $($failedItems.Count) failed"
    Update-Counts
    Set-StatusLine $summary
    Set-ProgressSafe -Percent 100
    (Get-El 'CountdownText').Text = ''
    Write-AppLog 'Installation run finished.' -Level 'INFO'
    Write-AppLog $summary -Level $(if ($failedItems.Count -gt 0) { 'WARN' } else { 'OK' })
    foreach ($f in $failedItems) { Write-AppLog "FAILED: $($f.Name) - $($f.Message)" -Level 'ERROR' }
    if ($rebootItems.Count -gt 0) {
        Write-AppLog ("RESTART REQUIRED to finish: " + (($rebootItems | ForEach-Object { $_.Name }) -join ', ')) -Level 'WARN'
    }
}

function Initialize-InstallEngine {
    $script:installState = @{
        Phase            = 'idle'
        Queue            = @()
        Parallel         = @()
        Retry            = @()
        ParallelStarted  = $false
        NotBefore        = [datetime]::MinValue
        CurrentItem      = $null
        CurrentProcess   = $null
        Total            = 0
        Completed        = 0
        RebootNeeded     = $false
        Results          = (New-Object System.Collections.Generic.List[object])
    }
}
Initialize-InstallEngine

# Starts the process for one task (marks it Running). Throws on any problem.
function Start-TaskItem {
    param($Vm)
    $task = $Vm.Task
    $filePath = Resolve-MediaFile $PSScriptRoot $task.file
    if (!$filePath) { throw 'Package path must be relative to the launcher folder.' }
    $directory = Split-Path -Path $filePath -Parent
    if ([string]::IsNullOrWhiteSpace($directory)) { $directory = $PSScriptRoot }
    $arguments = if ([string]::IsNullOrWhiteSpace($task.args)) { $null } else { [string]$task.args }
    Set-VmStatus $Vm 'Running' 'Running'
    Write-AppLog "Starting: $($Vm.Name)" -Level 'RUN'
    if ($task.type -in @('bat', 'cmd') -and -not ($task.PSObject.Properties['hiddenWindow'] -and $task.hiddenWindow)) {
        Write-AppLog "$($Vm.Name): console window opened" -Level 'INFO'
    }
    return (Start-TaskProcess -Task $task -FilePath $filePath -Directory $directory -Arguments $arguments)
}

function Start-ParallelPhase {
    $state = $script:installState
    $state.Phase = 'parallel'
    $state.ParallelStarted = $true
    Write-AppLog "Starting $($state.Parallel.Count) parallel task(s) together..." -Level 'RUN'
    Set-StatusLine "Running $($state.Parallel.Count) tasks at the same time"
    $first = $true
    foreach ($pItem in $state.Parallel) {
        try {
            $pItem.Process = Start-TaskItem -Vm $pItem.Vm
            if ($first) { Follow-Task $pItem.Vm; $first = $false }
        } catch {
            $pItem.Done = $true
            [void](Complete-InstallTask -Vm $pItem.Vm -ExitCode -1 -IgnoreExit $true -ErrorMessage $_.Exception.Message)
            $state.Completed++
            Set-ProgressSafe -Percent ([int][Math]::Round(($state.Completed / [Math]::Max(1, $state.Total)) * 100))
        }
    }
}

$script:InstallTimer = New-Object Windows.Threading.DispatcherTimer
$script:InstallTimer.Interval = [TimeSpan]::FromMilliseconds(400)

$script:InstallTimerTick = {
    try {
        $state = $script:installState

        if ($state.CurrentProcess) {
            if (-not $state.CurrentProcess.HasExited) { return }

            $exitCode = $state.CurrentProcess.ExitCode
            $vm = $state.CurrentItem
            $ignoreExit = Test-TaskIgnoreExitCode -Task $vm.Task

            $outcome = 'Failed'
            try {
                $outcome = Complete-InstallTask -Vm $vm -ExitCode $exitCode -IgnoreExit $ignoreExit
            } catch {
                $outcome = Complete-InstallTask -Vm $vm -ExitCode -1 -IgnoreExit $true -ErrorMessage $_.Exception.Message
            }

            if ($outcome -eq 'Retry') {
                $state.Retry += $vm
            } else {
                $state.Completed++
                Set-ProgressSafe -Percent ([int][Math]::Round(($state.Completed / $state.Total) * 100))
            }
            $state.CurrentProcess = $null
            $state.CurrentItem = $null
            Set-StatusLine "Completed $($state.Completed) of $($state.Total) tasks..."

            # Optional pause between Sequential tasks (settings.sequentialDelayMs), so a slow installer can finish its own cleanup
            $gap = [int]$script:Settings.sequentialDelayMs
            if ($state.Phase -eq 'sequential' -and $gap -gt 0 -and ($state.Queue.Count -gt 0 -or $state.Retry.Count -gt 0 -or ($state.Parallel.Count -gt 0 -and -not $state.ParallelStarted))) {
                $until = (Get-Date).AddMilliseconds($gap)
                if ($until -gt $state.NotBefore) { $state.NotBefore = $until }
                Write-AppLog "Waiting $gap ms before the next task..." -Level 'INFO'
                Set-StatusLine "Waiting $gap ms before the next task"
            }
        }

        if ($state.Phase -eq 'sequential') {
            # Waiting period before a retry pass (e.g. after exit 1618)
            if ((Get-Date) -lt $state.NotBefore) { return }

            if ($state.Queue.Count -gt 0) {
                $vm = $state.Queue[0]
                $state.Queue = @($state.Queue | Select-Object -Skip 1)
                try {
                    $proc = Start-TaskItem -Vm $vm
                    $state.CurrentItem = $vm
                    $state.CurrentProcess = $proc
                    Set-StatusLine "Running: $($vm.Name)"
                    Follow-Task $vm
                } catch {
                    [void](Complete-InstallTask -Vm $vm -ExitCode -1 -IgnoreExit $true -ErrorMessage $_.Exception.Message)
                    $state.Completed++
                    Set-ProgressSafe -Percent ([int][Math]::Round(($state.Completed / $state.Total) * 100))
                }
                return
            }

            if ($state.CurrentProcess) { return }

            # Queue is empty: first give "busy" tasks (exit 1618 etc.) another chance
            if ($state.Retry.Count -gt 0) {
                $state.Queue = @($state.Retry)
                $state.Retry = @()
                $state.NotBefore = (Get-Date).AddSeconds($script:RetryDelaySeconds)
                Write-AppLog "Retrying $($state.Queue.Count) busy task(s) in $($script:RetryDelaySeconds)s..." -Level 'WARN'
                Set-StatusLine "Waiting $($script:RetryDelaySeconds) s, then retrying $($state.Queue.Count) busy task(s)"
                return
            }

            if ($state.Parallel.Count -gt 0 -and -not $state.ParallelStarted) {
                Start-ParallelPhase
            } else {
                $state.Phase = 'done'
                Stop-InstallEngine
            }
            return
        }

        if ($state.Phase -eq 'parallel') {
            $allDone = $true
            foreach ($pItem in $state.Parallel) {
                if ($pItem.Done) { continue }
                if (-not $pItem.Process) {
                    $pItem.Done = $true
                    continue
                }
                if (-not $pItem.Process.HasExited) {
                    $allDone = $false
                    continue
                }

                $exitCode = $pItem.Process.ExitCode
                $outcome = 'Failed'
                try {
                    $outcome = Complete-InstallTask -Vm $pItem.Vm -ExitCode $exitCode -IgnoreExit $pItem.IgnoreExit
                } catch {
                    $outcome = Complete-InstallTask -Vm $pItem.Vm -ExitCode -1 -IgnoreExit $true -ErrorMessage $_.Exception.Message
                }
                $pItem.Done = $true
                if ($outcome -eq 'Retry') {
                    $state.Retry += $pItem.Vm
                } else {
                    $state.Completed++
                    Set-ProgressSafe -Percent ([int][Math]::Round(($state.Completed / $state.Total) * 100))
                }
            }

            $stillRunning = @($state.Parallel | Where-Object { -not $_.Done }).Count
            if (-not $allDone) { Set-StatusLine "Running $stillRunning task(s) at the same time" }

            if ($allDone) {
                if ($state.Retry.Count -gt 0) {
                    # Re-run the busy ones one by one (never in parallel again)
                    $state.Queue = @($state.Retry)
                    $state.Retry = @()
                    $state.NotBefore = (Get-Date).AddSeconds($script:RetryDelaySeconds)
                    $state.Phase = 'sequential'
                    Write-AppLog "Retrying $($state.Queue.Count) busy task(s) one by one in $($script:RetryDelaySeconds)s..." -Level 'WARN'
                } else {
                    $state.Phase = 'done'
                    Stop-InstallEngine
                }
            }
        }
    } catch {
        Write-AppLog "Internal error in install loop: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim()))" -Level 'ERROR'
    }
}
$script:InstallTimer.add_Tick($script:InstallTimerTick)

# ---------------------------------------------------------------- countdown (auto-start)
$script:AutoStartConsumed = $false   # becomes $true as soon as any install run starts
$script:cdLeft = [int]$script:Settings.autoStartSeconds   # 0 = auto-start disabled
$script:cdTimer = New-Object Windows.Threading.DispatcherTimer
$script:cdTimer.Interval = [TimeSpan]::FromSeconds(1)

function Stop-Countdown {
    if ($script:AutoStartConsumed) { return }
    if ($script:cdTimer.IsEnabled) {
        $script:cdTimer.Stop()
        (Get-El 'CountdownText').Text = 'Auto-start cancelled'
    }
}
$script:cdTimer.add_Tick({
    $script:cdLeft--
    if ($script:cdLeft -le 0) {
        $script:cdTimer.Stop()
        (Get-El 'CountdownText').Text = ''
        Start-Install
    } else {
        (Get-El 'CountdownText').Text = "Auto-start in $($script:cdLeft) s. Any click or key cancels."
    }
})
$win.add_PreviewMouseDown({ Stop-Countdown })

# ---------------------------------------------------------------- start a run
function Start-Install {
    if ($script:running -or $script:installState.Phase -ne 'idle') {
        Write-AppLog 'Install already in progress.' -Level 'WARN'
        return
    }

    $seqSel = @($seq | Where-Object { $_.Selected })
    $parSel = @($par | Where-Object { $_.Selected })
    if (($seqSel.Count + $parSel.Count) -eq 0) {
        Stop-Countdown
        Set-StatusLine 'No tasks selected.'
        Write-AppLog 'No tasks selected.' -Level 'WARN'
        return
    }

    # From now on the auto-start countdown can never fire again in this session.
    $script:AutoStartConsumed = $true
    $script:cdTimer.Stop()
    (Get-El 'CountdownText').Text = ''

    $script:running = $true
    $script:userScrolled = $false
    $btn = Get-El 'InstallBtn'; $btn.IsEnabled = $false; $btn.Content = 'Installing...'
    Set-ProgressSafe -Percent 0
    Initialize-InstallEngine

    # Only the tasks in this run are "Pending"; everything else shows nothing.
    foreach ($v in (Get-All)) {
        $v.Attempts = 0
        if ($v.Selected) { Set-VmStatus $v 'Pending' 'Pending' } else { Set-VmStatus $v '' '' }
    }
    Write-AppLog "Installation started ($($seqSel.Count + $parSel.Count) task(s))." -Level 'RUN'

    # Parallel tasks whose file is missing are reported at once instead of failing later
    $parallelItems = @()
    $missingCount = 0
    foreach ($v in $parSel) {
        if (-not (Test-TaskFileExists $v.Task)) {
            Set-VmStatus $v 'Missing' 'Err'
            Write-AppLog "$($v.Name): file missing -> $($v.File)" -Level 'ERROR'
            Add-InstallResult -Task $v.Task -State 'Failed' -ExitCode -1 -Message "file missing -> $($v.File)"
            $missingCount++
            continue
        }
        $parallelItems += @{ Vm = $v; IgnoreExit = (Test-TaskIgnoreExitCode -Task $v.Task); Process = $null; Done = $false }
    }

    $state = $script:installState
    $state.Queue = $seqSel
    $state.Parallel = $parallelItems
    $state.Total = $seqSel.Count + $parallelItems.Count + $missingCount
    $state.Completed = $missingCount
    $state.Phase = if ($seqSel.Count -gt 0) { 'sequential' } elseif ($parallelItems.Count -gt 0) { 'parallel' } else { 'done' }
    if ($missingCount -gt 0) { Set-ProgressSafe -Percent ([int][Math]::Round(($state.Completed / $state.Total) * 100)) }

    if ($state.Phase -eq 'parallel') {
        Start-ParallelPhase
    } elseif ($state.Phase -eq 'done') {
        Stop-InstallEngine
        return
    }
    $script:InstallTimer.Start()
}
(Get-El 'InstallBtn').add_Click({ Start-Install })

# ---------------------------------------------------------------- closing
$win.add_Closing({
    param($s, $e)
    if ($script:running) {
        $r = Show-AppMessage "An installation is still running. Closing now stops tracking it (installers that already started will keep running).`n`nClose anyway?" 'YesNo' 'Warning'
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
    }
    $script:cdTimer.Stop()
    $script:InstallTimer.Stop()
})

# ---------------------------------------------------------------- go
$win.add_SourceInitialized({ Set-DwmDark ($script:Theme -eq 'Dark') })
Set-Theme 'Dark'
Select-Preset $script:Settings.defaultPreset
# the window is not laid out yet: scroll the active preset into view once it is
$win.add_ContentRendered({ foreach ($b in $script:presetButtons.Values) { if ($b.IsChecked) { $b.BringIntoView() } } })
Show-ListTab 'Seq'
Update-Counts

Write-AppLog 'Application Launcher started.' -Level 'INFO'
Write-AppLog "Config: $configPath" -Level 'INFO'
Write-AppLog "Logs:   $($script:LogDir)" -Level 'INFO'
if (-not (Test-IsAdministrator)) { Write-AppLog 'Not running as Administrator - some installers may fail. Start it with "0.Application Installer.cmd".' -Level 'WARN' }
Write-AppLog '--- Startup config validation ---' -Level 'INFO'
Write-ValidationResults -Results (Get-ConfigValidationResults -Config $configJson -Root $PSScriptRoot)

if (-not $script:DryRun -and $script:cdLeft -gt 0) {
    $script:cdTimer.Start()
    (Get-El 'CountdownText').Text = "Auto-start in $($script:cdLeft) s. Any click or key cancels."
}

# ---------------------------------------------------------------- developer dry-run snapshots (starts NOTHING)
function Save-Snap([string]$name) {
    $win.UpdateLayout()
    $w = [int]$win.ActualWidth; $h = [int]$win.ActualHeight
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($win)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create((Join-Path $DryRunSnapshotDir "$name.png")); $enc.Save($fs); $fs.Close()
}
if ($script:DryRun) {
    New-Item -ItemType Directory -Force $DryRunSnapshotDir | Out-Null
    $win.WindowStartupLocation = 'Manual'; $win.Left = -3000; $win.Top = 40
    $script:snapStep = 0; $script:snapWait = 0
    $snapTimer = New-Object Windows.Threading.DispatcherTimer
    $snapTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $snapTimer.add_Tick({
        switch ($script:snapStep) {
            0 { if (++$script:snapWait -lt 3) { return }; Save-Snap '1-dark-install'; Set-Theme 'Light'; $script:snapStep = 1 }
            1 { Save-Snap '2-light-install'; Set-Theme 'Dark'; Start-Install; $script:snapStep = 2 }
            2 { if (-not $script:running) { $script:snapWait = 0; $script:snapStep = 3 } }
            3 { Save-Snap '3-dark-after-dry-run'; (Get-El 'NavLog').IsChecked = $true; $script:snapStep = 4 }
            4 { Save-Snap '4-dark-log'; $snapTimer.Stop(); $win.Close() }
        }
    })
    $snapTimer.Start()
}

try {
    [void]$win.ShowDialog()
} catch {
    Show-FatalMessage "Unexpected error: $($_.Exception.Message)"
}
