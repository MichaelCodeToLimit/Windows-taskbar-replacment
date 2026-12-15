@echo off
rem Pillbar - standalone launcher for locked-down Windows PCs. No admin, no install.
rem Everything is inside this one file. On first run it unpacks Pillbar to
rem %LOCALAPPDATA%\Pillbar and starts it.
rem   Pillbar.bat            start the taskbar
rem   Pillbar.bat /startup   start it and also start it at every login
rem   Pillbar.bat /config    open config.json in Notepad
rem   Pillbar.bat /debug     start it in a visible window that shows errors
setlocal
set "PB=%~f0"
set "PILLBAR_DIR=%LOCALAPPDATA%\Pillbar"
if not exist "%PILLBAR_DIR%" mkdir "%PILLBAR_DIR%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:PB);$m=[regex]::Match($t,'(?s)::PS1-BEGIN::\r?\n(.*?)\r?\n::PS1-END::');[IO.File]::WriteAllText($env:PILLBAR_DIR+'\Pillbar.ps1',$m.Groups[1].Value);$c=$env:PILLBAR_DIR+'\config.json';if(-not (Test-Path $c)){$m=[regex]::Match($t,'(?s)::CFG-BEGIN::\r?\n(.*?)\r?\n::CFG-END::');[IO.File]::WriteAllText($c,$m.Groups[1].Value)}"
if errorlevel 1 (
  echo Pillbar could not unpack itself. PowerShell may be blocked on this PC.
  pause
  exit /b 1
)
if /i "%~1"=="/config" (
  start "" notepad.exe "%PILLBAR_DIR%\config.json"
  exit /b
)
echo start "" /min powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%PILLBAR_DIR%\Pillbar.ps1"> "%PILLBAR_DIR%\Run.cmd"
if /i "%~1"=="/startup" (
  powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Startup')+'\Pillbar.lnk');$s.TargetPath=$env:PILLBAR_DIR+'\Run.cmd';$s.WorkingDirectory=$env:PILLBAR_DIR;$s.WindowStyle=7;$s.Save()"
)
if exist "%PILLBAR_DIR%\pillbar-error.log" del "%PILLBAR_DIR%\pillbar-error.log"
if /i "%~1"=="/debug" (
  powershell -NoProfile -STA -ExecutionPolicy Bypass -File "%PILLBAR_DIR%\Pillbar.ps1" -ShowErrors
  echo.
  echo ---- Pillbar stopped. Trace: ----
  if exist "%PILLBAR_DIR%\pillbar-trace.log" type "%PILLBAR_DIR%\pillbar-trace.log"
  pause
  exit /b
)
echo Starting Pillbar...
start "" /min powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%PILLBAR_DIR%\Pillbar.ps1"
timeout /t 8 /nobreak >nul
if exist "%PILLBAR_DIR%\pillbar-error.log" (
  echo.
  echo Pillbar could not start:
  type "%PILLBAR_DIR%\pillbar-error.log"
  if exist "%PILLBAR_DIR%\pillbar-trace.log" type "%PILLBAR_DIR%\pillbar-trace.log"
  pause
)
exit /b
::PS1-BEGIN::
# Pillbar - a replacement taskbar for locked-down Windows PCs. No admin needed.
param([switch]$ShowErrors)
$ErrorActionPreference = 'Stop'
$script:root = $PSScriptRoot
$errLog = Join-Path $script:root 'pillbar-error.log'
$script:tracePath = Join-Path $script:root 'pillbar-trace.log'
$script:showErrors = [bool]$ShowErrors
if (Test-Path $script:tracePath) { Remove-Item $script:tracePath -Force -ErrorAction SilentlyContinue }
function Step($m) {
  $line = '[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss.fff'), $m
  try { Add-Content -Path $script:tracePath -Value $line -Encoding ASCII } catch { }
  if ($script:showErrors) { Write-Host $line }
}

try {
  Step 'script started'
  if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    throw "PowerShell is in '$($ExecutionContext.SessionState.LanguageMode)' mode on this PC, so Pillbar can't run here."
  }

  Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing
  Step 'assemblies loaded'

  if (-not ([System.Management.Automation.PSTypeName]'PillNative').Type) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public class WinInfo { public IntPtr Handle; public string Title; public uint Pid; public bool Minimized; }

public static class PillNative {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int left, top, right, bottom; }
  [StructLayout(LayoutKind.Sequential)] struct APPBARDATA {
    public int cbSize; public IntPtr hWnd; public uint uCallbackMessage; public uint uEdge; public RECT rc; public IntPtr lParam;
  }

  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int val, int size);
  [DllImport("shell32.dll")] static extern UIntPtr SHAppBarMessage(uint msg, ref APPBARDATA d);

  public static List<WinInfo> GetWindows(uint ownPid) {
    var res = new List<WinInfo>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h)) return true;
      if (GetWindow(h, 4) != IntPtr.Zero) return true;            // has an owner
      int len = GetWindowTextLength(h);
      if (len == 0) return true;
      int ex = GetWindowLong(h, -20);
      if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true;   // tool window
      if ((ex & 0x08000000) != 0) return true;                    // no-activate overlay
      int cloaked = 0;
      DwmGetWindowAttribute(h, 14, out cloaked, 4);
      if (cloaked != 0) return true;                              // hidden UWP ghost
      uint pid = 0;
      GetWindowThreadProcessId(h, out pid);
      if (pid == ownPid) return true;
      var sb = new StringBuilder(len + 1);
      GetWindowText(h, sb, sb.Capacity);
      string t = sb.ToString();
      if (t == "Program Manager") return true;
      WinInfo w = new WinInfo();
      w.Handle = h; w.Title = t; w.Pid = pid; w.Minimized = IsIconic(h);
      res.Add(w);
      return true;
    }, IntPtr.Zero);
    return res;
  }

  public static bool IsMinimized(IntPtr h) { return IsIconic(h); }
  public static void Minimize(IntPtr h) { ShowWindow(h, 6); }
  public static void Activate(IntPtr h) { if (IsIconic(h)) ShowWindow(h, 9); SetForegroundWindow(h); }
  public static void Close(IntPtr h) { PostMessage(h, 0x10, IntPtr.Zero, IntPtr.Zero); }
  public static void HideFromAltTab(IntPtr h) { SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80); }

  // edge: 1 = top, 3 = bottom. Reserves screen space so maximised windows stop at the bar.
  public static int[] DockAppBar(IntPtr hwnd, int edge, int thickness, int sw, int sh) {
    APPBARDATA d = new APPBARDATA();
    d.cbSize = Marshal.SizeOf(typeof(APPBARDATA));
    d.hWnd = hwnd;
    SHAppBarMessage(0, ref d);
    d.uEdge = (uint)edge;
    d.rc.left = 0; d.rc.right = sw;
    if (edge == 3) { d.rc.top = sh - thickness; d.rc.bottom = sh; } else { d.rc.top = 0; d.rc.bottom = thickness; }
    SHAppBarMessage(2, ref d);
    if (edge == 3) d.rc.top = d.rc.bottom - thickness; else d.rc.bottom = d.rc.top + thickness;
    SHAppBarMessage(3, ref d);
    return new int[] { d.rc.left, d.rc.top, d.rc.right, d.rc.bottom };
  }

  public static void RemoveAppBar(IntPtr hwnd) {
    APPBARDATA d = new APPBARDATA();
    d.cbSize = Marshal.SizeOf(typeof(APPBARDATA));
    d.hWnd = hwnd;
    SHAppBarMessage(1, ref d);
  }
}
'@
  }

  Step 'native code compiled'
  [void][PillNative]::SetProcessDPIAware()

  # ---------- config ----------
  $cfgPath = Join-Path $script:root 'config.json'
  $script:cfg = Get-Content -Raw -Encoding UTF8 $cfgPath | ConvertFrom-Json
  Step 'config loaded'
  $script:barH = if ($cfg.height) { [double]$cfg.height } else { 52 }
  $script:accent = if ($cfg.accent) { $cfg.accent } else { '#7C5CFF' }
  $script:bc = New-Object Windows.Media.BrushConverter
  $script:accentBrush = $script:bc.ConvertFromString($script:accent)
  $script:textBrush = $script:bc.ConvertFromString('#E8EAF4')
  $script:dimBrush = $script:bc.ConvertFromString('#9AA0B8')
  $script:glyphFont = New-Object Windows.Media.FontFamily('Segoe MDL2 Assets, Segoe UI Emoji, Segoe UI')

  # ---------- window ----------
  [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        ShowInTaskbar="False" Topmost="True" ResizeMode="NoResize"
        Title="Pillbar" UseLayoutRounding="True" SnapsToDevicePixels="True"
        FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Resources>
    <Style x:Key="Chip" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#E8EAF4"/>
      <Setter Property="Padding" Value="10,0"/>
      <Setter Property="Margin" Value="2,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="9" Padding="{TemplateBinding Padding}">
              <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#2AFFFFFF"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="#40FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border BorderThickness="0,1,0,0" BorderBrush="#2EFFFFFF">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
        <GradientStop Color="#F2232845" Offset="0"/>
        <GradientStop Color="#F20D0F1B" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>
    <Grid Margin="10,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
        <Button x:Name="StartBtn" Style="{StaticResource Chip}" Width="42" Height="40" Padding="0" ToolTip="Menu">
          <UniformGrid Rows="2" Columns="2" Width="18" Height="18">
            <Border x:Name="T1" CornerRadius="3" Margin="1"/>
            <Border x:Name="T2" CornerRadius="3" Margin="1"/>
            <Border x:Name="T3" CornerRadius="3" Margin="1"/>
            <Border x:Name="T4" CornerRadius="3" Margin="1"/>
          </UniformGrid>
        </Button>
        <StackPanel x:Name="Pinned" Orientation="Horizontal"/>
      </StackPanel>
      <Rectangle Grid.Column="1" Width="1" Height="24" Fill="#2EFFFFFF" Margin="8,0"/>
      <Grid x:Name="TasksHost" Grid.Column="2" ClipToBounds="True" VerticalAlignment="Center">
        <StackPanel x:Name="Tasks" Orientation="Horizontal" HorizontalAlignment="Left"/>
      </Grid>
      <StackPanel Grid.Column="3" VerticalAlignment="Center" Margin="14,0,6,0">
        <TextBlock x:Name="ClockTime" Foreground="#F2F4FF" FontSize="14" FontWeight="SemiBold" HorizontalAlignment="Right"/>
        <TextBlock x:Name="ClockDate" Foreground="#9AA0B8" FontSize="11" HorizontalAlignment="Right"/>
      </StackPanel>
    </Grid>
  </Border>
</Window>
'@
  $script:win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
  $win = $script:win
  Step 'window created'
  $script:tasks = $win.FindName('Tasks')
  $script:tasksHost = $win.FindName('TasksHost')
  $startBtn = $win.FindName('StartBtn')
  $pinnedPanel = $win.FindName('Pinned')
  $clockTime = $win.FindName('ClockTime')
  $clockDate = $win.FindName('ClockDate')
  $script:chip = $win.FindResource('Chip')
  $win.Height = $script:barH
  foreach ($pair in @(@('T1', 1.0), @('T2', 0.7), @('T3', 0.7), @('T4', 0.45))) {
    $b = $win.FindName($pair[0]); $b.Background = $script:accentBrush.Clone(); $b.Opacity = $pair[1]
  }

  function New-Glyph($g, $size, $brush) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $g; $t.FontFamily = $script:glyphFont; $t.FontSize = $size; $t.Foreground = $brush
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    return $t
  }

  function Invoke-Launch($it) {
    try {
      if ($it.args) { Start-Process -FilePath $it.run -ArgumentList $it.args }
      else { Start-Process -FilePath $it.run }
    } catch {
      [void][Windows.MessageBox]::Show("Couldn't open '$($it.name)'.`n`n$($_.Exception.Message)", 'Pillbar', 'OK', 'Warning')
    }
  }

  # ---------- pinned buttons ----------
  foreach ($it in @($cfg.pinned)) {
    $btn = New-Object Windows.Controls.Button
    $btn.Style = $script:chip; $btn.Width = 40; $btn.Height = 40; $btn.Padding = New-Object Windows.Thickness(0)
    $btn.Content = New-Glyph $it.icon 17 $script:textBrush
    $btn.ToolTip = $it.name; $btn.Tag = $it
    $btn.Add_Click({ param($s, $e) Invoke-Launch $s.Tag })
    [void]$pinnedPanel.Children.Add($btn)
  }

  # ---------- start menu popup ----------
  $popup = New-Object Windows.Controls.Primitives.Popup
  $popup.AllowsTransparency = $true; $popup.StaysOpen = $false
  $popup.PlacementTarget = $startBtn
  $popup.Placement = if ($cfg.position -eq 'top') { 'Bottom' } else { 'Top' }
  $popup.PopupAnimation = 'Fade'

  $outer = New-Object Windows.Controls.Border
  $outer.Margin = New-Object Windows.Thickness(14)
  $outer.Background = $script:bc.ConvertFromString('#F4171A2C')
  $outer.BorderBrush = $script:bc.ConvertFromString('#33FFFFFF'); $outer.BorderThickness = New-Object Windows.Thickness(1)
  $outer.CornerRadius = New-Object Windows.CornerRadius(14); $outer.Padding = New-Object Windows.Thickness(8)
  $outer.Width = 280
  $shadow = New-Object Windows.Media.Effects.DropShadowEffect
  $shadow.BlurRadius = 24; $shadow.ShadowDepth = 4; $shadow.Opacity = 0.5
  $outer.Effect = $shadow
  $stack = New-Object Windows.Controls.StackPanel
  $outer.Child = $stack

  $head = New-Object Windows.Controls.TextBlock
  $head.Text = 'APPS'; $head.FontSize = 10.5; $head.FontWeight = 'SemiBold'
  $head.Foreground = $script:dimBrush; $head.Margin = New-Object Windows.Thickness(10, 6, 0, 6)
  [void]$stack.Children.Add($head)

  foreach ($it in @($cfg.menu)) {
    $btn = New-Object Windows.Controls.Button
    $btn.Style = $script:chip; $btn.Height = 38; $btn.HorizontalContentAlignment = 'Left'
    $btn.Padding = New-Object Windows.Thickness(10, 0, 10, 0); $btn.Margin = New-Object Windows.Thickness(0, 1, 0, 1)
    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
    $g = New-Glyph $it.icon 16 $script:accentBrush; $g.Width = 28
    $n = New-Object Windows.Controls.TextBlock
    $n.Text = $it.name; $n.Foreground = $script:textBrush; $n.FontSize = 13; $n.VerticalAlignment = 'Center'
    [void]$row.Children.Add($g); [void]$row.Children.Add($n)
    $btn.Content = $row; $btn.Tag = $it
    $btn.Add_Click({ param($s, $e) $script:popup.IsOpen = $false; Invoke-Launch $s.Tag })
    [void]$stack.Children.Add($btn)
  }

  $sep = New-Object Windows.Controls.Border
  $sep.Height = 1; $sep.Background = $script:bc.ConvertFromString('#26FFFFFF'); $sep.Margin = New-Object Windows.Thickness(4, 8, 4, 8)
  [void]$stack.Children.Add($sep)

  $runLbl = New-Object Windows.Controls.TextBlock
  $runLbl.Text = 'RUN  (type a program, folder or link, then press Enter)'; $runLbl.FontSize = 10.5; $runLbl.FontWeight = 'SemiBold'
  $runLbl.Foreground = $script:dimBrush; $runLbl.Margin = New-Object Windows.Thickness(10, 0, 0, 6)
  [void]$stack.Children.Add($runLbl)

  $runWrap = New-Object Windows.Controls.Border
  $runWrap.CornerRadius = New-Object Windows.CornerRadius(9); $runWrap.Background = $script:bc.ConvertFromString('#1FFFFFFF')
  $runWrap.Margin = New-Object Windows.Thickness(2, 0, 2, 6)
  $script:runBox = New-Object Windows.Controls.TextBox
  $runBox.Background = [Windows.Media.Brushes]::Transparent; $runBox.BorderThickness = New-Object Windows.Thickness(0)
  $runBox.Foreground = [Windows.Media.Brushes]::White; $runBox.CaretBrush = $script:accentBrush
  $runBox.FontSize = 13; $runBox.Padding = New-Object Windows.Thickness(10, 8, 10, 8)
  $runBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Return' -and $s.Text.Trim()) {
      $cmd = $s.Text.Trim(); $s.Text = ''; $script:popup.IsOpen = $false
      Invoke-Launch ([pscustomobject]@{ name = $cmd; run = $cmd })
    }
  })
  $runWrap.Child = $runBox
  [void]$stack.Children.Add($runWrap)

  $quit = New-Object Windows.Controls.Button
  $quit.Style = $script:chip; $quit.Height = 34; $quit.HorizontalContentAlignment = 'Left'
  $quit.Padding = New-Object Windows.Thickness(10, 0, 10, 0)
  $qrow = New-Object Windows.Controls.StackPanel; $qrow.Orientation = 'Horizontal'
  $qg = New-Glyph ([string][char]0xE711) 13 $script:dimBrush; $qg.Width = 28
  $qt = New-Object Windows.Controls.TextBlock; $qt.Text = 'Quit Pillbar'; $qt.Foreground = $script:dimBrush; $qt.FontSize = 12.5; $qt.VerticalAlignment = 'Center'
  [void]$qrow.Children.Add($qg); [void]$qrow.Children.Add($qt)
  $quit.Content = $qrow
  $quit.Add_Click({ $script:popup.IsOpen = $false; $script:win.Close() })
  [void]$stack.Children.Add($quit)

  Step 'menu built'
  $popup.Child = $outer
  $script:popup = $popup
  $popup.Add_Opened({ [void]$script:runBox.Dispatcher.BeginInvoke([Action]{ [void]$script:runBox.Focus() }) })
  $startBtn.Add_Click({ $script:popup.IsOpen = -not $script:popup.IsOpen })

  # ---------- running windows ----------
  $script:iconCache = @{}
  function Get-AppIcon([uint32]$procId) {
    try {
      $path = [Diagnostics.Process]::GetProcessById($procId).MainModule.FileName
      if ($script:iconCache.ContainsKey($path)) { return $script:iconCache[$path] }
      $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($path)
      $src = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ico.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
      $src.Freeze()
      $script:iconCache[$path] = $src
      return $src
    } catch { return $null }
  }

  $script:lastFg = [IntPtr]::Zero
  $script:lastSig = ''

  function Switch-Window([IntPtr]$h) {
    if ($h -eq $script:lastFg -and -not [PillNative]::IsMinimized($h)) { [PillNative]::Minimize($h) }
    else { [PillNative]::Activate($h); $script:lastFg = $h }
    $script:lastSig = ''
    Update-Tasks
  }

  function Update-Tasks {
    $list = @([PillNative]::GetWindows($script:ownPid))
    $avail = $script:tasksHost.ActualWidth
    $sig = "$([int]($avail / 20))|$($script:lastFg)|" + (($list | ForEach-Object { "$($_.Handle)~$($_.Title)~$($_.Minimized)" }) -join '|')
    if ($sig -eq $script:lastSig) { return }
    $script:lastSig = $sig
    $script:tasks.Children.Clear()
    $n = $list.Count
    $w = 190
    if ($n -gt 0) { $w = [Math]::Max(46, [Math]::Min(190, ($avail - 8) / $n - 4)) }
    foreach ($wi in $list) {
      $isActive = ($wi.Handle -eq $script:lastFg) -and (-not $wi.Minimized)
      $btn = New-Object Windows.Controls.Button
      $btn.Style = $script:chip; $btn.Width = $w; $btn.Height = 40; $btn.Padding = New-Object Windows.Thickness(10, 0, 8, 0)
      $btn.Tag = $wi.Handle; $btn.ToolTip = $wi.Title
      if ($isActive) { $btn.Background = $script:bc.ConvertFromString('#24FFFFFF') }

      $grid = New-Object Windows.Controls.Grid; $grid.Height = 40
      $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.VerticalAlignment = 'Center'
      $row.HorizontalAlignment = if ($w -lt 90) { 'Center' } else { 'Left' }
      $ic = Get-AppIcon $wi.Pid
      if ($ic) {
        $img = New-Object Windows.Controls.Image
        $img.Source = $ic; $img.Width = 20; $img.Height = 20
        [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
        if ($wi.Minimized) { $img.Opacity = 0.6 }
        [void]$row.Children.Add($img)
      } else {
        $badge = New-Object Windows.Controls.Border
        $badge.Width = 20; $badge.Height = 20; $badge.CornerRadius = New-Object Windows.CornerRadius(6)
        $badge.Background = $script:accentBrush
        $badge.Child = New-Glyph ($wi.Title.Substring(0, 1).ToUpper()) 11 ([Windows.Media.Brushes]::White)
        $badge.Child.FontFamily = New-Object Windows.Media.FontFamily('Segoe UI')
        [void]$row.Children.Add($badge)
      }
      if ($w -ge 90) {
        $t = New-Object Windows.Controls.TextBlock
        $t.Text = $wi.Title; $t.FontSize = 12.5; $t.Margin = New-Object Windows.Thickness(9, 0, 0, 0)
        $t.TextTrimming = 'CharacterEllipsis'; $t.MaxWidth = [Math]::Max(20, $w - 52); $t.VerticalAlignment = 'Center'
        $t.Foreground = if ($wi.Minimized) { $script:dimBrush } else { $script:textBrush }
        [void]$row.Children.Add($t)
      }
      [void]$grid.Children.Add($row)

      $bar = New-Object Windows.Shapes.Rectangle
      $bar.Height = 3; $bar.Width = if ($isActive) { 22 } else { 8 }; $bar.RadiusX = 1.5; $bar.RadiusY = 1.5
      $bar.Fill = $script:accentBrush; $bar.Opacity = if ($isActive) { 1 } else { 0.45 }
      $bar.VerticalAlignment = 'Bottom'; $bar.HorizontalAlignment = 'Center'; $bar.Margin = New-Object Windows.Thickness(0, 0, 0, 1)
      [void]$grid.Children.Add($bar)
      $btn.Content = $grid

      $btn.Add_Click({ param($s, $e) Switch-Window $s.Tag })
      $cm = New-Object Windows.Controls.ContextMenu
      $mi = New-Object Windows.Controls.MenuItem; $mi.Header = 'Close window'; $mi.Tag = $wi.Handle
      $mi.Add_Click({ param($s, $e) [PillNative]::Close($s.Tag); $script:lastSig = '' })
      [void]$cm.Items.Add($mi)
      $btn.ContextMenu = $cm
      [void]$script:tasks.Children.Add($btn)
    }
  }

  # ---------- docking ----------
  function Dock-Bar {
    $scale = $script:scale
    $barPx = [int][Math]::Round($script:barH * $scale)
    $wPx = [int][Math]::Round([Windows.SystemParameters]::PrimaryScreenWidth * $scale)
    $hPx = [int][Math]::Round([Windows.SystemParameters]::PrimaryScreenHeight * $scale)
    $edge = if ($script:cfg.position -eq 'top') { 1 } else { 3 }
    $r = [PillNative]::DockAppBar($script:hwnd, $edge, $barPx, $wPx, $hPx)
    $script:win.Left = $r[0] / $scale; $script:win.Top = $r[1] / $scale
    $script:win.Width = ($r[2] - $r[0]) / $scale; $script:win.Height = $barPx / $scale
    $script:screenSig = "$wPx x $hPx"
  }

  $script:ownPid = [uint32]$PID
  $script:scale = 1.0
  $script:docked = $false
  $win.Add_Loaded({
    try {
      Step 'window loaded'
      $script:hwnd = (New-Object Windows.Interop.WindowInteropHelper $script:win).Handle
      $src = [Windows.PresentationSource]::FromVisual($script:win)
      if ($src) { $script:scale = $src.CompositionTarget.TransformToDevice.M11 }
      [PillNative]::HideFromAltTab($script:hwnd)
      Dock-Bar
      $script:docked = $true
      Step "docked (screen $($script:screenSig), scale $($script:scale))"
    } catch { Step "ERROR in Loaded: $($_ | Out-String)" }
  })
  $win.Add_Closed({
    Step 'window closed'
    try { [PillNative]::RemoveAppBar($script:hwnd) } catch { }
  })

  $timer = New-Object Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(400)
  $timer.Add_Tick({
    try {
      $now = Get-Date
      $fmt = if ($script:cfg.clock24h) { 'HH:mm' } else { 'h:mm tt' }
      $script:win.FindName('ClockTime').Text = $now.ToString($fmt)
      $script:win.FindName('ClockDate').Text = $now.ToString('ddd d MMM')
      $f = [PillNative]::GetForegroundWindow()
      if ($f -ne $script:hwnd -and $f -ne [IntPtr]::Zero) { $script:lastFg = $f }
      $cur = "$([int][Math]::Round([Windows.SystemParameters]::PrimaryScreenWidth * $script:scale)) x $([int][Math]::Round([Windows.SystemParameters]::PrimaryScreenHeight * $script:scale))"
      if ($script:docked -and ($cur -ne $script:screenSig)) { Dock-Bar }
      Update-Tasks
    } catch { if (-not $script:tickErr) { $script:tickErr = $true; Step "ERROR in timer: $($_ | Out-String)" } }
  })
  $timer.Start()
  Step 'timer started'

  Step 'showing window'
  $app = New-Object Windows.Application
  $app.ShutdownMode = 'OnMainWindowClose'
  [void]$app.Run($win)
  Step 'window finished, exiting'
}
catch {
  $msg = ($_ | Out-String)
  Step "FATAL: $msg"
  Set-Content -Path $errLog -Value $msg -Encoding UTF8
  if ($ShowErrors) { Write-Host $msg -ForegroundColor Red }
}
::PS1-END::
::CFG-BEGIN::
{
  "position": "bottom",
  "height": 52,
  "accent": "#7C5CFF",
  "clock24h": false,
  "pinned": [
    { "name": "File Explorer", "icon": "\uE838", "run": "explorer.exe" },
    { "name": "Browser",       "icon": "\uE774", "run": "https://www.google.com" },
    { "name": "Notepad",       "icon": "\uE70F", "run": "notepad.exe" },
    { "name": "Calculator",    "icon": "\uE8EF", "run": "calc.exe" }
  ],
  "menu": [
    { "name": "File Explorer",  "icon": "\uE838", "run": "explorer.exe" },
    { "name": "Settings",       "icon": "\uE713", "run": "ms-settings:" },
    { "name": "Task Manager",   "icon": "\uE9D9", "run": "taskmgr.exe" },
    { "name": "Control Panel",  "icon": "\uE90F", "run": "control.exe" },
    { "name": "Command Prompt", "icon": "\uE756", "run": "cmd.exe" },
    { "name": "PowerShell",     "icon": "\uE756", "run": "powershell.exe" },
    { "name": "Lock",           "icon": "\uE72E", "run": "rundll32.exe", "args": "user32.dll,LockWorkStation" }
  ]
}
::CFG-END::
