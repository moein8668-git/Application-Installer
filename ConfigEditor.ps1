<#
.SYNOPSIS
    Config Editor (WPF) for the Application Launcher's config.json.
.DESCRIPTION
    Edits tasks (sequential / parallel), presets and launcher settings.
    Saves UTF-8 (no BOM), keeps a config.json.bak backup, keeps unknown keys.
    Developer switches: -ConfigPath <file> edits another file; -SnapshotDir <folder> renders PNGs
    off-screen, saves the config once (to -ConfigPath) and exits.
#>
param([string]$ConfigPath, [string]$SnapshotDir, [switch]$LaunchWindow)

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
    $dialog.Title = "Config Editor - $icon"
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
    try { Start-Process @options }
    catch { [void](Show-AppMessage $_.Exception.Message 'OK' 'Error') }
    return
}

# ---------------------------------------------------------------- STEP 0: WPF needs an STA thread
if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    $argList = @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"")
    if ($ConfigPath)  { $argList += @('-ConfigPath',  "`"$ConfigPath`"") }
    if ($SnapshotDir) { $argList += @('-SnapshotDir', "`"$SnapshotDir`"") }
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

$script:Root = $PSScriptRoot
$script:UseExampleFallback = -not $ConfigPath
$script:ConfigPath = if ($ConfigPath) { $ConfigPath } else { Join-Path $PSScriptRoot 'config.json' }
$script:Silent = [bool]$SnapshotDir
$script:ValidTypes = @('reg', 'exe', 'msi', 'bat', 'cmd')
$script:ReservedPresets = @('Standard', 'Everything', 'Custom')
$script:Dirty = $false
$script:Loading = $false

if (-not ('EdTask' -as [type])) {
Add-Type -TypeDefinition @'
using System.ComponentModel;
using System.Collections.Generic;
public class NotifyBase : INotifyPropertyChanged {
    public event PropertyChangedEventHandler PropertyChanged;
    protected void N(string p) { var h = PropertyChanged; if (h != null) h(this, new PropertyChangedEventArgs(p)); }
}
public class EdTask : NotifyBase {
    string _id = "", _name = "", _file = "", _type = "exe", _args = "", _codes = "";
    bool _sel, _ign, _hid, _miss;
    public string Id    { get { return _id; }    set { _id = value;    N("Id"); } }
    public string Name  { get { return _name; }  set { _name = value;  N("Name"); } }
    public string File  { get { return _file; }  set { _file = value;  N("File"); } }
    public string Type  { get { return _type; }  set { _type = value;  N("Type"); N("TypeLabel"); } }
    public string Args  { get { return _args; }  set { _args = value;  N("Args"); } }
    public string Codes { get { return _codes; } set { _codes = value; N("Codes"); } }
    public bool Selected { get { return _sel; }  set { _sel = value;   N("Selected"); } }
    public bool Ignore   { get { return _ign; }  set { _ign = value;   N("Ignore"); } }
    public bool Hidden   { get { return _hid; }  set { _hid = value;   N("Hidden"); } }
    public bool Missing  { get { return _miss; } set { _miss = value;  N("Missing"); } }
    public string TypeLabel { get { return (_type ?? "").ToUpper(); } }
    public Dictionary<string, object> Extra = new Dictionary<string, object>();
}
public class EdPreset : NotifyBase {
    string _name = "", _desc = "";
    public string Name        { get { return _name; } set { _name = value; N("Name"); } }
    public string Description { get { return _desc; } set { _desc = value; N("Description"); } }
    public List<string> Ids = new List<string>();
}
public class RowVm : NotifyBase {
    bool _on;
    public string Id { get; set; }
    public string Name { get; set; }
    public string Section { get; set; }
    public bool On { get { return _on; } set { if (_on != value) { _on = value; N("On"); } } }
}
public class IssueVm {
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
[void][Dwm]::SetCurrentProcessExplicitAppUserModelID('Moein.ApplicationInstaller.Editor')

function Show-Msg([string]$text, [string]$buttons = 'OK', [string]$icon = 'Information') {
    return (Show-AppMessage $text $buttons $icon)
}

# ---------------------------------------------------------------- XAML
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Config Editor" Width="1120" Height="780" MinWidth="940" MinHeight="620"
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

    <Style TargetType="TextBox">
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="CaretBrush" Value="{DynamicResource Text}"/>
      <Setter Property="SelectionBrush" Value="{DynamicResource Accent}"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" CornerRadius="7" Background="{DynamicResource SurfaceAlt}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="10,7">
              <ScrollViewer x:Name="PART_ContentHost" Focusable="False" VerticalScrollBarVisibility="Hidden" HorizontalScrollBarVisibility="Hidden"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource AccentText}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="9" Background="{DynamicResource Accent}" BorderBrush="Transparent" BorderThickness="3" Padding="18,7">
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
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Outline" TargetType="Button">
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" CornerRadius="7" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="14,7">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource SurfaceAlt}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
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
      <Setter Property="Margin" Value="0,0,22,0"/>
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
            <Border x:Name="Ring" CornerRadius="6" BorderBrush="Transparent" BorderThickness="2" Padding="4,3" Background="Transparent">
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
      <Setter Property="Height" Value="44"/>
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
    </Style>

    <Style x:Key="LbItem" TargetType="ListBoxItem">
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="B" CornerRadius="8" Background="Transparent" BorderBrush="Transparent" BorderThickness="2" Margin="4,1" Padding="10,8">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource SurfaceAlt}"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="{DynamicResource AccentSoft}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Label" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="2,14,0,5"/>
    </Style>

    <DataTemplate x:Key="TaskItem">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" MaxWidth="210" VerticalAlignment="Center"/>
          <TextBlock Text="file missing" FontSize="11" Margin="8,1,0,0" VerticalAlignment="Center" Foreground="{DynamicResource Warn}">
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
        <Border Grid.Column="1" CornerRadius="4" Background="{DynamicResource SurfaceAlt}" Padding="6,2" VerticalAlignment="Center">
          <TextBlock Text="{Binding TypeLabel}" FontSize="10.5" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}"/>
        </Border>
      </Grid>
    </DataTemplate>

    <DataTemplate x:Key="PresetItem">
      <TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
    </DataTemplate>

    <DataTemplate x:Key="PresetRowContent">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <TextBlock Text="{Binding Name}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
        <Border Grid.Column="1" CornerRadius="4" Background="{DynamicResource SurfaceAlt}" Padding="6,2" VerticalAlignment="Center">
          <TextBlock Text="{Binding Section}" FontSize="10.5" FontWeight="SemiBold" Foreground="{DynamicResource TextMuted}"/>
        </Border>
      </Grid>
    </DataTemplate>
    <DataTemplate x:Key="PresetRow">
      <CheckBox Style="{StaticResource RowToggle}" IsChecked="{Binding On, Mode=TwoWay}" Content="{Binding}" ContentTemplate="{StaticResource PresetRowContent}"/>
    </DataTemplate>

    <DataTemplate x:Key="IssueRow">
      <Grid Margin="0,3">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="62"/>
          <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <TextBlock Text="{Binding Level}" FontFamily="Cascadia Mono, Consolas" FontSize="12" FontWeight="SemiBold">
          <TextBlock.Style>
            <Style TargetType="TextBlock">
              <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
              <Style.Triggers>
                <DataTrigger Binding="{Binding Level}" Value="OK"><Setter Property="Foreground" Value="{DynamicResource Ok}"/></DataTrigger>
                <DataTrigger Binding="{Binding Level}" Value="WARN"><Setter Property="Foreground" Value="{DynamicResource Warn}"/></DataTrigger>
                <DataTrigger Binding="{Binding Level}" Value="ERROR"><Setter Property="Foreground" Value="{DynamicResource Err}"/></DataTrigger>
              </Style.Triggers>
            </Style>
          </TextBlock.Style>
        </TextBlock>
        <TextBlock Grid.Column="1" Text="{Binding Message}" TextWrapping="Wrap" FontFamily="Cascadia Mono, Consolas" FontSize="12"/>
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
            <TextBlock Text="Config Editor" FontSize="16" FontWeight="SemiBold"/>
            <TextBlock Text="for App Installer 2.3" FontSize="11.5" Foreground="{DynamicResource TextMuted}" Margin="0,2,0,0"/>
          </StackPanel>
        </StackPanel>
        <StackPanel DockPanel.Dock="Top">
          <RadioButton x:Name="NavTasks"    Style="{StaticResource Nav}" Tag="&#xE70F;" Content="Tasks"    GroupName="nav" IsChecked="True"/>
          <RadioButton x:Name="NavPresets"  Style="{StaticResource Nav}" Tag="&#xE762;" Content="Presets"  GroupName="nav"/>
          <RadioButton x:Name="NavSettings" Style="{StaticResource Nav}" Tag="&#xE713;" Content="Settings" GroupName="nav"/>
          <RadioButton x:Name="NavCheck"    Style="{StaticResource Nav}" Tag="&#xE73E;" Content="Check"    GroupName="nav"/>
          <RadioButton x:Name="NavAbout" Style="{StaticResource Nav}" Tag="&#xE946;" Content="About" GroupName="nav"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom">
          <TextBlock x:Name="SaveState" Margin="6,0,0,8" FontSize="12" Foreground="{DynamicResource TextMuted}"/>
          <Button x:Name="SaveBtn" Style="{StaticResource Primary}" Content="Save" Margin="0,0,0,8"/>
          <Button x:Name="RunBtn" Style="{StaticResource Outline}" Content="Run launcher" Margin="0,0,0,10"/>
          <Button x:Name="ThemeBtn" Style="{StaticResource Ghost}">
            <StackPanel Orientation="Horizontal" Margin="2,4">
              <TextBlock x:Name="ThemeIcon" FontFamily="{StaticResource Icons}" FontSize="15" Text="&#xE706;" Width="26" VerticalAlignment="Center"/>
              <TextBlock x:Name="ThemeText" Text="Light theme" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
        </StackPanel>
      </DockPanel>
    </Border>

    <Grid Grid.Column="1" Margin="34,26,34,22">

      <!-- TASKS -->
      <Grid x:Name="PageTasks">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <StackPanel Margin="0,0,0,14">
          <TextBlock Text="Tasks" FontSize="26" FontWeight="SemiBold"/>
          <TextBlock x:Name="TasksSub" Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
        </StackPanel>
        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="340"/>
            <ColumnDefinition Width="24"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>

          <DockPanel>
            <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
              <RadioButton x:Name="TabSeq" Style="{StaticResource TabItemStyle}" GroupName="listtab" IsChecked="True"/>
              <RadioButton x:Name="TabPar" Style="{StaticResource TabItemStyle}" GroupName="listtab"/>
            </StackPanel>
            <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0">
              <Button x:Name="TaskAdd"  Style="{StaticResource Ghost}" ToolTip="Add task" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE710;"/>
              <Button x:Name="TaskDup"  Style="{StaticResource Ghost}" ToolTip="Duplicate" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE8C8;"/>
              <Button x:Name="TaskDel"  Style="{StaticResource Ghost}" ToolTip="Delete (Del)" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE74D;"/>
              <Button x:Name="TaskUp"   Style="{StaticResource Ghost}" ToolTip="Move up (Ctrl+Up)" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE70E;"/>
              <Button x:Name="TaskDown" Style="{StaticResource Ghost}" ToolTip="Move down (Ctrl+Down)" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE70D;"/>
              <Button x:Name="TaskMove" Style="{StaticResource Ghost}" ToolTip="Move to the other section" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE8AB;"/>
            </StackPanel>
            <Border CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True">
              <ListBox x:Name="TaskListBox" Background="Transparent" BorderThickness="0" Padding="0,4"
                       ItemTemplate="{StaticResource TaskItem}" ItemContainerStyle="{StaticResource LbItem}"
                       ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
            </Border>
          </DockPanel>

          <Border Grid.Column="2" CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1">
            <Grid>
              <TextBlock x:Name="DetailEmpty" Text="Select a task, or press + to add one." Foreground="{DynamicResource TextMuted}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              <ScrollViewer x:Name="DetailScroll" VerticalScrollBarVisibility="Auto" Focusable="False">
                <StackPanel x:Name="DetailForm" Margin="24,8,24,22">
                  <TextBlock Text="Name" Style="{StaticResource Label}"/>
                  <TextBox x:Name="FName" Text="{Binding Name, UpdateSourceTrigger=PropertyChanged}"/>

                  <TextBlock Text="File (relative to the launcher folder)" Style="{StaticResource Label}"/>
                  <DockPanel>
                    <Button x:Name="BrowseBtn" DockPanel.Dock="Right" Style="{StaticResource Outline}" Content="Browse..." Margin="8,0,0,0"/>
                    <TextBox x:Name="FFile" Text="{Binding File, UpdateSourceTrigger=PropertyChanged}"/>
                  </DockPanel>
                  <TextBlock x:Name="FileState" FontSize="12" Margin="2,5,0,0"/>

                  <TextBlock Text="Type" Style="{StaticResource Label}"/>
                  <Border HorizontalAlignment="Left" CornerRadius="8" Background="{DynamicResource SurfaceAlt}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="3">
                    <StackPanel x:Name="TypeBar" Orientation="Horizontal"/>
                  </Border>
                  <TextBlock x:Name="TypeHint" FontSize="12" Foreground="{DynamicResource TextMuted}" Margin="2,5,0,0"/>

                  <TextBlock Text="Arguments (optional)" Style="{StaticResource Label}"/>
                  <TextBox x:Name="FArgs" Text="{Binding Args, UpdateSourceTrigger=PropertyChanged}"/>
                  <WrapPanel Margin="0,8,0,0">
                    <Button x:Name="DetectBtn" Style="{StaticResource Outline}" Content="Detect silent switch" Margin="0,0,8,6" ToolTip="Reads the file (never runs it) to find the installer type and the usual silent switches"/>
                    <Button x:Name="HelpQBtn" Style="{StaticResource Outline}" Content="Run with /?" Margin="0,0,8,6" ToolTip="RUNS the file with /? in a new terminal window and reads what it prints"/>
                    <Button x:Name="HelpHBtn" Style="{StaticResource Outline}" Content="Run with /help" Margin="0,0,8,6" ToolTip="RUNS the file with /help in a new terminal window and reads what it prints"/>
                  </WrapPanel>
                  <Border x:Name="DetectPanel" Visibility="Collapsed" CornerRadius="8" Background="{DynamicResource SurfaceAlt}" Padding="12,10" Margin="0,2,0,0">
                    <StackPanel>
                      <TextBlock x:Name="DetectTitle" FontWeight="SemiBold" TextWrapping="Wrap"/>
                      <TextBlock x:Name="DetectInfo" FontSize="12" Foreground="{DynamicResource TextMuted}" TextWrapping="Wrap" Margin="0,3,0,0"/>
                      <WrapPanel x:Name="DetectChips" Margin="0,8,0,0"/>
                      <TextBlock x:Name="DetectNote" FontSize="12" Foreground="{DynamicResource TextMuted}" TextWrapping="Wrap" Margin="0,4,0,0"/>
                      <TextBox x:Name="HelpOutput" Visibility="Collapsed" IsReadOnly="True" FontFamily="Cascadia Mono, Consolas" FontSize="11.5" MaxHeight="170" Margin="0,8,0,0"
                               TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
                    </StackPanel>
                  </Border>

                  <TextBlock Text="Options" Style="{StaticResource Label}" Margin="2,18,0,5"/>
                  <CheckBox Style="{StaticResource Toggle}" IsChecked="{Binding Selected}" Content="Selected by default (the Standard preset)" Margin="0,2"/>
                  <CheckBox Style="{StaticResource Toggle}" IsChecked="{Binding Ignore}" Content="Ignore the exit code (always count as success)" Margin="0,2"/>
                  <CheckBox x:Name="HiddenToggle" Style="{StaticResource Toggle}" IsChecked="{Binding Hidden}" Content="Hide the console window (bat / cmd only)" Margin="0,2"/>

                  <TextBlock Text="Extra success exit codes (optional, e.g. 0, 1638)" Style="{StaticResource Label}"/>
                  <TextBox x:Name="FCodes" Text="{Binding Codes, UpdateSourceTrigger=PropertyChanged}" Width="220" HorizontalAlignment="Left"/>

                  <TextBlock x:Name="IdText" FontSize="11.5" Foreground="{DynamicResource TextMuted}" Margin="2,20,0,0"/>
                </StackPanel>
              </ScrollViewer>
            </Grid>
          </Border>
        </Grid>
      </Grid>

      <!-- PRESETS -->
      <Grid x:Name="PagePresets" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <StackPanel Margin="0,0,0,14">
          <TextBlock Text="Presets" FontSize="26" FontWeight="SemiBold"/>
          <TextBlock Text="A preset is a ready-made selection. Standard (the 'selected by default' flags) and Everything are built in." Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
        </StackPanel>
        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="260"/>
            <ColumnDefinition Width="24"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <DockPanel>
            <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0">
              <Button x:Name="PresetAdd" Style="{StaticResource Ghost}" ToolTip="New preset" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE710;"/>
              <Button x:Name="PresetDup" Style="{StaticResource Ghost}" ToolTip="Duplicate" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE8C8;"/>
              <Button x:Name="PresetDel" Style="{StaticResource Ghost}" ToolTip="Delete" FontFamily="{StaticResource Icons}" FontSize="16" Content="&#xE74D;"/>
            </StackPanel>
            <Border CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True">
              <ListBox x:Name="PresetListBox" Background="Transparent" BorderThickness="0" Padding="0,4"
                       ItemTemplate="{StaticResource PresetItem}" ItemContainerStyle="{StaticResource LbItem}"/>
            </Border>
          </DockPanel>
          <Grid Grid.Column="2">
            <TextBlock x:Name="PresetEmpty" Text="No presets yet. Press + to create one." Foreground="{DynamicResource TextMuted}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            <DockPanel x:Name="PresetForm">
              <StackPanel DockPanel.Dock="Top">
                <TextBlock Text="Name" Style="{StaticResource Label}" Margin="2,0,0,5"/>
                <TextBox x:Name="PName" Text="{Binding Name, UpdateSourceTrigger=PropertyChanged}"/>
                <TextBlock Text="Description (shown as a tooltip in the launcher)" Style="{StaticResource Label}"/>
                <TextBox x:Name="PDesc" Text="{Binding Description, UpdateSourceTrigger=PropertyChanged}"/>
                <DockPanel Margin="0,16,0,8">
                  <Button x:Name="PNone" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="None"/>
                  <Button x:Name="PAll" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="All"/>
                  <Button x:Name="PStd" DockPanel.Dock="Right" Style="{StaticResource Ghost}" Content="From Standard"/>
                  <TextBlock x:Name="PCount" VerticalAlignment="Center" Foreground="{DynamicResource TextMuted}"/>
                </DockPanel>
              </StackPanel>
              <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
                <Border CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" ClipToBounds="True" Margin="0,0,6,0">
                  <ItemsControl x:Name="PresetRows" ItemTemplate="{StaticResource PresetRow}" Focusable="False"/>
                </Border>
              </ScrollViewer>
            </DockPanel>
          </Grid>
        </Grid>
      </Grid>

      <!-- SETTINGS -->
      <ScrollViewer x:Name="PageSettings" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
        <StackPanel>
        <TextBlock Text="Settings" FontSize="26" FontWeight="SemiBold"/>
        <TextBlock Text="How the launcher behaves when it opens." Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
        <TextBlock Text="Auto-start countdown (seconds, 0 = never start by itself)" Style="{StaticResource Label}" Margin="2,26,0,5"/>
        <TextBox x:Name="SetAuto" Width="120" HorizontalAlignment="Left"/>
        <TextBlock Text="Preset selected when the launcher opens (also used by the auto-start)" Style="{StaticResource Label}" Margin="2,26,0,5"/>
        <Border HorizontalAlignment="Left" CornerRadius="8" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="3">
          <StackPanel x:Name="DefPresetBar" Orientation="Horizontal"/>
        </Border>
        <TextBlock Text="Pause after each Sequential task (milliseconds, 0 = no pause)" Style="{StaticResource Label}" Margin="2,26,0,5"/>
        <TextBox x:Name="SetDelay" Width="120" HorizontalAlignment="Left"/>
        <TextBlock Text="Gives a slow installer time to finish before the next one starts. Does not affect Parallel tasks." Foreground="{DynamicResource TextMuted}" Margin="2,6,0,0" FontSize="12" TextWrapping="Wrap"/>
        <CheckBox x:Name="HideConsole" Foreground="{DynamicResource Text}" Content="Hide the background console on next launch" Margin="2,18,0,0"/>
        <TextBlock Text="Window background" Style="{StaticResource Label}" Margin="2,18,0,5"/>
        <WrapPanel>
          <Button x:Name="PickColor" Style="{StaticResource Outline}" Content="Choose color"/>
          <Button x:Name="PickImage" Style="{StaticResource Outline}" Content="Choose image" Margin="8,0"/>
          <Button x:Name="ResetBackdrop" Style="{StaticResource Ghost}" Content="Reset"/>
        </WrapPanel>
        <TextBlock x:Name="BackdropInfo" TextWrapping="Wrap" Margin="2,6" Foreground="{DynamicResource TextMuted}"/>
        <TextBlock x:Name="SettingsHint" Foreground="{DynamicResource Warn}" Margin="2,10,0,0" FontSize="12"/>
        </StackPanel>
      </ScrollViewer>

      <!-- CHECK -->
      <Grid x:Name="PageCheck" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>
        <DockPanel Margin="0,0,0,14">
          <Button x:Name="RecheckBtn" DockPanel.Dock="Right" Style="{StaticResource Outline}" Content="Check again" VerticalAlignment="Top"/>
          <StackPanel>
            <TextBlock Text="Check" FontSize="26" FontWeight="SemiBold"/>
            <TextBlock x:Name="CheckSub" Foreground="{DynamicResource TextMuted}" Margin="0,4,0,0"/>
          </StackPanel>
        </DockPanel>
        <Border Grid.Row="1" CornerRadius="10" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="14,10">
          <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False">
            <ItemsControl x:Name="IssueList" ItemTemplate="{StaticResource IssueRow}" Focusable="False"/>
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
    Show-Msg "Failed to build the window: $($_.Exception.Message)" 'OK' 'Error'
    exit
}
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
        [void][Dwm]::DwmSetWindowAttribute($hwnd, 20, [ref]$v, 4)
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
    foreach ($k in $themes[$name].Keys) { $win.Resources[$k] = $conv.ConvertFromString($themes[$name][$k]) }
    if ($name -eq 'Dark') { (Get-El 'ThemeIcon').Text = [string][char]0xE706; (Get-El 'ThemeText').Text = 'Light theme' }
    else                  { (Get-El 'ThemeIcon').Text = [string][char]0xE708; (Get-El 'ThemeText').Text = 'Dark theme' }
    Update-AppAppearance
    Set-DwmDark ($name -eq 'Dark')
}
(Get-El 'ThemeBtn').add_Click({ if ($script:Theme -eq 'Dark') { Set-Theme 'Light' } else { Set-Theme 'Dark' } })
$win.add_SourceInitialized({ Set-DwmDark ($script:Theme -eq 'Dark') })

# ---------------------------------------------------------------- data
$seq     = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$par     = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$presets = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$rows    = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$issues  = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
$script:Settings = @{ autoStartSeconds = '30'; sequentialDelayMs = '0'; defaultPreset = 'Standard'; hideConsole = $false; backgroundColor = ''; backgroundImage = '' }
$script:RawExtras = [ordered]@{}      # unknown top-level keys, written back untouched
$script:CurPreset = $null
$script:Orphans = New-Object System.Collections.Generic.List[string]

function Get-Slug([string]$text) {
    $s = ([string]$text).ToLower() -replace '[^a-z0-9]+', '-'
    $s = $s.Trim('-')
    if ($s) { return $s } else { return 'task' }
}
function Get-AllTasks { return @(@($seq) + @($par)) }
function Get-UniqueId([string]$base, $except = $null) {
    $used = @(Get-AllTasks | Where-Object { $_ -ne $except } | ForEach-Object { $_.Id })
    $id = Get-Slug $base; $n = 2; $root = $id
    while ($used -contains $id) { $id = "$root-$n"; $n++ }
    return $id
}
function Test-FileExists([string]$rel) {
    if ([string]::IsNullOrWhiteSpace($rel)) { return $false }
    return [IO.File]::Exists((Resolve-MediaFile $script:Root $rel))
}

function Set-Dirty {
    if ($script:Loading) { return }
    $script:Dirty = $true
    Update-SaveState
}
function Update-SaveState {
    $t = Get-El 'SaveState'
    if ($script:Dirty) { $t.Text = 'Unsaved changes'; $t.Foreground = $win.FindResource('Warn') }
    else               { $t.Text = 'All changes saved'; $t.Foreground = $win.FindResource('TextMuted') }
}

function Attach-TaskHandler($t) {
    $t.add_PropertyChanged({
        param($s, $e)
        if ($e.PropertyName -eq 'File') { $s.Missing = -not (Test-FileExists $s.File) }
        if ($e.PropertyName -ne 'Missing') { Set-Dirty }
        if ($e.PropertyName -eq 'Name') { Update-TasksHeader }
    })
}

function Convert-ToEdTask($j) {
    $t = New-Object EdTask
    $t.Name = [string]$j.name
    $t.File = [string]$j.file
    $t.Type = if ($j.type) { ([string]$j.type).ToLower() } else { 'exe' }
    if ($j.PSObject.Properties['args'] -and $j.args) { $t.Args = [string]$j.args }
    $t.Selected = [bool]$j.selected
    $t.Ignore   = [bool]($j.PSObject.Properties['ignoreExitCode'] -and $j.ignoreExitCode)
    $t.Hidden   = [bool]($j.PSObject.Properties['hiddenWindow'] -and $j.hiddenWindow)
    if ($j.PSObject.Properties['successCodes'] -and $j.successCodes) { $t.Codes = (@($j.successCodes) -join ', ') }
    $known = @('id','name','file','type','args','selected','ignoreExitCode','hiddenWindow','successCodes')
    foreach ($p in $j.PSObject.Properties) { if ($known -notcontains $p.Name) { $t.Extra[$p.Name] = $p.Value } }
    if ($j.PSObject.Properties['id'] -and $j.id) { $t.Id = [string]$j.id }
    $t.Missing = -not (Test-FileExists $t.File)
    return $t
}

function Load-Config {
    $script:Loading = $true
    $seq.Clear(); $par.Clear(); $presets.Clear(); $script:Orphans.Clear(); $script:RawExtras = [ordered]@{}
    $script:Settings = @{ autoStartSeconds = '30'; sequentialDelayMs = '0'; defaultPreset = 'Standard'; hideConsole = $false; backgroundColor = ''; backgroundImage = '' }
    $sourcePath = $script:ConfigPath
    if ($script:UseExampleFallback -and -not (Test-Path -LiteralPath $sourcePath)) {
        $sourcePath = Join-Path $PSScriptRoot 'config.example.json'
    }
    if (Test-Path -LiteralPath $sourcePath) {
        try {
            $raw = Get-Content -LiteralPath $sourcePath -Raw -Encoding UTF8 | ConvertFrom-Json
        } catch {
            Show-Msg "config.json is not valid JSON and could not be loaded:`n`n$($_.Exception.Message)`n`nThe editor will start with an empty config. Nothing is overwritten until you press Save (a .bak copy is made first)." 'OK' 'Error'
            $raw = $null
        }
        if ($raw) {
            foreach ($j in @($raw.sequential)) { if ($j) { $seq.Add((Convert-ToEdTask $j)) } }
            foreach ($j in @($raw.parallel))   { if ($j) { $par.Add((Convert-ToEdTask $j)) } }
            # ids: keep given ones, generate the rest (unique)
            $idMap = @{}
            foreach ($j in @(@($raw.sequential) + @($raw.parallel))) { }
            foreach ($t in (Get-AllTasks)) {
                if (-not $t.Id) { $t.Id = Get-UniqueId $t.Name $t }
            }
            if ($raw.PSObject.Properties['settings'] -and $raw.settings) {
                $script:Settings.hideConsole = [bool]$raw.settings.hideConsole
                if (Resolve-MediaFile $PSScriptRoot $raw.settings.backgroundImage -Background) { $script:Settings.backgroundImage = [string]$raw.settings.backgroundImage }
                $script:Settings.backgroundColor = [string]$raw.settings.backgroundColor
                if ($raw.settings.PSObject.Properties['autoStartSeconds'] -and $null -ne $raw.settings.autoStartSeconds) { $script:Settings.autoStartSeconds = [string]$raw.settings.autoStartSeconds }
                if ($raw.settings.PSObject.Properties['defaultPreset'] -and $raw.settings.defaultPreset) { $script:Settings.defaultPreset = [string]$raw.settings.defaultPreset }
                if ($raw.settings.PSObject.Properties['sequentialDelayMs'] -and $null -ne $raw.settings.sequentialDelayMs) { $script:Settings.sequentialDelayMs = [string]$raw.settings.sequentialDelayMs }
            }
            if ($raw.PSObject.Properties['presets'] -and $raw.presets) {
                $allIds = @(Get-AllTasks | ForEach-Object { $_.Id })
                foreach ($pj in @($raw.presets)) {
                    if (-not $pj -or -not $pj.name) { continue }
                    $p = New-Object EdPreset
                    $p.Name = [string]$pj.name
                    if ($pj.PSObject.Properties['description'] -and $pj.description) { $p.Description = [string]$pj.description }
                    foreach ($id in @($pj.tasks)) {
                        if (-not $id) { continue }
                        if ($allIds -contains [string]$id) { $p.Ids.Add([string]$id) }
                        else { $script:Orphans.Add("Preset '$($p.Name)': task id '$id' no longer exists and was dropped.") }
                    }
                    $presets.Add($p)
                }
            }
            $known = @('settings','presets','sequential','parallel')
            foreach ($p in $raw.PSObject.Properties) { if ($known -notcontains $p.Name) { $script:RawExtras[$p.Name] = $p.Value } }
        }
    }
    foreach ($t in (Get-AllTasks)) { Attach-TaskHandler $t }
    foreach ($p in $presets) { $p.add_PropertyChanged({ Set-Dirty; Refresh-PresetList }) }
    $script:Loading = $false
    $script:Dirty = ($script:Orphans.Count -gt 0)
}

# ---------------------------------------------------------------- save
function ConvertTo-CodeList([string]$text) {
    $out = @(); $bad = $false
    foreach ($p in ([string]$text -split '[,;\s]+' | Where-Object { $_ })) {
        $n = 0
        if ([int]::TryParse($p, [ref]$n)) { $out += $n } else { $bad = $true }
    }
    return @{ Codes = $out; Bad = $bad }
}
function ConvertTo-TaskObject($t) {
    $o = [ordered]@{}
    $o.id   = $t.Id
    $o.name = $t.Name
    $o.file = $t.File
    $o.type = $t.Type
    if (-not [string]::IsNullOrWhiteSpace($t.Args)) { $o.args = $t.Args.Trim() }
    $o.selected = [bool]$t.Selected
    if ($t.Ignore) { $o.ignoreExitCode = $true }
    if ($t.Hidden) { $o.hiddenWindow = $true }
    $c = ConvertTo-CodeList $t.Codes
    if ($c.Codes.Count -gt 0) { $o.successCodes = [object[]]$c.Codes }
    foreach ($k in $t.Extra.Keys) { $o[$k] = $t.Extra[$k] }
    return $o
}
function Get-ConfigJson {
    $auto = 30; $n = 0
    if ([int]::TryParse([string]$script:Settings.autoStartSeconds, [ref]$n) -and $n -ge 0) { $auto = [Math]::Min($n, 600) }
    $gap = 0L
    if ([long]::TryParse([string]$script:Settings.sequentialDelayMs, [ref]$gap) -and $gap -ge 0) { $gap = [Math]::Min($gap, 600000) } else { $gap = 0 }
    $names = @('Standard', 'Everything') + @($presets | ForEach-Object { $_.Name })
    $def = if ($names -contains $script:Settings.defaultPreset) { $script:Settings.defaultPreset } else { 'Standard' }

    $out = [ordered]@{}
    $out.settings = [ordered]@{ autoStartSeconds = $auto; sequentialDelayMs = [int]$gap; defaultPreset = $def; hideConsole = $script:Settings.hideConsole; backgroundColor = $script:Settings.backgroundColor; backgroundImage = $script:Settings.backgroundImage }
    $out.presets  = [object[]]@($presets | ForEach-Object {
        $p = [ordered]@{ name = $_.Name }
        if (-not [string]::IsNullOrWhiteSpace($_.Description)) { $p.description = $_.Description }
        $p.tasks = [object[]]@($_.Ids)
        $p
    })
    $out.sequential = [object[]]@($seq | ForEach-Object { ConvertTo-TaskObject $_ })
    $out.parallel   = [object[]]@($par | ForEach-Object { ConvertTo-TaskObject $_ })
    foreach ($k in $script:RawExtras.Keys) { $out[$k] = $script:RawExtras[$k] }
    $json = ConvertTo-Json -InputObject $out -Depth 8
    # keep the file readable: ConvertTo-Json escapes these characters needlessly
    $json = $json -replace '(?<!\\)\\u0027', "'" -replace '(?<!\\)\\u0026', '&' -replace '(?<!\\)\\u003c', '<' -replace '(?<!\\)\\u003e', '>'
    return $json
}
function Save-Config {
    $r = Get-Issues
    $errs = @($r | Where-Object { $_.Level -eq 'ERROR' }).Count
    if ($errs -gt 0 -and -not $script:Silent) {
        $a = Show-Msg "$errs error(s) were found (see the Check page). The launcher may refuse or skip these tasks.`n`nSave anyway?" 'YesNo' 'Warning'
        if ($a -ne 'Yes') { return $false }
    }
    try {
        $json = Get-ConfigJson
        if (Test-Path -LiteralPath $script:ConfigPath) { Copy-Item -LiteralPath $script:ConfigPath -Destination ($script:ConfigPath + '.bak') -Force }
        [IO.File]::WriteAllText($script:ConfigPath, $json, (New-Object Text.UTF8Encoding($false)))
        $script:Dirty = $false
        $script:Orphans.Clear()
        Update-SaveState
        return $true
    } catch {
        Show-Msg "Could not save the config:`n`n$($_.Exception.Message)" 'OK' 'Error'
        return $false
    }
}

# ---------------------------------------------------------------- validation
function Get-Issues {
    $r = New-Object System.Collections.Generic.List[object]
    function Add-Issue($lvl, $msg) { $i = New-Object IssueVm; $i.Level = $lvl; $i.Message = $msg; $r.Add($i) }
    $all = Get-AllTasks
    foreach ($o in $script:Orphans) { Add-Issue 'WARN' $o }
    foreach ($sec in @(@('Sequential', $seq), @('Parallel', $par))) {
        foreach ($t in $sec[1]) {
            $label = if ($t.Name) { "$($sec[0]) / $($t.Name)" } else { "$($sec[0]) / (no name)" }
            if ([string]::IsNullOrWhiteSpace($t.Name)) { Add-Issue 'ERROR' "$label`: name is empty." }
            if ([string]::IsNullOrWhiteSpace($t.File)) { Add-Issue 'ERROR' "$label`: file is empty." }
            elseif (-not (Resolve-MediaFile $script:Root $t.File)) { Add-Issue 'ERROR' "$label`: choose a relative file inside the launcher folder." }
            elseif (-not (Test-FileExists $t.File))    { Add-Issue 'WARN' "$label`: file not found -> $($t.File)" }
            if ($script:ValidTypes -notcontains $t.Type) { Add-Issue 'ERROR' "$label`: unknown type '$($t.Type)'." }
            elseif ($t.File -and [IO.Path]::GetExtension($t.File).TrimStart('.').ToLower() -ne $t.Type) {
                Add-Issue 'WARN' "$label`: type '$($t.Type)' does not match the file extension."
            }
            if ((ConvertTo-CodeList $t.Codes).Bad) { Add-Issue 'ERROR' "$label`: success codes must be numbers separated by commas." }
        }
    }
    foreach ($g in @($all | Group-Object Id | Where-Object { $_.Count -gt 1 })) { Add-Issue 'ERROR' "Duplicate task id '$($g.Name)'." }
    foreach ($g in @($all | Group-Object { $_.Name.Trim().ToLower() } | Where-Object { $_.Count -gt 1 -and $_.Name })) {
        Add-Issue 'WARN' "Two tasks are named '$($g.Group[0].Name)'."
    }
    $seen = @{}
    foreach ($p in $presets) {
        $n = $p.Name.Trim()
        if (-not $n) { Add-Issue 'ERROR' 'A preset has no name.'; continue }
        if ($script:ReservedPresets -contains $n) { Add-Issue 'ERROR' "Preset '$n': this name is reserved (built in)." }
        if ($seen.ContainsKey($n.ToLower())) { Add-Issue 'ERROR' "Preset '$n': duplicate name." }
        $seen[$n.ToLower()] = $true
        if ($p.Ids.Count -eq 0) { Add-Issue 'WARN' "Preset '$n' selects no tasks." }
    }
    $auto = 0
    if (-not [int]::TryParse([string]$script:Settings.autoStartSeconds, [ref]$auto) -or $auto -lt 0) {
        Add-Issue 'ERROR' "Settings: auto-start seconds must be a whole number, 0 or more."
    } elseif ($auto -gt 600) { Add-Issue 'WARN' 'Settings: auto-start is capped at 600 seconds.' }
    $gapCheck = 0L
    if (-not [long]::TryParse([string]$script:Settings.sequentialDelayMs, [ref]$gapCheck) -or $gapCheck -lt 0) {
        Add-Issue 'ERROR' 'Settings: delay between sequential tasks must be a whole number of milliseconds, 0 or more.'
    } elseif ($gapCheck -gt 600000) { Add-Issue 'WARN' 'Settings: delay between sequential tasks is capped at 600000 ms (10 minutes).' }
    $names = @('Standard', 'Everything') + @($presets | ForEach-Object { $_.Name })
    if ($names -notcontains $script:Settings.defaultPreset) { Add-Issue 'WARN' "Settings: default preset '$($script:Settings.defaultPreset)' does not exist - Standard will be used." }
    $nErr = @($r | Where-Object { $_.Level -eq 'ERROR' }).Count
    $nWarn = @($r | Where-Object { $_.Level -eq 'WARN' }).Count
    if ($nErr -eq 0 -and $nWarn -eq 0) { Add-Issue 'OK' "Everything looks good: $($all.Count) task(s), $($presets.Count) preset(s)." }
    return $r
}
function Show-Check {
    $issues.Clear()
    $list = Get-Issues
    foreach ($i in $list) { $issues.Add($i) }
    $nErr = @($list | Where-Object { $_.Level -eq 'ERROR' }).Count
    $nWarn = @($list | Where-Object { $_.Level -eq 'WARN' }).Count
    (Get-El 'CheckSub').Text = "$nErr error(s), $nWarn warning(s)"
}
(Get-El 'IssueList').ItemsSource = $issues
(Get-El 'RecheckBtn').add_Click({ Show-Check })

# ---------------------------------------------------------------- silent-switch detection (read-only, never runs the file)
# Knowledge is hard-coded below (engines = markers found inside the installer, vendors = known apps).
# To extend it, edit the JSON text in $script:InstallerDbJson.
$script:InstallerDbJson = @'
{
  "version": "2026-11-26",
  "about": "Knowledge base used by Config Editor > Detect silent switch. Edit freely: add engines (byte-string markers found inside the installer) and vendors (known apps). The editor reloads it every time you press Detect.",
  "sources": [
    "https://github.com/microsoft/winget-cli (ManifestCommon.cpp: default switches for Inno / NSIS / Burn / WiX / MSI)",
    "https://learn.microsoft.com/windows/package-manager/package/manifest",
    "https://jrsoftware.org/ishelp (Inno Setup command line)",
    "https://nsis.sourceforge.io/Docs/Chapter3.html (NSIS silent installers)",
    "https://docs.revenera.com/installshield/helplibrary/IHelpSetup_EXECmdLine.htm (InstallShield)",
    "https://docs.advancedinstaller.com/exe-setup-file.html (Advanced Installer)",
    "https://docs.firegiant.com/wix/tools/burn/ and Stack Overflow 44332496 (WiX Burn)",
    "https://doc.qt.io/qtinstallerframework/ifw-cli.html (Qt Installer Framework)",
    "https://www.indigorose.com/docs/suf/program_reference_command_line_options.htm (Setup Factory)",
    "https://olegscherbakov.github.io/7zSFX/configinfo.html (7-Zip SFX modules)",
    "https://documentation.help/WinRAR/HELPSFXSetup.htm (WinRAR SFX)",
    "https://ss64.com/nt/iexpress.html (IExpress)",
    "https://silentinstallhq.com (app-specific switches)",
    "https://mthorngaard.github.io/InstallScout-releases/docs/reference-en.html (engine overview)"
  ],
  "engines": [
    {
      "id": "inno", "name": "Inno Setup", "kind": "engine", "confidence": 0.95,
      "patterns": ["Inno Setup Setup Data", "InnoSetupLdrWindow", "JR.Inno.Setup"],
      "silent": "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-",
      "alternatives": ["/SILENT /SUPPRESSMSGBOXES /NORESTART /SP-"],
      "note": "Extras: /DIR=\"C:\\path\" changes the install folder, /LOG=\"file.log\" writes a log, /MERGETASKS=\"!desktopicon\" toggles tasks. Inno shows its own switch list in a message box when run with /?."
    },
    {
      "id": "nsis", "name": "NSIS (Nullsoft)", "kind": "engine", "confidence": 0.90,
      "patterns": ["Nullsoft Install System", "NullsoftInst"],
      "silent": "/S",
      "alternatives": [],
      "note": "NSIS switches are case-sensitive (/S, not /s). /D=C:\\path (install folder) must be the LAST argument and must not be quoted. /NCRC skips the integrity check."
    },
    {
      "id": "burn", "name": "WiX Burn bundle", "kind": "engine", "confidence": 0.93,
      "patterns": [".wixburn", "WixBundleManifest", "WixBundleUpdate"],
      "silent": "/quiet /norestart",
      "alternatives": ["/passive /norestart"],
      "note": "/passive shows a progress bar only. /log \"file.log\" writes a log. /layout \"folder\" copies everything for offline use. /? or /help opens the bundle's help window."
    },
    {
      "id": "advanced-installer", "name": "Advanced Installer", "kind": "engine", "confidence": 0.92,
      "patterns": ["Advanced Installer", "Caphyon"],
      "silent": "/exenoui /qn /norestart",
      "alternatives": ["/exenoui /passive /qn"],
      "note": "A bootstrapper around an MSI: /exenoui silences the bootstrapper and /qn silences the MSI - you need both, and the bootstrapper's switches must come first. /S and /VERYSILENT do not work here. /extract \"existing folder\" unpacks the MSI."
    },
    {
      "id": "installshield", "name": "InstallShield", "kind": "engine", "confidence": 0.78,
      "patterns": ["InstallShield", "ISSetup"],
      "silent": "/s /v\"/qn /norestart\"",
      "alternatives": ["/s /v\"/qb /norestart\"", "/s /f1\"C:\\path\\setup.iss\""],
      "note": "Basic MSI projects: /s hides the launcher and /v\"...\" passes switches to the MSI. InstallScript projects need a response file instead: record once with setup.exe /r /f1\"C:\\path\\setup.iss\", then install with /s /f1\"C:\\path\\setup.iss\" (use an absolute path)."
    },
    {
      "id": "wise", "name": "Wise Installer", "kind": "engine", "confidence": 0.65,
      "patterns": ["WiseMain", "Wise Installation Wizard"],
      "silent": "/s", "alternatives": [],
      "note": "Old Wise setups: /s is silent."
    },
    {
      "id": "installaware", "name": "InstallAware", "kind": "engine", "confidence": 0.80,
      "patterns": ["InstallAware"],
      "silent": "/s", "alternatives": [],
      "note": "InstallAware: /s is silent."
    },
    {
      "id": "setupfactory", "name": "Setup Factory", "kind": "engine", "confidence": 0.75,
      "patterns": ["Setup Factory", "Indigo Rose"],
      "silent": "/S", "alternatives": ["/S:\"C:\\path\\vars.ini\""],
      "note": "Works only if the publisher enabled 'silent/unattended install' in the project. /S:file.ini can pass session variables."
    },
    {
      "id": "install4j", "name": "install4j", "kind": "engine", "confidence": 0.85,
      "patterns": ["install4j", "ej-technologies"],
      "silent": "-q", "alternatives": ["-q -console"],
      "note": "-q = quiet (unattended). -varfile \"file.varfile\" supplies answers."
    },
    {
      "id": "bitrock", "name": "BitRock InstallBuilder", "kind": "engine", "confidence": 0.88,
      "patterns": ["BitRock", "InstallBuilder"],
      "silent": "--mode unattended --unattendedmodeui none", "alternatives": ["--mode unattended"],
      "note": "--prefix \"C:\\path\" sets the install folder."
    },
    {
      "id": "qt-ifw", "name": "Qt Installer Framework", "kind": "engine", "confidence": 0.80,
      "patterns": ["QtInstallerFramework", "IFW_"],
      "silent": "--accept-licenses --default-answer --confirm-command install",
      "alternatives": ["--confirm-command install"],
      "note": "From the Qt IFW docs: runs headless in text mode with no questions. Add --root \"C:\\path\" for the folder. Run it with --help for the options of this specific installer."
    },
    {
      "id": "squirrel", "name": "Squirrel", "kind": "engine", "confidence": 0.72,
      "patterns": ["Squirrel.Windows", "SquirrelSetup"],
      "silent": "--silent", "alternatives": ["-s"],
      "note": "Squirrel installs per user (into AppData) and cannot install for all users."
    },
    {
      "id": "sfx-7z", "name": "7-Zip SFX wrapper", "kind": "wrapper", "confidence": 0.85,
      "patterns": [";!@Install@!UTF-8!"],
      "forwardsArgs": "yes",
      "silent": "-y", "alternatives": ["-gm2"],
      "note": "The real installer is packed inside. 7-Zip SFX modules pass your command-line arguments on to the program in the SFX config (RunProgram / ExecuteFile), so the INNER installer's switches are the ones to use. -y and -gm2 only silence the extraction step."
    },
    {
      "id": "sfx-winrar", "name": "WinRAR SFX wrapper", "kind": "wrapper", "confidence": 0.70,
      "patterns": ["WinRAR self-extracting", "WinRAR SFX"],
      "forwardsArgs": "maybe",
      "silent": "", "alternatives": [],
      "note": "The real installer is packed inside. The SFX is silent only if the archive comment has Silent=1; arguments reach the inner setup only if its Setup= line contains %sfxcmd%. Check the archive comment (open the exe in 7-Zip or WinRAR)."
    },
    {
      "id": "sfx-iexpress", "name": "IExpress wrapper", "kind": "wrapper", "confidence": 0.80,
      "patterns": ["IEXPRESS", "WEXTRACT", "Wextract", "Win32 Cabinet Self-Extractor"],
      "forwardsArgs": "compose-c",
      "silent": "/Q:A /R:N", "alternatives": ["/Q /R:N"],
      "note": "/Q:A = no prompts, /R:N = never restart. To pass switches to the inner setup use /C:\"setup.exe /s\" (it replaces the install command stored in the package). /T:\"folder\" /C only extracts."
    }
  ],
  "vendors": [
    {
      "id": "mozilla", "name": "Mozilla (Firefox / Thunderbird)", "match": "(?i)mozilla|firefox|thunderbird",
      "silent": "/S", "alternatives": ["-ms"],
      "note": "Mozilla's full installers are a 7-Zip SFX around an NSIS setup; /S is the silent switch (-ms is the older form). Optional: /InstallDirectoryPath=\"C:\\path\", /TaskbarShortcut=false, /DesktopShortcut=false."
    },
    {
      "id": "adobe-reader", "name": "Adobe Acrobat / Reader DC", "match": "(?i)AcroRdrDC|Acrobat.?Reader|Adobe Reader",
      "silent": "/sAll /rs /msi EULA_ACCEPT=YES", "alternatives": [],
      "note": "Adobe's documented unattended line (silentinstallhq). /rs = suppress reboot."
    },
    {
      "id": "java", "name": "Java (Oracle JRE/JDK)", "match": "(?i)^(jre|jdk)-|Java\\(TM\\)|Oracle.*Java",
      "silent": "/s", "alternatives": ["INSTALL_SILENT=1"],
      "note": "Oracle Java EXE installers: /s, or INSTALL_SILENT=1."
    },
    {
      "id": "7zip", "name": "7-Zip", "match": "(?i)(^|\\s)7z\\d|7-Zip",
      "silent": "/S", "alternatives": [],
      "note": "NSIS-style installer: /S is silent, /D=C:\\path sets the folder (last argument, unquoted)."
    },
    {
      "id": "winrar", "name": "WinRAR", "match": "(?i)winrar|rarlab",
      "silent": "/S", "alternatives": [],
      "note": "WinRAR installer: /S is silent, /D=C:\\path sets the folder."
    }
  ]
}
'@
$script:InstallerDb = $null
function Get-InstallerDb {
    if (-not $script:InstallerDb) { $script:InstallerDb = $script:InstallerDbJson | ConvertFrom-Json }
    return $script:InstallerDb
}

function Read-FileStrings([string]$path) {
    # head + tail of the file as Latin-1 text (byte-for-byte), enough to see installer stubs and trailers
    $head = 4MB; $tail = 1MB
    $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
    try {
        $len = $fs.Length
        $n = [int][Math]::Min($len, $head)
        $buf = New-Object byte[] $n
        [void]$fs.Read($buf, 0, $n)
        $enc = [Text.Encoding]::GetEncoding(28591)
        $text = $enc.GetString($buf)
        if ($len -gt ($head + $tail)) {
            $fs.Seek(-$tail, 'End') | Out-Null
            $buf2 = New-Object byte[] $tail
            [void]$fs.Read($buf2, 0, $tail)
            $text += $enc.GetString($buf2)
        }
        return $text
    } finally { $fs.Close() }
}
function Test-TextHas([string]$text, [string]$pattern) {
    if ($text.IndexOf($pattern, [StringComparison]::Ordinal) -ge 0) { return $true }
    $wide = ($pattern.ToCharArray() -join [string][char]0)          # the same text stored as UTF-16
    return ($text.IndexOf($wide, [StringComparison]::Ordinal) -ge 0)
}
function Get-PeSubsystem([string]$path) {
    # 2 = GUI program, 3 = console program (0 = unknown)
    try {
        $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
        try {
            $b = New-Object byte[] 64
            [void]$fs.Read($b, 0, 64)
            $pe = [BitConverter]::ToInt32($b, 60)
            $fs.Seek($pe + 24 + 68, 'Begin') | Out-Null
            $s = New-Object byte[] 2
            [void]$fs.Read($s, 0, 2)
            return [int][BitConverter]::ToUInt16($s, 0)
        } finally { $fs.Close() }
    } catch { return 0 }
}
function Get-MsiProperties([string]$path) {
    $props = [ordered]@{}
    $inst = $null; $db = $null; $view = $null
    try {
        $inst = New-Object -ComObject WindowsInstaller.Installer
        $db = $inst.GetType().InvokeMember('OpenDatabase', 'InvokeMethod', $null, $inst, @($path, 0))
        $view = $db.GetType().InvokeMember('OpenView', 'InvokeMethod', $null, $db, @('SELECT `Property`, `Value` FROM `Property`'))
        [void]$view.GetType().InvokeMember('Execute', 'InvokeMethod', $null, $view, $null)
        while ($true) {
            $rec = $view.GetType().InvokeMember('Fetch', 'InvokeMethod', $null, $view, $null)
            if ($null -eq $rec) { break }
            $k = $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, @(1))
            $v = $rec.GetType().InvokeMember('StringData', 'GetProperty', $null, $rec, @(2))
            $props[$k] = $v
        }
        [void]$view.GetType().InvokeMember('Close', 'InvokeMethod', $null, $view, $null)
    } finally {
        foreach ($o in @($view, $db, $inst)) { if ($o) { try { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($o) } catch { } } }
    }
    return $props
}

# ---- wrappers: look inside with 7-Zip (list + extract ONE file to %TEMP%, never run)
function Get-SevenZip {
    $c = @(
        (Join-Path $script:Root '7z.exe'), (Join-Path $script:Root 'Tools\7z.exe'),
        (Join-Path $env:ProgramFiles '7-Zip\7z.exe'), (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
    )
    foreach ($k in 'HKLM:\SOFTWARE\7-Zip', 'HKLM:\SOFTWARE\WOW6432Node\7-Zip') {
        try { $d = (Get-ItemProperty $k -ErrorAction Stop).Path; if ($d) { $c += (Join-Path $d '7z.exe') } } catch { }
    }
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $p } }
    $g = Get-Command 7z.exe -ErrorAction SilentlyContinue
    if ($g) { return $g.Source }
    return $null
}
function Get-SfxEntries([string]$z, [string]$file) {
    $entries = @()
    try { $lines = & $z l -slt -ba $file 2>$null } catch { return @() }
    $cur = @{}
    foreach ($ln in @($lines) + @('')) {
        if ([string]::IsNullOrWhiteSpace($ln)) {
            if ($cur.ContainsKey('Path') -and $cur['Folder'] -ne '+') {
                $sz = 0L; [void][long]::TryParse([string]$cur['Size'], [ref]$sz)
                $entries += [pscustomobject]@{ Path = [string]$cur['Path']; Size = $sz }
            }
            $cur = @{}
        } elseif ($ln -match '^(\w[\w ]*?) = (.*)$') { $cur[$Matches[1]] = $Matches[2] }
    }
    return $entries
}
function Get-InnerInstaller([string]$file) {
    # returns @{ Name; Path; TempDir } for the most likely inner installer, or $null
    $z = Get-SevenZip; if (-not $z) { return $null }
    $entries = @(Get-SfxEntries $z $file | Where-Object { $_.Path -match '(?i)\.(exe|msi)$' -and $_.Path -notmatch '(?i)(uninst|unins\d|vcredist|dotnet|crashreport|updater)' })
    if ($entries.Count -eq 0) { return $null }
    $rank = {
        param($e)
        $leaf = [IO.Path]::GetFileName($e.Path)
        if ($leaf -match '(?i)^setup.*\.exe$') { return 0 }
        if ($leaf -match '(?i)^(install|installer).*\.exe$') { return 1 }
        if ($leaf -match '(?i)\.msi$') { return 2 }
        return 3
    }
    $pick = $entries | Sort-Object @{ Expression = { & $rank $_ } }, @{ Expression = { $_.Size }; Descending = $true } | Select-Object -First 1
    $tmp = Join-Path $env:TEMP ('cfgedit_sfx_' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try { & $z e -y "-o$tmp" $file $pick.Path 2>$null | Out-Null } catch { }
    $out = Join-Path $tmp ([IO.Path]::GetFileName($pick.Path))
    if (-not (Test-Path -LiteralPath $out)) { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; return $null }
    return @{ Name = [IO.Path]::GetFileName($pick.Path); Path = $out; TempDir = $tmp }
}
function Get-SfxConfigText([string]$text) {
    $a = $text.IndexOf(';!@Install@!UTF-8!', [StringComparison]::Ordinal)
    if ($a -lt 0) { return '' }
    $b = $text.IndexOf(';!@InstallEnd@!', $a, [StringComparison]::Ordinal)
    if ($b -lt 0 -or ($b - $a) -gt 4000) { return '' }
    $cfg = [Text.Encoding]::UTF8.GetString([Text.Encoding]::GetEncoding(28591).GetBytes($text.Substring($a, $b - $a)))
    $keep = @($cfg -split "`r?`n" | Where-Object { $_ -match '^\s*(RunProgram|ExecuteFile|ExecuteParameters|AutoInstall|GUIMode|MiscFlags|Title)\s*=' } | ForEach-Object { $_.Trim() })
    return ($keep -join "`n")
}

function Add-Unique($list, [string]$s) { if ($s -and ($list -notcontains $s)) { [void]$list.Add($s) } }

function Get-InstallerInfo([string]$path, [int]$Depth = 0) {
    $r = [ordered]@{ Title = ''; Info = ''; Suggestions = @(); Note = '' }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $r.Title = 'File not found'; $r.Info = $path; return $r }
    $ext = [IO.Path]::GetExtension($path).TrimStart('.').ToLower()

    if ($ext -eq 'msi') {
        $r.Title = 'Windows Installer package (MSI)'
        try {
            $p = Get-MsiProperties $path
            $r.Info = (@($p['ProductName'], $p['ProductVersion'], $p['Manufacturer']) | Where-Object { $_ }) -join '  |  '
            $pub = @($p.Keys | Where-Object { $_ -cmatch '^[A-Z][A-Z0-9_]+$' -and $_ -notin @('SecureCustomProperties') } | Select-Object -First 12)
            $sugg = @('/qn')
            if (-not $p.Contains('ALLUSERS')) { $sugg += '/qn ALLUSERS=1' }
            $sugg += '/qb'
            $r.Suggestions = $sugg
            $notes = @('The launcher adds /norestart and a verbose log by itself. /qn = fully silent, /qb = progress bar only.')
            if ($p.Contains('ALLUSERS') -and $p['ALLUSERS']) { $notes += "ALLUSERS=$($p['ALLUSERS']) is set inside the package." }
            if ($pub.Count -gt 0) { $notes += 'Public properties you can set (PROPERTY=value): ' + ($pub -join ', ') }
            $r.Note = $notes -join "`n"
        } catch {
            $r.Suggestions = @('/qn', '/qb')
            $r.Note = "Could not read the package properties ($($_.Exception.Message)). /qn is the standard silent switch."
        }
        return $r
    }
    if ($ext -eq 'reg') { $r.Title = 'Registry file'; $r.Info = 'Imported silently with regedit /s - no arguments needed.'; return $r }
    if ($ext -eq 'cmd') { $r.Title = 'Command script'; $r.Info = 'Runs directly from its folder. The CMD task does not forward configured arguments.'; return $r }
    if ($ext -eq 'bat') { $r.Title = 'Batch script'; $r.Info = 'Runs through cmd.exe - arguments are passed to your script as %1, %2 ...'; return $r }
    if ($ext -eq 'msix' -or $ext -eq 'appx') { $r.Title = 'MSIX / AppX package'; $r.Info = 'Not supported by the launcher task types. Install with PowerShell: Add-AppxPackage -Path "file".'; return $r }
    if ($ext -ne 'exe') { $r.Title = "Unsupported file type '.$ext'"; return $r }

    try { $text = Read-FileStrings $path } catch { $r.Title = 'Could not read the file'; $r.Info = $_.Exception.Message; return $r }
    $vi = $null
    try {
        $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($path)
        $r.Info = (@($vi.ProductName, $vi.FileVersion, $vi.CompanyName) | ForEach-Object { if ($_) { $_.Trim() } } | Where-Object { $_ }) -join '  |  '
    } catch { }

    $db = Get-InstallerDb
    $sugg = New-Object System.Collections.Generic.List[string]
    $notes = New-Object System.Collections.Generic.List[string]
    $titleParts = @()

    # 2) installer engine / wrapper (first marker found)
    $engine = $null
    foreach ($e in @($db.engines)) {
        foreach ($pat in @($e.patterns)) { if ($pat -and (Test-TextHas $text ([string]$pat))) { $engine = $e; break } }
        if ($engine) { break }
    }

    # 1) known app (by file name / product / company)
    $hay = (@([IO.Path]::GetFileName($path), $vi.ProductName, $vi.CompanyName, $vi.FileDescription) | Where-Object { $_ }) -join ' | '
    foreach ($v in @($db.vendors)) {
        # the SFX stub of a wrapper carries the 7-Zip / WinRAR version info - that is not the app inside
        if ($engine -and $engine.kind -eq 'wrapper' -and $v.id -in @('7zip', 'winrar')) { continue }
        if ($v.match -and $hay -match $v.match) {
            $titleParts += "Known app: $($v.name)"
            Add-Unique $sugg $v.silent
            foreach ($a in @($v.alternatives)) { Add-Unique $sugg $a }
            if ($v.note) { [void]$notes.Add($v.note) }
            break
        }
    }

    if ($engine -and $engine.kind -ne 'wrapper') {
        $pct = [int]([double]$engine.confidence * 100)
        $titleParts += "Detected: $($engine.name) ($pct% sure)"
        Add-Unique $sugg ([string]$engine.silent)
        foreach ($a in @($engine.alternatives)) { Add-Unique $sugg ([string]$a) }
        if ($engine.note) { [void]$notes.Add([string]$engine.note) }
    }
    elseif ($engine) {
        $pct = [int]([double]$engine.confidence * 100)
        $titleParts += "Detected: $($engine.name) ($pct% sure)"
        $cfg = if ($engine.id -eq 'sfx-7z') { Get-SfxConfigText $text } else { '' }
        $inner = $null
        if ($Depth -lt 1) { $inner = Get-InnerInstaller $path }
        if ($inner) {
            try {
                $ir = Get-InstallerInfo $inner.Path 1
                $titleParts += "inside: $($inner.Name) -> $($ir.Title)"
                $innerSugg = @($ir.Suggestions)
                $innerExt = [IO.Path]::GetExtension($inner.Name).TrimStart('.').ToLower()
                switch ([string]$engine.forwardsArgs) {
                    'compose-c' {
                        foreach ($s in $innerSugg) {
                            $cmd = if ($innerExt -eq 'msi') { "msiexec /i $($inner.Name) $s" } else { "$($inner.Name) $s" }
                            Add-Unique $sugg ("/Q:A /C:`"$cmd`" /R:N")
                        }
                    }
                    default { foreach ($s in $innerSugg) { Add-Unique $sugg $s } }
                }
                if ($ir.Note) { [void]$notes.Add("Inner installer: " + $ir.Note) }
            } finally { Remove-Item -LiteralPath $inner.TempDir -Recurse -Force -ErrorAction SilentlyContinue }
        } elseif ($Depth -lt 1) {
            if (-not (Get-SevenZip)) { [void]$notes.Add('Install 7-Zip (or drop 7z.exe next to the editor) and the editor can look inside this wrapper to find the real installer.') }
            else { [void]$notes.Add('7-Zip could not open this wrapper (or found no setup inside).') }
        }
        if ($engine.silent) { Add-Unique $sugg ([string]$engine.silent) }
        foreach ($a in @($engine.alternatives)) { Add-Unique $sugg ([string]$a) }
        if ($engine.note) { [void]$notes.Add([string]$engine.note) }
        if ($cfg) { [void]$notes.Add("SFX config in this file:`n$cfg") }
    }

    if ($titleParts.Count -eq 0) {
        $r.Title = 'Unknown installer type'
        foreach ($g in '/S', '/silent', '/quiet', '/qn') { Add-Unique $sugg $g }
        [void]$notes.Add('No known installer framework or app was found, so these are only guesses (there is no way to know without running it). Try the /? and /help buttons to see what the installer says, and test on a spare PC or VM before trusting them.')
    } else {
        $r.Title = $titleParts -join "`n"
    }
    $r.Suggestions = @($sugg)
    $r.Note = $notes -join "`n`n"
    return $r
}

function Show-DetectResult($item, $res, [bool]$append = $false, [string]$helpText = '') {
    $panel = Get-El 'DetectPanel'
    (Get-El 'DetectTitle').Text = $res.Title
    $info = Get-El 'DetectInfo'; $info.Text = $res.Info; $info.Visibility = if ($res.Info) { 'Visible' } else { 'Collapsed' }
    $note = Get-El 'DetectNote'; $note.Text = $res.Note; $note.Visibility = if ($res.Note) { 'Visible' } else { 'Collapsed' }
    $ho = Get-El 'HelpOutput'; $ho.Text = $helpText; $ho.Visibility = if ($helpText) { 'Visible' } else { 'Collapsed' }
    $chips = Get-El 'DetectChips'
    $chips.Children.Clear()
    foreach ($s in $res.Suggestions) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $win.FindResource('Outline')
        $tb = New-Object Windows.Controls.TextBlock
        $tb.Text = $s; $tb.TextWrapping = 'Wrap'; $tb.FontSize = 12
        $tb.FontFamily = New-Object Windows.Media.FontFamily('Cascadia Mono, Consolas')
        $b.Content = $tb
        $b.Tag = $s
        $b.Margin = '0,0,8,6'
        $b.MaxWidth = 340   # long switch lists wrap instead of being cut off
        if ($append) {
            $b.ToolTip = 'Click to ADD this switch to the arguments'
            $b.add_Click({ param($sn, $ea)
                $it = (Get-El 'TaskListBox').SelectedItem
                if ($it) { $cur = ([string]$it.Args).Trim(); $it.Args = (@($cur, [string]$sn.Tag) | Where-Object { $_ }) -join ' ' }
            })
        } else {
            $b.ToolTip = 'Click to use these arguments'
            $b.add_Click({ param($sn, $ea) $it = (Get-El 'TaskListBox').SelectedItem; if ($it) { $it.Args = [string]$sn.Tag } })
        }
        [void]$chips.Children.Add($b)
    }
    $chips.Visibility = if ($res.Suggestions.Count -gt 0) { 'Visible' } else { 'Collapsed' }
    $panel.Visibility = 'Visible'
}
function Get-ItemFullPath($item) {
    return (Resolve-MediaFile $script:Root $item.File)
}
function Run-Detect {
    $item = (Get-El 'TaskListBox').SelectedItem
    if (-not $item) { return }
    $path = Get-ItemFullPath $item
    if (!$path) { Show-Msg 'Choose a package inside the launcher folder.' 'OK' 'Warning'; return }
    $win.Cursor = [Windows.Input.Cursors]::Wait
    try { $res = Get-InstallerInfo $path } finally { $win.Cursor = $null }
    Show-DetectResult $item $res
}
(Get-El 'DetectBtn').add_Click({ Run-Detect })

# ---- "Run with /?" : really RUNS the file in a separate terminal window, then reads what it printed
$script:Probe = $null
$script:ProbeTimer = New-Object Windows.Threading.DispatcherTimer
$script:ProbeTimer.Interval = [TimeSpan]::FromMilliseconds(600)
$script:ProbeTimer.add_Tick({
    $p = $script:Probe
    if (-not $p) { $script:ProbeTimer.Stop(); return }
    if (-not $p.Proc.HasExited) { return }
    $script:ProbeTimer.Stop()
    $script:Probe = $null
    Complete-HelpProbe $p
})
function Complete-HelpProbe($p) {
    $text = ''
    if (Test-Path -LiteralPath $p.Out) { $text = (Get-Content -LiteralPath $p.Out -Raw -Encoding UTF8 -ErrorAction SilentlyContinue) }
    Remove-Item -LiteralPath $p.Out, $p.Runner -Force -ErrorAction SilentlyContinue
    $text = [string]$text
    # switches mentioned in the help text; the "silent-looking" ones become clickable chips
    $names = 'silent|verysilent|quiet|q|qn|qb|passive|unattended|norestart|suppressmsgboxes|s|sall|nogui|noui|headless|hide|exenoui|accept-licenses|default-answer|confirm-command|mode|sp-'
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($m in [regex]::Matches($text, '(?<![\w/\\])(/|--?)([A-Za-z][\w\-]*)(=[^\s]*)?')) {
        $n = $m.Groups[2].Value
        if ($n -imatch "^($names)$") { Add-Unique $found ($m.Groups[1].Value + $n) }
    }
    $res = [ordered]@{ Title = ''; Info = ''; Suggestions = @($found | Select-Object -First 12); Note = '' }
    if ($text.Trim().Length -eq 0) {
        $res.Title = "No text from '$($p.Switch)'"
        $res.Note = 'This installer prints nothing to a console (most GUI setups show a message box or window instead, or ignore the switch). Read the window that appeared, if any. If the setup actually started installing, close it.'
        Show-DetectResult $null $res $true ''
    } else {
        $res.Title = "Output of '$($p.Switch)'"
        $res.Note = if ($found.Count -gt 0) { 'Silent-looking switches found in the text are listed above; click one to ADD it to the arguments. Always read the full text below.' } else { 'No silent-looking switch was recognised automatically - read the text below.' }
        if ($text.Length -gt 6000) { $text = $text.Substring(0, 6000) + "`n..." }
        Show-DetectResult $null $res $true $text.TrimEnd()
    }
}
function Start-HelpProbe([string]$switch) {
    $item = (Get-El 'TaskListBox').SelectedItem
    if (-not $item) { return }
    if ($script:Probe) { Show-Msg 'A help probe is still open. Close its terminal window first.' 'OK' 'Information'; return }
    $path = Get-ItemFullPath $item
    if (!$path) { Show-Msg 'Choose a package inside the launcher folder.' 'OK' 'Warning'; return }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or [IO.Path]::GetExtension($path).ToLower() -ne '.exe') {
        Show-Msg 'This works for an existing .exe file only.' 'OK' 'Information'; return
    }
    $a = Show-Msg ("This will RUN the file with '$switch':`n`n$path`n`nSome installers ignore unknown switches and start the real setup, or open a window. If a setup window opens, CLOSE it (do not click Install).`n`nContinue?") 'YesNo' 'Warning'
    if ($a -ne 'Yes') { return }
    $id = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $out = Join-Path $env:TEMP "cfgedit_help_$id.txt"
    $runner = Join-Path $env:TEMP "cfgedit_help_$id.ps1"
    $q = $path.Replace("'", "''")
    $gui = ((Get-PeSubsystem $path) -ne 3)
    $body = New-Object System.Collections.Generic.List[string]
    $body.Add("`$Host.UI.RawUI.WindowTitle = 'Installer help probe'")
    $body.Add("Write-Host 'Running: $q $switch' -ForegroundColor Cyan")
    $body.Add("Write-Host 'If an installer window opens, close it - do NOT click Install.' -ForegroundColor Yellow")
    $body.Add("Write-Host ''")
    if ($gui) {
        $body.Add("Write-Host '(This is a windowed program: it prints nothing here. Read the window it opens, then close that window.)' -ForegroundColor DarkGray")
        $body.Add("`$p = Start-Process -FilePath '$q' -ArgumentList '$switch' -PassThru")
        $body.Add("`$p.WaitForExit()")
        $body.Add("Write-Host ('Exit code: ' + `$p.ExitCode)")
        $body.Add("Set-Content -LiteralPath '$($out.Replace("'", "''"))' -Value '' -Encoding UTF8")
    } else {
        $body.Add("& '$q' $switch 2>&1 | Tee-Object -FilePath '$($out.Replace("'", "''"))'")
        $body.Add("Write-Host ''")
        $body.Add("Write-Host ('Exit code: ' + `$LASTEXITCODE)")
    }
    $body.Add("Write-Host ''")
    $body.Add("Read-Host 'Press Enter to close this window (the editor reads the output when you do)'")
    [IO.File]::WriteAllLines($runner, $body, (New-Object Text.UTF8Encoding($true)))
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$runner`"") -WorkingDirectory (Split-Path $path) -PassThru
    $script:Probe = @{ Proc = $proc; Out = $out; Runner = $runner; Switch = $switch }
    $script:ProbeTimer.Start()
    $res = [ordered]@{ Title = "Waiting for the terminal ('$switch')..."; Info = ''; Suggestions = @(); Note = 'Read the terminal window, close any installer window that opened, then press Enter in the terminal. The output is shown here afterwards.' }
    Show-DetectResult $item $res $true ''
}
(Get-El 'HelpQBtn').add_Click({ Start-HelpProbe '/?' })
(Get-El 'HelpHBtn').add_Click({ Start-HelpProbe '/help' })

# ---------------------------------------------------------------- Tasks page
$lb = Get-El 'TaskListBox'
$typeBar = Get-El 'TypeBar'
$script:TypeButtons = @{}
$script:SyncingType = $false
foreach ($ty in $script:ValidTypes) {
    $rb = New-Object Windows.Controls.RadioButton
    $rb.Style = $win.FindResource('Seg'); $rb.Content = $ty.ToUpper(); $rb.Tag = $ty; $rb.GroupName = 'tasktype'
    $rb.add_Checked({ param($s, $e)
        if ($script:SyncingType) { return }
        $item = (Get-El 'TaskListBox').SelectedItem
        if ($item) { $item.Type = [string]$s.Tag; Update-TypeHint $item }
    })
    [void]$typeBar.Children.Add($rb)
    $script:TypeButtons[$ty] = $rb
}
function Update-TypeHint($item) {
    $h = switch ($item.Type) {
        'reg' { 'Silent registry import (regedit /s).' }
        'exe' { 'Runs the installer; put silent switches in Arguments (e.g. /S).' }
        'msi' { 'msiexec /i - the launcher adds /norestart and an install log automatically.' }
        'bat' { 'Batch file run through cmd.exe.' }
        'cmd' { 'CMD script run from its own folder.' }
        default { '' }
    }
    (Get-El 'TypeHint').Text = $h
    (Get-El 'HiddenToggle').IsEnabled = ($item.Type -eq 'bat' -or $item.Type -eq 'cmd')
}
function Update-FileState($item) {
    $fs = Get-El 'FileState'
    if (-not $item.File) { $fs.Text = 'No file selected.'; $fs.Foreground = $win.FindResource('TextMuted') }
    elseif ($item.Missing) { $fs.Text = 'File not found next to the launcher.'; $fs.Foreground = $win.FindResource('Warn') }
    else { $fs.Text = 'File found.'; $fs.Foreground = $win.FindResource('Ok') }
}
function Update-TasksHeader {
    (Get-El 'TabSeq').Content = "Sequential   $($seq.Count)"
    (Get-El 'TabPar').Content = "Parallel   $($par.Count)"
    (Get-El 'TasksSub').Text = if ((Get-El 'TabSeq').IsChecked) { 'Sequential tasks run one after another, in this order.' } else { 'Parallel tasks all start together, after the sequential ones.' }
}
function Get-CurList { if ((Get-El 'TabSeq').IsChecked) { return ,$seq } else { return ,$par } }   # the comma stops PowerShell from unrolling the collection

$script:lastDetail = $null
function Show-Detail {
    $item = $lb.SelectedItem
    $form = Get-El 'DetailForm'; $empty = Get-El 'DetailEmpty'; $scroll = Get-El 'DetailScroll'
    if ($script:lastDetail) { try { $script:lastDetail.remove_PropertyChanged($script:detailHandler) } catch { } }
    $script:lastDetail = $null
    (Get-El 'DetectPanel').Visibility = 'Collapsed'
    if (-not $item) {
        $scroll.Visibility = 'Collapsed'; $empty.Visibility = 'Visible'
        return
    }
    $scroll.Visibility = 'Visible'; $empty.Visibility = 'Collapsed'
    $form.DataContext = $item
    $script:SyncingType = $true
    foreach ($k in $script:TypeButtons.Keys) { $script:TypeButtons[$k].IsChecked = ($k -eq $item.Type) }
    $script:SyncingType = $false
    Update-TypeHint $item
    Update-FileState $item
    (Get-El 'IdText').Text = "id: $($item.Id)  (used by presets, never changes when you rename the task)"
    $script:detailHandler = { param($s, $e) if ($e.PropertyName -in 'File', 'Missing') { Update-FileState $s } }
    $item.add_PropertyChanged($script:detailHandler)
    $script:lastDetail = $item
}
$lb.add_SelectionChanged({ Show-Detail })

function Switch-TaskTab {
    $lb.ItemsSource = Get-CurList
    Update-TasksHeader
    if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 } else { Show-Detail }
}
(Get-El 'TabSeq').add_Checked({ Switch-TaskTab })
(Get-El 'TabPar').add_Checked({ Switch-TaskTab })

function Select-Task($item) {
    $lb.SelectedItem = $item
    if ($item) { $lb.ScrollIntoView($item) }
}
(Get-El 'TaskAdd').add_Click({
    $t = New-Object EdTask
    $t.Name = 'New task'; $t.Type = 'exe'; $t.Selected = $true
    $t.Id = Get-UniqueId 'new-task'
    Attach-TaskHandler $t
    (Get-CurList).Add($t)
    Set-Dirty; Update-TasksHeader
    Select-Task $t
    $n = Get-El 'FName'; $n.Focus() | Out-Null; $n.SelectAll()
})
(Get-El 'TaskDup').add_Click({
    $src = $lb.SelectedItem; if (-not $src) { return }
    $t = New-Object EdTask
    $t.Name = "$($src.Name) (copy)"; $t.File = $src.File; $t.Type = $src.Type; $t.Args = $src.Args; $t.Codes = $src.Codes
    $t.Selected = $src.Selected; $t.Ignore = $src.Ignore; $t.Hidden = $src.Hidden
    foreach ($k in $src.Extra.Keys) { $t.Extra[$k] = $src.Extra[$k] }
    $t.Id = Get-UniqueId $t.Name
    $t.Missing = -not (Test-FileExists $t.File)
    Attach-TaskHandler $t
    $list = Get-CurList
    $list.Insert($list.IndexOf($src) + 1, $t)
    Set-Dirty; Update-TasksHeader
    Select-Task $t
})
function Remove-SelectedTask {
    $item = $lb.SelectedItem; if (-not $item) { return }
    if (-not $script:Silent) {
        $a = Show-Msg "Delete '$($item.Name)'?`n`nIt will also be removed from every preset." 'YesNo' 'Question'
        if ($a -ne 'Yes') { return }
    }
    $list = Get-CurList
    $idx = $list.IndexOf($item)
    foreach ($p in $presets) { [void]$p.Ids.Remove($item.Id) }
    $list.Remove($item)
    Set-Dirty; Update-TasksHeader
    if ($list.Count -gt 0) { $lb.SelectedIndex = [Math]::Min($idx, $list.Count - 1) } else { Show-Detail }
}
(Get-El 'TaskDel').add_Click({ Remove-SelectedTask })
function Move-Task([int]$delta) {
    $item = $lb.SelectedItem; if (-not $item) { return }
    $list = Get-CurList
    $i = $list.IndexOf($item); $j = $i + $delta
    if ($j -lt 0 -or $j -ge $list.Count) { return }
    $list.Move($i, $j)
    $lb.SelectedItem = $item
    Set-Dirty
}
(Get-El 'TaskUp').add_Click({ Move-Task -1 })
(Get-El 'TaskDown').add_Click({ Move-Task 1 })
(Get-El 'TaskMove').add_Click({
    $item = $lb.SelectedItem; if (-not $item) { return }
    # NOTE: never "$x = if (...) { $collection }" and never "$collection -eq ..." - PowerShell unrolls the collection
    $toSeq = -not [bool](Get-El 'TabSeq').IsChecked
    if ($toSeq) { [void]$par.Remove($item); $seq.Add($item) } else { [void]$seq.Remove($item); $par.Add($item) }
    Set-Dirty; Update-TasksHeader
    if ($toSeq) { (Get-El 'TabSeq').IsChecked = $true } else { (Get-El 'TabPar').IsChecked = $true }
    Select-Task $item
})
$lb.add_PreviewKeyDown({
    param($s, $e)
    $ctrl = ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -ne 0
    if ($e.Key -eq 'Delete') { Remove-SelectedTask; $e.Handled = $true }
    elseif ($ctrl -and $e.Key -eq 'Up')   { Move-Task -1; $e.Handled = $true }
    elseif ($ctrl -and $e.Key -eq 'Down') { Move-Task 1;  $e.Handled = $true }
})

(Get-El 'BrowseBtn').add_Click({
    $item = $lb.SelectedItem; if (-not $item) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.InitialDirectory = $script:Root
    $dlg.Filter = 'Installers and scripts|*.exe;*.msi;*.reg;*.bat;*.cmd|All files|*.*'
    if ($dlg.ShowDialog($win)) {
        $rootFull = [IO.Path]::GetFullPath($script:Root).TrimEnd('\') + '\'
        $full = [IO.Path]::GetFullPath($dlg.FileName)
        if (-not $full.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
            Show-Msg "Pick a file inside the launcher folder:`n$rootFull`n`nThe whole package is meant to be portable (ISO), so paths must be relative." 'OK' 'Warning'
            return
        }
        $item.File = $full.Substring($rootFull.Length)
        $ext = [IO.Path]::GetExtension($full).TrimStart('.').ToLower()
        if ($script:ValidTypes -contains $ext) {
            $item.Type = $ext
            $script:SyncingType = $true
            foreach ($k in $script:TypeButtons.Keys) { $script:TypeButtons[$k].IsChecked = ($k -eq $ext) }
            $script:SyncingType = $false
            Update-TypeHint $item
        }
        if ($item.Name -eq 'New task') { $item.Name = [IO.Path]::GetFileNameWithoutExtension($full) }
        Run-Detect
    }
})

# ---------------------------------------------------------------- Presets page
$plb = Get-El 'PresetListBox'
function Refresh-PresetList {
    # presets collection items raise no collection events when renamed; the template binds Name directly
}
$plb.ItemsSource = $presets
(Get-El 'PresetRows').ItemsSource = $rows

function Update-PresetCount {
    $p = $script:CurPreset
    if ($p) { (Get-El 'PCount').Text = "$($p.Ids.Count) of $((Get-AllTasks).Count) tasks selected" }
}
function Show-PresetRows {
    $script:Loading = $true
    $rows.Clear()
    $p = $script:CurPreset
    if ($p) {
        foreach ($sec in @(@('Sequential', $seq), @('Parallel', $par))) {
            foreach ($t in $sec[1]) {
                $r = New-Object RowVm
                $r.Id = $t.Id; $r.Name = $t.Name; $r.Section = $sec[0]
                $r.On = ($p.Ids -contains $t.Id)
                $r.add_PropertyChanged({
                    param($s, $e)
                    if ($script:Loading -or $e.PropertyName -ne 'On' -or -not $script:CurPreset) { return }
                    $ids = $script:CurPreset.Ids
                    if ($s.On) { if (-not $ids.Contains($s.Id)) { $ids.Add($s.Id) } } else { [void]$ids.Remove($s.Id) }
                    Set-Dirty; Update-PresetCount
                })
                $rows.Add($r)
            }
        }
    }
    $script:Loading = $false
    Update-PresetCount
}
$plb.add_SelectionChanged({
    $script:CurPreset = $plb.SelectedItem
    $has = [bool]$script:CurPreset
    (Get-El 'PresetForm').Visibility = if ($has) { 'Visible' } else { 'Collapsed' }
    (Get-El 'PresetEmpty').Visibility = if ($has) { 'Collapsed' } else { 'Visible' }
    (Get-El 'PresetForm').DataContext = $script:CurPreset
    Show-PresetRows
})
function Select-Preset($p) { $plb.SelectedItem = $p; if ($p) { $plb.ScrollIntoView($p) } }
function New-PresetName([string]$base) {
    $names = @($presets | ForEach-Object { $_.Name }) + $script:ReservedPresets
    $n = $base; $i = 2
    while ($names -contains $n) { $n = "$base $i"; $i++ }
    return $n
}
function Attach-PresetHandler($p) { $p.add_PropertyChanged({ Set-Dirty }) }
(Get-El 'PresetAdd').add_Click({
    $p = New-Object EdPreset
    $p.Name = New-PresetName 'New preset'
    foreach ($t in (Get-AllTasks)) { if ($t.Selected) { $p.Ids.Add($t.Id) } }   # start from Standard
    Attach-PresetHandler $p
    $presets.Add($p); Set-Dirty
    Select-Preset $p
    $n = Get-El 'PName'; $n.Focus() | Out-Null; $n.SelectAll()
})
(Get-El 'PresetDup').add_Click({
    $src = $script:CurPreset; if (-not $src) { return }
    $p = New-Object EdPreset
    $p.Name = New-PresetName "$($src.Name) copy"; $p.Description = $src.Description
    foreach ($id in $src.Ids) { $p.Ids.Add($id) }
    Attach-PresetHandler $p
    $presets.Add($p); Set-Dirty
    Select-Preset $p
})
(Get-El 'PresetDel').add_Click({
    $p = $script:CurPreset; if (-not $p) { return }
    if (-not $script:Silent) {
        if ((Show-Msg "Delete preset '$($p.Name)'?" 'YesNo' 'Question') -ne 'Yes') { return }
    }
    $idx = $presets.IndexOf($p)
    $presets.Remove($p); Set-Dirty
    if ($presets.Count -gt 0) { $plb.SelectedIndex = [Math]::Min($idx, $presets.Count - 1) } else { $plb.SelectedItem = $null }
})
function Set-AllRows([scriptblock]$decide) {
    if (-not $script:CurPreset) { return }
    foreach ($r in $rows) {
        $t = Get-AllTasks | Where-Object { $_.Id -eq $r.Id } | Select-Object -First 1
        $r.On = [bool](& $decide $t)
    }
}
(Get-El 'PAll').add_Click({ Set-AllRows { $true } })
(Get-El 'PNone').add_Click({ Set-AllRows { $false } })
(Get-El 'PStd').add_Click({ Set-AllRows { param($t) $t.Selected } })

# ---------------------------------------------------------------- Settings page
$autoBox = Get-El 'SetAuto'
$autoBox.add_TextChanged({
    if ($script:Loading) { return }
    $script:Settings.autoStartSeconds = $autoBox.Text.Trim()
    $n = 0
    $hint = Get-El 'SettingsHint'
    if (-not [int]::TryParse($autoBox.Text.Trim(), [ref]$n) -or $n -lt 0) { $hint.Text = 'Enter a whole number, 0 or more.' }
    elseif ($n -gt 600) { $hint.Text = 'Values above 600 are capped to 600.' }
    else { $hint.Text = '' }
    Set-Dirty
})
$delayBox = Get-El 'SetDelay'
$delayBox.add_TextChanged({
    if ($script:Loading) { return }
    $script:Settings.sequentialDelayMs = $delayBox.Text.Trim()
    $n = 0L
    $hint = Get-El 'SettingsHint'
    if (-not [long]::TryParse($delayBox.Text.Trim(), [ref]$n) -or $n -lt 0) { $hint.Text = 'Enter a whole number of milliseconds, 0 or more.' }
    elseif ($n -gt 600000) { $hint.Text = 'Values above 600000 ms are capped to 600000.' }
    else { $hint.Text = '' }
    Set-Dirty
})
function Update-BackdropInfo {
    $value = @($script:Settings.backgroundColor, $script:Settings.backgroundImage) -ne ''
    (Get-El 'BackdropInfo').Text = if ($value) { $value -join '   ' } else { 'Theme default' }
}
function Apply-BackdropEdit {
    $script:CachedImagePath = $null
    Set-Theme $script:Theme
    Update-BackdropInfo
    Set-Dirty
}
(Get-El 'HideConsole').add_Click({
    $script:Settings.hideConsole = [bool](Get-El 'HideConsole').IsChecked
    Set-Dirty
})
(Get-El 'PickColor').add_Click({
    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object Windows.Forms.ColorDialog
    try {
        if ($picker.ShowDialog() -eq 'OK') {
            $script:Settings.backgroundColor = '#{0:X2}{1:X2}{2:X2}' -f $picker.Color.R,$picker.Color.G,$picker.Color.B
            $script:Settings.backgroundImage = ''
            Apply-BackdropEdit
        }
    } finally { $picker.Dispose() }
})
(Get-El 'PickImage').add_Click({
    $picker = New-Object Microsoft.Win32.OpenFileDialog
    $picker.Filter = 'Images|*.png;*.jpg;*.jpeg;*.bmp'
    $picker.InitialDirectory = $PSScriptRoot
    if ($picker.ShowDialog($win)) {
        $file = [IO.Path]::GetFileName($picker.FileName)
        $allowed = Resolve-MediaFile $PSScriptRoot $file -Background
        if (!$allowed -or $allowed -ne $picker.FileName) { Show-Msg 'Place the image directly beside the launcher, then select it.' 'OK' 'Warning'; return }
        try { $null = Get-BackgroundBitmap $file }
        catch { Show-Msg 'This image could not be loaded.' 'OK' 'Warning'; return }
        $script:Settings.backgroundImage = $file
        Apply-BackdropEdit
    }
})
(Get-El 'ResetBackdrop').add_Click({
    $script:Settings.backgroundColor = ''
    $script:Settings.backgroundImage = ''
    Apply-BackdropEdit
})

function Show-Settings {
    Update-BackdropInfo
    (Get-El 'HideConsole').IsChecked = $script:Settings.hideConsole
    $script:Loading = $true
    $autoBox.Text = [string]$script:Settings.autoStartSeconds
    $delayBox.Text = [string]$script:Settings.sequentialDelayMs
    (Get-El 'SettingsHint').Text = ''
    $bar = Get-El 'DefPresetBar'
    $bar.Children.Clear()
    $names = @('Standard', 'Everything') + @($presets | ForEach-Object { $_.Name })
    foreach ($n in $names) {
        $rb = New-Object Windows.Controls.RadioButton
        $rb.Style = $win.FindResource('Seg'); $rb.Content = $n; $rb.Tag = $n; $rb.GroupName = 'defpreset'
        $rb.IsChecked = ($n -eq $script:Settings.defaultPreset)
        $rb.add_Checked({ param($s, $e) if (-not $script:Loading) { $script:Settings.defaultPreset = [string]$s.Tag; Set-Dirty } })
        [void]$bar.Children.Add($rb)
    }
    $script:Loading = $false
    if ($names -notcontains $script:Settings.defaultPreset) { (Get-El 'SettingsHint').Text = "The saved default preset '$($script:Settings.defaultPreset)' no longer exists; Standard will be used." }
}

# ---------------------------------------------------------------- navigation
function Show-Page([string]$p) {
    foreach ($n in 'Tasks', 'Presets', 'Settings', 'Check', 'About') { (Get-El "Page$n").Visibility = if ($n -eq $p) { 'Visible' } else { 'Collapsed' } }
    switch ($p) {
        'Presets'  { Show-PresetRows; if (-not $plb.SelectedItem -and $presets.Count -gt 0) { $plb.SelectedIndex = 0 } }
        'Settings' { Show-Settings }
        'Check'    { Show-Check }
    }
}
(Get-El 'NavTasks').add_Checked({ Show-Page 'Tasks' })
(Get-El 'NavPresets').add_Checked({ Show-Page 'Presets' })
(Get-El 'NavSettings').add_Checked({ Show-Page 'Settings' })
(Get-El 'NavAbout').add_Checked({ Show-Page 'About' })
(Get-El 'NavCheck').add_Checked({ Show-Page 'Check' })

# ---------------------------------------------------------------- save / run / close
(Get-El 'SaveBtn').add_Click({ [void](Save-Config) })
$win.add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'S' -and ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)) { [void](Save-Config); $e.Handled = $true }
})
(Get-El 'RunBtn').add_Click({
    $cmd = Join-Path $script:Root '0.Application Installer.cmd'
    if (-not (Test-Path -LiteralPath $cmd)) { Show-Msg "Not found:`n$cmd" 'OK' 'Warning'; return }
    if ($script:Dirty) {
        $a = Show-Msg 'There are unsaved changes. Save them before starting the launcher?' 'YesNoCancel' 'Question'
        if ($a -eq 'Cancel') { return }
        if ($a -eq 'Yes' -and -not (Save-Config)) { return }
    }
    # one string so the quotes survive Windows PowerShell 5.1; the .cmd elevates itself
    Start-Process -FilePath 'cmd.exe' -WindowStyle Hidden -ArgumentList ('/c ""' + $cmd + '""') -WorkingDirectory $script:Root
})
$win.add_Closing({
    param($s, $e)
    if (-not $script:Dirty -or $script:Silent) { return }
    $a = Show-Msg 'There are unsaved changes. Save before closing?' 'YesNoCancel' 'Question'
    if ($a -eq 'Cancel') { $e.Cancel = $true; return }
    if ($a -eq 'Yes' -and -not (Save-Config)) { $e.Cancel = $true }
})

# ---------------------------------------------------------------- go
Load-Config
Set-Theme 'Dark'
$lb.ItemsSource = $seq
Update-TasksHeader
if ($seq.Count -gt 0) { $lb.SelectedIndex = 0 } else { Show-Detail }
Update-SaveState

# ---------------------------------------------------------------- developer snapshots
function Save-Snap([string]$name) {
    $win.UpdateLayout()
    $w = [int]$win.ActualWidth; $h = [int]$win.ActualHeight
    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($win)
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [IO.File]::Create((Join-Path $SnapshotDir "$name.png")); $enc.Save($fs); $fs.Close()
}
if ($SnapshotDir) {
    New-Item -ItemType Directory -Force $SnapshotDir | Out-Null
    $win.WindowStartupLocation = 'Manual'; $win.Left = -3000; $win.Top = 40
    $script:snapStep = 0; $script:snapWait = 0
    $snapTimer = New-Object Windows.Threading.DispatcherTimer
    $snapTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $snapTimer.add_Tick({
        try {
            switch ($script:snapStep) {
                0 { if (++$script:snapWait -lt 3) { return }; Save-Snap '1-tasks'
                    (Get-El 'TaskAdd').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
                    (Get-El 'PresetAdd') | Out-Null; $script:snapStep = 1 }
                1 { Save-Snap '2-tasks-new'; (Get-El 'NavPresets').IsChecked = $true
                    (Get-El 'PresetAdd').RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent))); $script:snapStep = 2 }
                2 { Save-Snap '3-presets'; (Get-El 'NavSettings').IsChecked = $true; $script:snapStep = 3 }
                3 { Save-Snap '4-settings'; (Get-El 'NavCheck').IsChecked = $true; $script:snapStep = 4 }
                4 { Save-Snap '5-check'; Set-Theme 'Light'; (Get-El 'NavTasks').IsChecked = $true; $script:snapStep = 5 }
                5 { Save-Snap '6-light-tasks'; $ok = Save-Config; Write-Host "SAVE_RESULT=$ok"; $snapTimer.Stop(); $win.Close() }
            }
        } catch { Write-Host "SNAP ERROR: $_ ($($_.InvocationInfo.ScriptLineNumber))"; $snapTimer.Stop(); $win.Close() }
    })
    $snapTimer.Start()
}

try { [void]$win.ShowDialog() } catch { Show-Msg "Unexpected error: $($_.Exception.Message)" 'OK' 'Error' }
