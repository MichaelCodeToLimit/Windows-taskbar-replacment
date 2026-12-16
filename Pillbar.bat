@echo off
rem Pillbar - standalone launcher for locked-down Windows PCs. No admin, no install.
rem Everything is inside this one file. On first run it unpacks Pillbar to
rem %LOCALAPPDATA%\Pillbar and starts it.
rem   Pillbar.bat            start the taskbar
rem   Pillbar.bat /startup   start it and also start it at every login
rem   Pillbar.bat /config    open config.json in Notepad
rem   Pillbar.bat /debug     start it in a visible window that shows errors
rem   Pillbar.bat /restore   show the normal Windows taskbar again
setlocal
set "PB=%~f0"
set "PILLBAR_DIR=%LOCALAPPDATA%\Pillbar"
if not exist "%PILLBAR_DIR%" mkdir "%PILLBAR_DIR%"
set "PB_STAMP="
for %%F in ("%~f0") do set "PB_STAMP=%%~zF-%%~tF"
set "PB_OLD="
if exist "%PILLBAR_DIR%\\stamp.txt" set /p PB_OLD=<"%PILLBAR_DIR%\\stamp.txt"
if "%PB_STAMP%"=="%PB_OLD%" if exist "%PILLBAR_DIR%\\Pillbar.ps1" goto :unpacked
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:PB);$m=[regex]::Match($t,'(?s)::PS1-BEGIN::\r?\n(.*?)\r?\n::PS1-END::');[IO.File]::WriteAllText($env:PILLBAR_DIR+'\Pillbar.ps1',$m.Groups[1].Value);$c=$env:PILLBAR_DIR+'\config.json';if(-not (Test-Path $c)){$m=[regex]::Match($t,'(?s)::CFG-BEGIN::\r?\n(.*?)\r?\n::CFG-END::');[IO.File]::WriteAllText($c,$m.Groups[1].Value)}"
if errorlevel 1 (
  echo Pillbar could not unpack itself. PowerShell may be blocked on this PC.
  pause
  exit /b 1
)
>"%PILLBAR_DIR%\\stamp.txt" echo %PB_STAMP%
:unpacked
if /i "%~1"=="/restore" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%PILLBAR_DIR%\\Pillbar.ps1" -RestoreTaskbar
  echo The Windows taskbar has been shown again.
  timeout /t 2 /nobreak >nul
  exit /b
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
# Pillbar - a Windows 11 style replacement taskbar for locked-down PCs. No admin needed.
param([switch]$ShowErrors, [switch]$RestoreTaskbar, [int]$WaitPid = 0)
$ErrorActionPreference = 'Stop'
$script:root = $PSScriptRoot
$errLog = Join-Path $script:root 'pillbar-error.log'
$script:tracePath = Join-Path $script:root $(if ($RestoreTaskbar) { 'pillbar-restore.log' } else { 'pillbar-trace.log' })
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
    $nativeSrc = @'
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
  [StructLayout(LayoutKind.Sequential)] struct ACCENT_POLICY { public int AccentState; public int AccentFlags; public uint GradientColor; public int AnimationId; }
  [StructLayout(LayoutKind.Sequential)] struct WCAD { public int Attribute; public IntPtr Data; public int SizeOfData; }
  [DllImport("user32.dll")] static extern int SetWindowCompositionAttribute(IntPtr h, ref WCAD d);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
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
  public static void HideFromAltTab(IntPtr h) { SetWindowLong(h, -20, GetWindowLong(h, -20) | 0x80 | 0x08000000); }

  // Put the window exactly at x,y (pixels) and keep it above other windows.
  public static void PlaceWindow(IntPtr h, int x, int y, int w, int hgt) {
    SetWindowPos(h, new IntPtr(-1), x, y, w, hgt, 0x10 | 0x40);
  }
  // Frosted-glass blur behind the bar (same effect as the real taskbar). abgr = tint colour.
  public static bool SetAcrylic(IntPtr h, uint abgr) {
    try {
      ACCENT_POLICY a = new ACCENT_POLICY();
      a.AccentState = 4; a.AccentFlags = 2; a.GradientColor = abgr;
      int size = Marshal.SizeOf(a);
      IntPtr p = Marshal.AllocHGlobal(size);
      Marshal.StructureToPtr(a, p, false);
      WCAD d = new WCAD(); d.Attribute = 19; d.Data = p; d.SizeOfData = size;
      int r = SetWindowCompositionAttribute(h, ref d);
      Marshal.FreeHGlobal(p);
      return r != 0;
    } catch { return false; }
  }
  public static void ShowTaskbar(bool show) {
    int cmd = show ? 5 : 0;
    IntPtr h = FindWindow("Shell_TrayWnd", null);
    if (h != IntPtr.Zero) ShowWindow(h, cmd);
    IntPtr prev = IntPtr.Zero;
    while (true) {
      IntPtr sec = FindWindowEx(IntPtr.Zero, prev, "Shell_SecondaryTrayWnd", null);
      if (sec == IntPtr.Zero) break;
      ShowWindow(sec, cmd);
      prev = sec;
    }
  }
  public static void HideTaskbarIfVisible() {
    IntPtr h = FindWindow("Shell_TrayWnd", null);
    if (h != IntPtr.Zero && IsWindowVisible(h)) ShowTaskbar(false);
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, StringBuilder sb, int max);
  public static string ClassOf(IntPtr h) { StringBuilder sb = new StringBuilder(256); GetClassNameW(h, sb, 256); return sb.ToString(); }
  public static uint PidOf(IntPtr h) { uint p; GetWindowThreadProcessId(h, out p); return p; }
  public static int[] GetRect(IntPtr h) {
    RECT r; GetWindowRect(h, out r);
    return new int[] { r.left, r.top, r.right, r.bottom };
  }
  public static string Describe(IntPtr h) {
    RECT r; GetWindowRect(h, out r);
    bool top = (GetWindowLong(h, -20) & 0x8) != 0;
    return string.Format("rect {0},{1} to {2},{3} visible={4} topmost={5}", r.left, r.top, r.right, r.bottom, IsWindowVisible(h), top);
  }
  public static void WinCombo(byte key) {
    keybd_event(0x5B, 0, 0, UIntPtr.Zero);
    if (key != 0) { keybd_event(key, 0, 0, UIntPtr.Zero); keybd_event(key, 0, 2, UIntPtr.Zero); }
    keybd_event(0x5B, 0, 2, UIntPtr.Zero);
  }
  public static void SendWinTab() {
    keybd_event(0x5B, 0, 0, UIntPtr.Zero); keybd_event(0x09, 0, 0, UIntPtr.Zero);
    keybd_event(0x09, 0, 2, UIntPtr.Zero); keybd_event(0x5B, 0, 2, UIntPtr.Zero);
  }
  public static void KeepTop(IntPtr h) {
    SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x2 | 0x1 | 0x10);
  }

  // edge: 1 = top, 3 = bottom. Reserves screen space so maximised windows stop at the bar.
  // cover = true puts the bar at the very edge, on top of any existing taskbar.
  public static int[] DockAppBar(IntPtr hwnd, int edge, int thickness, int sw, int sh, bool cover) {
    APPBARDATA d = new APPBARDATA();
    d.cbSize = Marshal.SizeOf(typeof(APPBARDATA));
    d.hWnd = hwnd;
    SHAppBarMessage(0, ref d);
    d.uEdge = (uint)edge;
    d.rc.left = 0; d.rc.right = sw;
    if (edge == 3) { d.rc.top = sh - thickness; d.rc.bottom = sh; } else { d.rc.top = 0; d.rc.bottom = thickness; }
    if (!cover) {
      SHAppBarMessage(2, ref d);
      if (edge == 3) d.rc.top = d.rc.bottom - thickness; else d.rc.bottom = d.rc.top + thickness;
    }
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
    # Compile once, then load the saved DLL on later starts (saves about a second).
    $loaded = $false
    try {
      $sha = New-Object Security.Cryptography.SHA1Managed
      $hash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($nativeSrc))) -replace '-', '').Substring(0, 12)
      $dll = Join-Path $script:root ("native-$hash.dll")
      if (-not (Test-Path $dll)) {
        Get-ChildItem -Path $script:root -Filter 'native-*.dll' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        Add-Type -TypeDefinition $nativeSrc -OutputAssembly $dll -ErrorAction Stop
      }
      Add-Type -Path $dll -ErrorAction Stop
      $loaded = $true
    } catch { }
    if (-not $loaded -and -not ([System.Management.Automation.PSTypeName]'PillNative').Type) { Add-Type -TypeDefinition $nativeSrc }
  }
  Step 'native code compiled'
  if ($RestoreTaskbar) {
    if ($WaitPid -gt 0) { try { Wait-Process -Id $WaitPid -ErrorAction Stop } catch { } }
    [PillNative]::ShowTaskbar($true)
    Step 'taskbar restored'
    return
  }
  [void][PillNative]::SetProcessDPIAware()

  # ---------- config ----------
  $script:cfg = Get-Content -Raw -Encoding UTF8 (Join-Path $script:root 'config.json') | ConvertFrom-Json
  Step 'config loaded'
  # ---------- language (English / Hebrew) ----------
  # config.json "language": "auto" (follow Windows), "en" or "he"
  $script:langNames = @()
  try { $script:langNames += @((Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction Stop).PreferredUILanguages | Select-Object -First 1) } catch { }
  try { $script:langNames += @((Get-ItemProperty 'HKCU:\Control Panel\Desktop\MuiCached' -ErrorAction Stop).MachinePreferredUILanguages | Select-Object -First 1) } catch { }
  try { $script:langNames += @(Get-ChildItem 'HKCU:\Control Panel\International\User Profile' -ErrorAction Stop | Where-Object { $_.PSChildName -match '^[a-z]{2,3}(-|$)' } | Select-Object -First 1 | ForEach-Object { $_.PSChildName }) } catch { }
  try { $script:langNames += [Globalization.CultureInfo]::CurrentUICulture.Name } catch { }
  try { $script:langNames += [Globalization.CultureInfo]::CurrentCulture.Name } catch { }
  $script:langNames = @($script:langNames | Where-Object { $_ })
  $script:rtl = $false
  foreach ($ln in $script:langNames) {
    try { if ([Globalization.CultureInfo]::GetCultureInfo([string]$ln).TextInfo.IsRightToLeft) { $script:rtl = $true; break } } catch { }
  }
  if ($script:cfg.PSObject.Properties.Name -contains 'mirror') {
    if ($script:cfg.mirror -eq $true) { $script:rtl = $true } elseif ($script:cfg.mirror -eq $false) { $script:rtl = $false }
  }
  $script:he = $script:rtl
  if ($script:cfg.PSObject.Properties.Name -contains 'language') {
    if ($script:cfg.language -eq 'he') { $script:he = $true } elseif ($script:cfg.language -eq 'en') { $script:he = $false }
    elseif ($script:cfg.language -eq 'auto') { $script:he = [bool]($script:langNames | Where-Object { $_ -match '^he' }) }
  } else { $script:he = [bool]($script:langNames | Where-Object { $_ -match '^he' }) }
  Step ("display languages: " + ($script:langNames -join ', ') + " -> right-to-left: $($script:rtl), Hebrew text: $($script:he)")
  $script:strings = @{
    'start' = @('Start', [regex]::Unescape('\u05D4\u05EA\u05D7\u05DC'))
    'search' = @('Search', [regex]::Unescape('\u05D7\u05D9\u05E4\u05D5\u05E9'))
    'taskview' = @('Task View', [regex]::Unescape('\u05EA\u05E6\u05D5\u05D2\u05EA \u05DE\u05E9\u05D9\u05DE\u05D5\u05EA'))
    'hidden' = @('Show hidden icons', [regex]::Unescape('\u05D4\u05E6\u05D2 \u05E1\u05DE\u05DC\u05D9\u05DD \u05DE\u05D5\u05E1\u05EA\u05E8\u05D9\u05DD'))
    'inputlang' = @('Input language', [regex]::Unescape('\u05E9\u05E4\u05EA \u05E7\u05DC\u05D8'))
    'netsound' = @('Network, Sound', [regex]::Unescape('\u05E8\u05E9\u05EA, \u05E9\u05DE\u05E2'))
    'datetime' = @('Date and time', [regex]::Unescape('\u05EA\u05D0\u05E8\u05D9\u05DA \u05D5\u05E9\u05E2\u05D4'))
    'showdesk' = @('Show desktop', [regex]::Unescape('\u05D4\u05E6\u05D2 \u05E9\u05D5\u05DC\u05D7\u05DF \u05E2\u05D1\u05D5\u05D3\u05D4'))
    'newwin' = @('Open new window', [regex]::Unescape('\u05E4\u05EA\u05D7 \u05D7\u05DC\u05D5\u05DF \u05D7\u05D3\u05E9'))
    'unpin' = @('Unpin from taskbar', [regex]::Unescape('\u05D1\u05D8\u05DC \u05D4\u05E6\u05DE\u05D3\u05D4 \u05DE\u05E9\u05D5\u05E8\u05EA \u05D4\u05DE\u05E9\u05D9\u05DE\u05D5\u05EA'))
    'pin' = @('Pin to taskbar', [regex]::Unescape('\u05D4\u05E6\u05DE\u05D3 \u05DC\u05E9\u05D5\u05E8\u05EA \u05D4\u05DE\u05E9\u05D9\u05DE\u05D5\u05EA'))
    'closeall' = @('Close all windows', [regex]::Unescape('\u05E1\u05D2\u05D5\u05E8 \u05D0\u05EA \u05DB\u05DC \u05D4\u05D7\u05DC\u05D5\u05E0\u05D5\u05EA'))
    'close' = @('Close window', [regex]::Unescape('\u05E1\u05D2\u05D5\u05E8 \u05D7\u05DC\u05D5\u05DF'))
    'tray_net' = @('Network settings', [regex]::Unescape('\u05D4\u05D2\u05D3\u05E8\u05D5\u05EA \u05E8\u05E9\u05EA'))
    'tray_sound' = @('Sound settings', [regex]::Unescape('\u05D4\u05D2\u05D3\u05E8\u05D5\u05EA \u05E7\u05D5\u05DC'))
    'tray_bt' = @('Bluetooth and devices', [regex]::Unescape('Bluetooth \u05D5\u05D4\u05EA\u05E7\u05E0\u05D9\u05DD'))
    'tray_power' = @('Power and battery', [regex]::Unescape('\u05E6\u05E8\u05D9\u05DB\u05EA \u05D7\u05E9\u05DE\u05DC \u05D5\u05E1\u05D5\u05DC\u05DC\u05D4'))
    'tray_display' = @('Display settings', [regex]::Unescape('\u05D4\u05D2\u05D3\u05E8\u05D5\u05EA \u05EA\u05E6\u05D5\u05D2\u05D4'))
    'taskmgr' = @('Task Manager', [regex]::Unescape('\u05DE\u05E0\u05D4\u05DC \u05D4\u05DE\u05E9\u05D9\u05DE\u05D5\u05EA'))
    'tbsettings' = @('Taskbar settings', [regex]::Unescape('\u05D4\u05D2\u05D3\u05E8\u05D5\u05EA \u05E9\u05D5\u05E8\u05EA \u05D4\u05DE\u05E9\u05D9\u05DE\u05D5\u05EA'))
    'desktop' = @('Show the desktop', [regex]::Unescape('\u05D4\u05E6\u05D2 \u05D0\u05EA \u05E9\u05D5\u05DC\u05D7\u05DF \u05D4\u05E2\u05D1\u05D5\u05D3\u05D4'))
    'quit' = @('Quit Pillbar', [regex]::Unescape('\u05D9\u05E6\u05D9\u05D0\u05D4 \u05DE-Pillbar'))
    'lock' = @('Lock', [regex]::Unescape('\u05E0\u05E2\u05D9\u05DC\u05D4'))
    'pinned' = @('Pinned', [regex]::Unescape('\u05DE\u05D5\u05E6\u05DE\u05D3\u05D9\u05DD'))
    'runhint' = @('Type to open an app, folder or link, or search the web', [regex]::Unescape('\u05D4\u05E7\u05DC\u05D3 \u05DB\u05D3\u05D9 \u05DC\u05E4\u05EA\u05D5\u05D7 \u05D0\u05E4\u05DC\u05D9\u05E7\u05E6\u05D9\u05D4, \u05EA\u05D9\u05E7\u05D9\u05D9\u05D4 \u05D0\u05D5 \u05E7\u05D9\u05E9\u05D5\u05E8, \u05D0\u05D5 \u05D7\u05E4\u05E9 \u05D1\u05D0\u05D9\u05E0\u05D8\u05E8\u05E0\u05D8'))
    'w0' = @('Sunny', [regex]::Unescape('\u05E9\u05DE\u05E9\u05D9'))
    'w1' = @('Mostly sunny', [regex]::Unescape('\u05E9\u05DE\u05E9\u05D9 \u05D1\u05E8\u05D5\u05D1\u05D5'))
    'w2' = @('Partly cloudy', [regex]::Unescape('\u05DE\u05E2\u05D5\u05E0\u05DF \u05D7\u05DC\u05E7\u05D9\u05EA'))
    'w3' = @('Cloudy', [regex]::Unescape('\u05DE\u05E2\u05D5\u05E0\u05DF'))
    'w45' = @('Foggy', [regex]::Unescape('\u05E2\u05E8\u05E4\u05D9\u05DC\u05D9'))
    'w51' = @('Drizzle', [regex]::Unescape('\u05D8\u05E4\u05D8\u05D5\u05E3'))
    'w61' = @('Rain', [regex]::Unescape('\u05D2\u05E9\u05DD'))
    'w71' = @('Snow', [regex]::Unescape('\u05E9\u05DC\u05D2'))
    'w80' = @('Showers', [regex]::Unescape('\u05DE\u05DE\u05D8\u05E8\u05D9\u05DD'))
    'w85' = @('Snow showers', [regex]::Unescape('\u05DE\u05DE\u05D8\u05E8\u05D9 \u05E9\u05DC\u05D2'))
    'w95' = @('Thunderstorms', [regex]::Unescape('\u05E1\u05D5\u05E4\u05D5\u05EA \u05E8\u05E2\u05DE\u05D9\u05DD'))
  }
  $script:nameHe = @{
    'File Explorer' = [regex]::Unescape('\u05E1\u05D9\u05D9\u05E8 \u05D4\u05E7\u05D1\u05E6\u05D9\u05DD')
    'Microsoft Edge' = [regex]::Unescape('Microsoft Edge')
    'Edge' = [regex]::Unescape('Edge')
    'Settings' = [regex]::Unescape('\u05D4\u05D2\u05D3\u05E8\u05D5\u05EA')
    'Notepad' = [regex]::Unescape('\u05E4\u05E0\u05E7\u05E1 \u05E8\u05E9\u05D9\u05DE\u05D5\u05EA')
    'Calculator' = [regex]::Unescape('\u05DE\u05D7\u05E9\u05D1\u05D5\u05DF')
    'Paint' = [regex]::Unescape('Paint')
    'Task Manager' = [regex]::Unescape('\u05DE\u05E0\u05D4\u05DC \u05D4\u05DE\u05E9\u05D9\u05DE\u05D5\u05EA')
    'Control Panel' = [regex]::Unescape('\u05DC\u05D5\u05D7 \u05D4\u05D1\u05E7\u05E8\u05D4')
    'Command Prompt' = [regex]::Unescape('\u05E9\u05D5\u05E8\u05EA \u05D4\u05E4\u05E7\u05D5\u05D3\u05D4')
    'PowerShell' = [regex]::Unescape('PowerShell')
    'Snipping Tool' = [regex]::Unescape('\u05DB\u05DC\u05D9 \u05D4\u05D7\u05D9\u05EA\u05D5\u05DA')
    'Run...' = [regex]::Unescape('\u05D4\u05E4\u05E2\u05DC\u05D4...')
  }
  function L([string]$k) { $e = $script:strings[$k]; if ($null -eq $e) { return $k }; if ($script:he) { return $e[1] } else { return $e[0] } }
  function Tn([string]$n) { if ($script:he -and $script:nameHe.ContainsKey($n)) { return $script:nameHe[$n] } else { return $n } }

  $script:barH = if ($cfg.height) { [double]$cfg.height } else { 48 }
  $script:cover = if ($cfg.PSObject.Properties.Name -contains 'coverTaskbar') { [bool]$cfg.coverTaskbar } else { $true }
  $script:bc = New-Object Windows.Media.BrushConverter
  $script:native = if ($cfg.PSObject.Properties.Name -contains 'useWindowsMenus') { [bool]$cfg.useWindowsMenus } else { $true }
  $script:hideTaskbar = if ($cfg.PSObject.Properties.Name -contains 'hideWindowsTaskbar') { [bool]$cfg.hideWindowsTaskbar } else { $true }
  $script:blur = if ($cfg.PSObject.Properties.Name -contains 'acrylic') { [bool]$cfg.acrylic } else { $false }

  # ---------- theme (follows Windows light/dark) ----------
  $light = $false
  $themeName = if ($cfg.theme) { [string]$cfg.theme } else { 'auto' }
  if ($themeName -eq 'light') { $light = $true }
  elseif ($themeName -eq 'auto') {
    try {
      $v = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).SystemUsesLightTheme
      $light = ($v -eq 1)
    } catch { }
  }
  if ($light) {
    $pal = @{ BarBg = '#F5F3F3F3'; Border = '#1A000000'; ActiveBg = '#B3FFFFFF'; Hover = '#12000000'; Press = '#0A000000'; Fg = '#1B1B1B'; Fg2 = '#5C5C5C';
              BarBgBlur = '#D8F3F3F3'; Accent = '#005FB8'; Inactive = '#7A7A7A'; Logo = '#0078D4'; PopBg = '#F7F3F3F3'; PopBorder = '#22000000';
              SearchBg = '#E6FFFFFF'; FooterBg = '#F0E6E9EF'; Tile = '#0F000000'; SBox = '#EBFFFFFF'; SBoxB = '#1A000000'; SBoxH = '#FFFFFFFF' }
  } else {
    $pal = @{ BarBg = '#F21F1F1F'; Border = '#18FFFFFF'; ActiveBg = '#17FFFFFF'; Hover = '#1AFFFFFF'; Press = '#0DFFFFFF'; Fg = '#FFFFFF'; Fg2 = '#C8C8C8';
              BarBgBlur = '#D8202020'; Accent = '#60CDFF'; Inactive = '#9B9B9B'; Logo = '#4CC2FF'; PopBg = '#F72C2C2C'; PopBorder = '#2AFFFFFF';
              SearchBg = '#1FFFFFFF'; FooterBg = '#F41C1C1C'; Tile = '#14FFFFFF'; SBox = '#E63A3A3A'; SBoxB = '#1FFFFFFF'; SBoxH = '#F04A4A4A' }
  }
  if ($cfg.accent) { $pal.Accent = [string]$cfg.accent; $pal.Logo = [string]$cfg.accent }
  $script:pal = $pal
  $script:acrylic = if ($light) { [Convert]::ToUInt32('55F8F1EE', 16) } else { [Convert]::ToUInt32('55202020', 16) }
  function Get-Brush([string]$c) { return $script:bc.ConvertFromString($c) }
  $script:fgBrush = Get-Brush $pal.Fg
  $script:fg2Brush = Get-Brush $pal.Fg2
  $script:accentBrush = Get-Brush $pal.Accent
  $script:inactiveBrush = Get-Brush $pal.Inactive
  $script:glyphFont = New-Object Windows.Media.FontFamily('Segoe Fluent Icons, Segoe MDL2 Assets, Segoe UI Emoji, Segoe UI')

  # ---------- window ----------
  $xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="@@ALLOWT@@" Background="Transparent"
        ShowInTaskbar="False" Topmost="True" ResizeMode="NoResize"
        Title="Pillbar" UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display"
        FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Resources>
    <Style x:Key="Chip" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="@@FG@@"/>
      <Setter Property="Padding" Value="10,0"/>
      <Setter Property="Margin" Value="0"/>
      <Setter Property="Cursor" Value="Arrow"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="5" Padding="{TemplateBinding Padding}">
              <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="@@HOVER@@"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="Bd" Property="Background" Value="@@PRESS@@"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SearchBox" TargetType="Button">
      <Setter Property="Foreground" Value="@@FG@@"/>
      <Setter Property="Cursor" Value="Arrow"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="@@SBOX@@" BorderBrush="@@SBORDER@@" BorderThickness="1" CornerRadius="17">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Stretch"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="@@SBOXH@@"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Border x:Name="Root" Background="@@ROOTBG@@" BorderBrush="@@BORDER@@" BorderThickness="0,1,0,0">
    <Grid Margin="6,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <StackPanel x:Name="Weather" Grid.Column="0" Orientation="Horizontal" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="10,0,0,0" Visibility="Collapsed">
        <TextBlock x:Name="WeatherGlyph" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="26" VerticalAlignment="Center" Foreground="#F5A623" Text="&#xE706;"/>
        <StackPanel Margin="10,0,0,0" VerticalAlignment="Center">
          <TextBlock x:Name="WeatherTemp" FontSize="12" Foreground="@@FG@@"/>
          <TextBlock x:Name="WeatherDesc" FontSize="12" Foreground="@@FG@@"/>
        </StackPanel>
      </StackPanel>
      <StackPanel x:Name="Center" Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" HorizontalAlignment="Center">
        <Button x:Name="StartBtn" Style="{StaticResource Chip}" Width="44" Height="40" Padding="0" ToolTip="@@T_start@@">
          <UniformGrid Rows="2" Columns="2" Width="17" Height="17">
            <Rectangle Fill="@@LOGO@@" Margin="0.8" RadiusX="1" RadiusY="1"/>
            <Rectangle Fill="@@LOGO@@" Margin="0.8" RadiusX="1" RadiusY="1"/>
            <Rectangle Fill="@@LOGO@@" Margin="0.8" RadiusX="1" RadiusY="1"/>
            <Rectangle Fill="@@LOGO@@" Margin="0.8" RadiusX="1" RadiusY="1"/>
          </UniformGrid>
        </Button>
        <Button x:Name="SearchBtn" Style="{StaticResource SearchBox}" Width="219" Height="36" Margin="3,0,3,0" ToolTip="@@T_search@@">
          <Grid>
            <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14" Foreground="@@FG@@" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="14,0,0,0"/>
            <TextBlock Text="@@T_search@@" FontSize="13" Foreground="@@FG@@" Opacity="0.75" HorizontalAlignment="Left" VerticalAlignment="Center" Margin="42,0,0,0"/>
          </Grid>
        </Button>
        <Button x:Name="TaskViewBtn" Style="{StaticResource Chip}" Width="44" Height="40" Padding="0" ToolTip="@@T_taskview@@">
          <TextBlock Text="&#xE7C4;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" Foreground="@@FG@@"/>
        </Button>
        <StackPanel x:Name="Items" Orientation="Horizontal"/>
      </StackPanel>
      <StackPanel x:Name="Tray" Grid.Column="2" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
        <Button x:Name="ChevBtn" Style="{StaticResource Chip}" Width="30" Height="40" Padding="0" ToolTip="@@T_hidden@@">
          <TextBlock Text="&#xE70E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="11" Foreground="@@FG@@"/>
        </Button>
        <Button x:Name="LangBtn" Style="{StaticResource Chip}" Height="40" Padding="9,0" ToolTip="@@T_inputlang@@">
          <TextBlock x:Name="LangText" FontSize="12" Foreground="@@FG@@" TextAlignment="Center" LineHeight="15" LineStackingStrategy="BlockLineHeight"/>
        </Button>
        <Button x:Name="QuickBtn" Style="{StaticResource Chip}" Height="40" Padding="10,0" ToolTip="@@T_netsound@@">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="WifiGlyph" Text="&#xE701;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="@@FG@@" VerticalAlignment="Center"/>
            <TextBlock x:Name="VolGlyph" Text="&#xE767;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="@@FG@@" VerticalAlignment="Center" Margin="12,0,0,0"/>
          </StackPanel>
        </Button>
        <Button x:Name="ClockBtn" Style="{StaticResource Chip}" Height="40" Padding="9,0" ToolTip="@@T_datetime@@">
          <StackPanel>
            <TextBlock x:Name="ClockTime" FontSize="12" Foreground="@@FG@@" HorizontalAlignment="Right" LineHeight="15" LineStackingStrategy="BlockLineHeight"/>
            <TextBlock x:Name="ClockDate" FontSize="12" Foreground="@@FG@@" HorizontalAlignment="Right" LineHeight="15" LineStackingStrategy="BlockLineHeight"/>
          </StackPanel>
        </Button>
        <Button x:Name="DesktopBtn" Style="{StaticResource Chip}" Width="8" Height="48" Padding="0" Margin="2,0,0,0" ToolTip="@@T_showdesk@@"/>
      </StackPanel>
    </Grid>
  </Border>
</Window>
'@
  $xamlText = $xamlText.Replace('@@FG@@', $pal.Fg).Replace('@@HOVER@@', $pal.Hover).Replace('@@PRESS@@', $pal.Press).Replace('@@BARBG@@', $pal.BarBg).Replace('@@ROOTBG@@', $(if ($script:blur) { $pal.BarBgBlur } else { $pal.BarBg })).Replace('@@ALLOWT@@', $(if ($script:blur) { 'False' } else { 'True' })).Replace('@@BORDER@@', $pal.Border).Replace('@@LOGO@@', $pal.Logo).Replace('@@SBOX@@', $pal.SBox).Replace('@@SBORDER@@', $pal.SBoxB).Replace('@@SBOXH@@', $pal.SBoxH)
  foreach ($k in @($script:strings.Keys)) { $xamlText = $xamlText.Replace("@@T_$k@@", [Security.SecurityElement]::Escape((L $k))) }
  [xml]$xaml = $xamlText
  $script:win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
  $win = $script:win
  Step 'window created'
  $script:items = $win.FindName('Items')
  $script:chip = $win.FindResource('Chip')
  $startBtn = $win.FindName('StartBtn')
  $searchBtn = $win.FindName('SearchBtn')
  $script:searchBox = $searchBtn
  $script:clockTime = $win.FindName('ClockTime')
  $script:clockDate = $win.FindName('ClockDate')
  $langText = $win.FindName('LangText')
  $win.Height = $script:barH
  $win.Left = -32000; $win.Top = -32000   # start off-screen; Dock-Bar moves it into place
  $isTop = ($cfg.position -eq 'top')
  if ($isTop) { $win.FindName('Root').BorderThickness = New-Object Windows.Thickness(0, 0, 0, 1) }
  if ($cfg.align -eq 'left') {
    $center = $win.FindName('Center')
    [Windows.Controls.Grid]::SetColumn($center, 0)
    $center.HorizontalAlignment = 'Left'
  }
  $script:wCity = ''
  if ($cfg.weather) {
    if ($cfg.weather -is [string]) { $script:wCity = $cfg.weather } elseif ($cfg.weather.city) { $script:wCity = [string]$cfg.weather.city }
  }
  if ($script:wCity -and $cfg.align -ne 'left') { $win.FindName('Weather').Visibility = 'Visible' }
  $script:wJob = $null
  $script:wLast = [DateTime]::MinValue
  try {
    $ci = [System.Globalization.CultureInfo]::InstalledUICulture
    $reg = if ($ci.Name -match '-([A-Za-z]{2})$') { $Matches[1].ToUpper() } else { '' }
    $langText.Text = $ci.ThreeLetterISOLanguageName.ToUpper() + $(if ($reg) { "`n" + $reg } else { '' })
  } catch { $langText.Text = 'ENG' + "`n" + 'US' }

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

  function Invoke-RunText([string]$cmd) {
    try { Start-Process -FilePath $cmd -ErrorAction Stop }
    catch { try { Start-Process ('https://www.bing.com/search?q=' + [Uri]::EscapeDataString($cmd)) } catch { } }
  }

  # ---------- icons ----------
  $script:iconCache = @{}
  function Get-FileIcon([string]$path) {
    if (-not $path) { return $null }
    if ($script:iconCache.ContainsKey($path)) { return $script:iconCache[$path] }
    $res = $null
    try {
      $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($path)
      $src = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ico.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
      $src.Freeze()
      $res = $src
    } catch { }
    $script:iconCache[$path] = $res
    return $res
  }

  $script:procCache = @{}
  function Get-ProcInfo([uint32]$procId) {
    if ($script:procCache.ContainsKey($procId)) { return $script:procCache[$procId] }
    $name = ''; $path = $null
    try {
      $p = [Diagnostics.Process]::GetProcessById($procId)
      $name = $p.ProcessName
      try { $path = $p.MainModule.FileName } catch { }
    } catch { }
    $o = [pscustomobject]@{ Name = $name; Path = $path }
    $script:procCache[$procId] = $o
    return $o
  }

  function Resolve-Exe([string]$run) {
    if (-not $run) { return $null }
    if ($run -match '^[A-Za-z][A-Za-z0-9+.\-]+:') { return $null }   # link or ms-settings: style address
    if (Test-Path -LiteralPath $run -PathType Leaf) { return (Resolve-Path -LiteralPath $run).Path }
    $c = Get-Command $run -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    foreach ($hive in 'HKLM', 'HKCU') {
      try {
        $k = "${hive}:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$run"
        $v = (Get-ItemProperty -LiteralPath $k -ErrorAction Stop).'(default)'
        if ($v) { return $v.Trim('"') }
      } catch { }
    }
    return $null
  }

  # ---------- pinned apps ----------
  function Get-ImportedPins {
    $out = @()
    try {
      $dir = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
      if (-not (Test-Path -LiteralPath $dir)) { return $out }
      $wsh = New-Object -ComObject WScript.Shell
      foreach ($f in (Get-ChildItem -LiteralPath $dir -Filter *.lnk | Sort-Object CreationTime)) {
        try {
          $l = $wsh.CreateShortcut($f.FullName)
          if ($l.TargetPath -and (Test-Path -LiteralPath $l.TargetPath -PathType Leaf)) {
            $out += [pscustomobject]@{ name = $f.BaseName; icon = [string][char]0xE737; run = $l.TargetPath; args = $l.Arguments }
          }
        } catch { }
      }
    } catch { }
    return $out
  }
  $script:pinsPath = Join-Path $script:root 'pins.json'
  $script:pinList = @($cfg.pinned)
  $havePins = $false
  if (Test-Path -LiteralPath $script:pinsPath) {
    try {
      $saved = @(Get-Content -Raw -Encoding UTF8 $script:pinsPath | ConvertFrom-Json)
      $script:pinList = $saved; $havePins = $true
    } catch { Step "could not read pins.json: $($_.Exception.Message)" }
  }
  if (-not $havePins -and $cfg.importPinned -ne $false) {
    $imported = @(Get-ImportedPins)
    Step "imported $($imported.Count) pinned apps from the Windows taskbar"
    if ($imported.Count -gt 0) { $script:pinList = $imported }
  }

  function Build-Pins {
    $script:pins = @()
    foreach ($it in @($script:pinList)) {
      $exe = Resolve-Exe $it.run
      $key = ''
      if ($exe) { $key = [IO.Path]::GetFileNameWithoutExtension($exe).ToLower() }
      $script:pins += [pscustomobject]@{ Item = $it; Icon = (Get-FileIcon $exe); Key = $key; Exe = $exe }
    }
  }
  function Save-Pins {
    try { ConvertTo-Json -InputObject @($script:pinList) -Depth 3 | Set-Content -Path $script:pinsPath -Encoding UTF8 }
    catch { Step "could not save pins: $($_.Exception.Message)" }
  }
  Build-Pins
  Step "pinned apps ready ($($script:pins.Count))"

  # ---------- taskbar buttons ----------
  function New-IconButton($icon, $glyph, $tip, $state, $tag) {
    $btn = New-Object Windows.Controls.Button
    $btn.Style = $script:chip; $btn.Width = 44; $btn.Height = 40; $btn.Padding = New-Object Windows.Thickness(0)
    $btn.Margin = New-Object Windows.Thickness(0)
    $btn.ToolTip = $tip; $btn.Tag = $tag
    $g = New-Object Windows.Controls.Grid; $g.Width = 44; $g.Height = 40
    if ($icon) {
      $img = New-Object Windows.Controls.Image
      $img.Source = $icon; $img.Width = 24; $img.Height = 24
      $img.HorizontalAlignment = 'Center'; $img.VerticalAlignment = 'Center'; $img.Margin = New-Object Windows.Thickness(0, 0, 0, 3)
      [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
      [void]$g.Children.Add($img)
    } else {
      $gl = New-Glyph $glyph 18 $script:fgBrush
      $gl.Margin = New-Object Windows.Thickness(0, 0, 0, 3)
      [void]$g.Children.Add($gl)
    }
    if ($state -ne 'none') {
      $bar = New-Object Windows.Shapes.Rectangle
      $bar.Height = 3; $bar.RadiusX = 1.5; $bar.RadiusY = 1.5
      $bar.VerticalAlignment = 'Bottom'; $bar.HorizontalAlignment = 'Center'; $bar.Margin = New-Object Windows.Thickness(0, 0, 0, 2)
      if ($state -eq 'active') { $bar.Width = 16; $bar.Fill = $script:accentBrush; $btn.Background = Get-Brush $script:pal.ActiveBg } else { $bar.Width = 6; $bar.Fill = $script:inactiveBrush }
      [void]$g.Children.Add($bar)
    }
    $btn.Content = $g
    return $btn
  }

  $script:lastFg = [IntPtr]::Zero
  $script:lastSig = ''

  function Select-Window($hs) {
    $hs = @($hs)
    $idx = -1
    for ($i = 0; $i -lt $hs.Count; $i++) { if ($hs[$i] -eq $script:lastFg) { $idx = $i; break } }
    if ($idx -ge 0 -and -not [PillNative]::IsMinimized($hs[$idx])) {
      if ($hs.Count -gt 1) { $next = $hs[($idx + 1) % $hs.Count]; [PillNative]::Activate($next); $script:lastFg = $next }
      else { [PillNative]::Minimize($hs[$idx]) }
    } else {
      [PillNative]::Activate($hs[0]); $script:lastFg = $hs[0]
    }
  }

  function Invoke-ItemClick($t) {
    $hs = @($t.Handles)
    if ($hs.Count -eq 0) { if ($t.Item) { Invoke-Launch $t.Item } }
    else { Select-Window $hs }
    $script:lastSig = ''
    Update-Items
  }

  # ---------- right-click menus, pin / unpin, middle-click ----------
  function Start-NewInstance($t) {
    if ($t.Item) { Invoke-Launch $t.Item }
    elseif ($t.Path) { Start-Process -FilePath $t.Path }
  }
  function Pin-App($t) {
    $desc = ''
    try { $desc = (Get-Item -LiteralPath $t.Path).VersionInfo.FileDescription } catch { }
    if (-not $desc) { $desc = [IO.Path]::GetFileNameWithoutExtension($t.Path) }
    $script:pinList = @($script:pinList) + [pscustomobject]@{ name = $desc; icon = [string][char]0xE737; run = $t.Path; args = '' }
    Save-Pins; Build-Pins
  }
  function Unpin-App($t) {
    $script:pinList = @($script:pinList | Where-Object { -not ($_.run -eq $t.Item.run -and [string]$_.args -eq [string]$t.Item.args) })
    Save-Pins; Build-Pins
  }
  function Invoke-MenuCommand($c) {
    switch ($c.Cmd) {
      'new' { Start-NewInstance $c.Arg }
      'pin' { Pin-App $c.Arg }
      'unpin' { Unpin-App $c.Arg }
      'close' { foreach ($h in @($c.Arg)) { [PillNative]::Close($h) } }
      'taskmgr' { Start-Process taskmgr.exe }
      'tbsettings' { Start-Process 'ms-settings:taskbar' }
      'uri' { Start-Process $c.Arg }
      'desktop' { (New-Object -ComObject Shell.Application).ToggleDesktop() }
      'quit' { $script:win.Close() }
    }
    $script:lastSig = ''
  }

  function Show-ContextMenu($anchor, $entries, $rect) {
    $p = New-Object Windows.Controls.Primitives.Popup
    $p.AllowsTransparency = $true; $p.StaysOpen = $false; $p.PopupAnimation = 'Fade'
    $p.PlacementTarget = $anchor
    if ($rect) { $p.PlacementRectangle = $rect }
    $p.Placement = if ($script:isTop) { 'Bottom' } else { 'Top' }
    $b = New-Object Windows.Controls.Border
    $b.Margin = New-Object Windows.Thickness(12, 12, 12, 8)
    $b.Background = Get-Brush $script:pal.PopBg
    $b.BorderBrush = Get-Brush $script:pal.PopBorder; $b.BorderThickness = New-Object Windows.Thickness(1)
    $b.CornerRadius = New-Object Windows.CornerRadius(8); $b.Padding = New-Object Windows.Thickness(4)
    $sh = New-Object Windows.Media.Effects.DropShadowEffect
    $sh.BlurRadius = 20; $sh.ShadowDepth = 4; $sh.Opacity = 0.3
    $b.Effect = $sh
    if ($script:he) { $b.FlowDirection = 'RightToLeft' }
    $col = New-Object Windows.Controls.StackPanel
    foreach ($en in $entries) {
      if ($en.Cmd -eq '-') {
        $sp = New-Object Windows.Controls.Border
        $sp.Height = 1; $sp.Background = Get-Brush $script:pal.PopBorder; $sp.Margin = New-Object Windows.Thickness(8, 4, 8, 4)
        [void]$col.Children.Add($sp); continue
      }
      $bt = New-Object Windows.Controls.Button
      $bt.Style = $script:chip; $bt.Height = 34; $bt.Padding = New-Object Windows.Thickness(12, 0, 12, 0)
      $tx = New-Object Windows.Controls.TextBlock
      $tx.Text = $en.Text; $tx.Foreground = $script:fgBrush; $tx.FontSize = 13; $tx.Width = 188
      $tx.VerticalAlignment = 'Center'; $tx.TextAlignment = 'Left'
      $bt.Content = $tx; $bt.Tag = $en
      $bt.Add_Click({ param($s, $e) $script:ctxPopup.IsOpen = $false; try { Invoke-MenuCommand $s.Tag } catch { Step "menu command error: $($_ | Out-String)" } })
      [void]$col.Children.Add($bt)
    }
    $b.Child = $col
    $p.Child = $b
    $script:ctxPopup = $p
    $p.IsOpen = $true
  }

  function Show-AppMenu($btn) {
    $t = $btn.Tag
    $entries = @()
    if (($t.Pinned -and $t.Item) -or $t.Path) { $entries += [pscustomobject]@{ Text = (L 'newwin'); Cmd = 'new'; Arg = $t } }
    if ($t.Pinned) { $entries += [pscustomobject]@{ Text = (L 'unpin'); Cmd = 'unpin'; Arg = $t } }
    elseif ($t.Path) { $entries += [pscustomobject]@{ Text = (L 'pin'); Cmd = 'pin'; Arg = $t } }
    $n = @($t.Handles).Count
    if ($n -gt 0) {
      $label = if ($n -gt 1) { L 'closeall' } else { L 'close' }
      $entries += [pscustomobject]@{ Text = $label; Cmd = 'close'; Arg = @($t.Handles) }
    }
    if ($entries.Count -gt 0) { Show-ContextMenu $btn $entries $null }
  }

  function Add-ItemEvents($btn) {
    $btn.Add_Click({ param($s, $e) try { Invoke-ItemClick $s.Tag } catch { Step "click error: $($_ | Out-String)" } })
    $btn.Add_MouseRightButtonUp({ param($s, $e) try { Show-AppMenu $s } catch { Step "menu error: $($_ | Out-String)" }; $e.Handled = $true })
    $btn.Add_PreviewMouseUp({
      param($s, $e)
      if ($e.ChangedButton -eq 'Middle') { try { Start-NewInstance $s.Tag } catch { Step "new window error: $($_ | Out-String)" }; $e.Handled = $true }
    })
  }

  function Update-Items {
    $raw = @([PillNative]::GetWindows($script:ownPid))
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append($script:lastFg)
    foreach ($w in $raw) { [void]$sb.Append('|').Append($w.Handle).Append('~').Append($w.Title).Append('~').Append($w.Minimized) }
    $sig = $sb.ToString()
    if ($sig -eq $script:lastSig) { return }
    $script:lastSig = $sig
    $wins = @()
    foreach ($w in $raw) {
      $info = Get-ProcInfo $w.Pid
      $wins += [pscustomobject]@{ Handle = $w.Handle; Title = $w.Title; Minimized = $w.Minimized; Name = $info.Name.ToLower(); Path = $info.Path }
    }
    $script:items.Children.Clear()
    $used = @{}
    foreach ($pin in $script:pins) {
      $mine = @()
      if ($pin.Key) { $mine = @($wins | Where-Object { $_.Name -eq $pin.Key }) }
      foreach ($m in $mine) { $used["$($m.Handle)"] = $true }
      $state = 'none'
      if ($mine.Count -gt 0) {
        $state = 'open'
        foreach ($m in $mine) { if ($m.Handle -eq $script:lastFg -and -not $m.Minimized) { $state = 'active' } }
      }
      $tag = [pscustomobject]@{ Item = $pin.Item; Handles = @($mine | ForEach-Object { $_.Handle }); Path = $pin.Exe; Pinned = $true }
      $btn = New-IconButton $pin.Icon $pin.Item.icon (Tn $pin.Item.name) $state $tag
      Add-ItemEvents $btn
      [void]$script:items.Children.Add($btn)
    }
    foreach ($w in $wins) {
      if ($used.ContainsKey("$($w.Handle)")) { continue }
      $state = 'open'
      if ($w.Handle -eq $script:lastFg -and -not $w.Minimized) { $state = 'active' }
      $tag = [pscustomobject]@{ Item = $null; Handles = @($w.Handle); Path = $w.Path; Pinned = $false }
      $btn = New-IconButton (Get-FileIcon $w.Path) ([string][char]0xE737) $w.Title $state $tag
      Add-ItemEvents $btn
      [void]$script:items.Children.Add($btn)
    }
  }

  # ---------- start menu (built on first use) ----------
  $script:menuInit = {
  $popup = New-Object Windows.Controls.Primitives.Popup
  $popup.AllowsTransparency = $true; $popup.StaysOpen = $false
  $popup.PlacementTarget = $win
  $popup.Placement = if ($isTop) { 'Bottom' } else { 'Top' }
  $popup.PopupAnimation = 'Fade'
  $script:popup = $popup
  $popW = 560

  $outer = New-Object Windows.Controls.Border
  $outer.Margin = New-Object Windows.Thickness(14, 14, 14, 10)
  $outer.Width = $popW
  $outer.Background = Get-Brush $pal.PopBg
  $outer.BorderBrush = Get-Brush $pal.PopBorder; $outer.BorderThickness = New-Object Windows.Thickness(1)
  $outer.CornerRadius = New-Object Windows.CornerRadius(8)
  $shadow = New-Object Windows.Media.Effects.DropShadowEffect
  $shadow.BlurRadius = 28; $shadow.ShadowDepth = 6; $shadow.Opacity = 0.35
  $outer.Effect = $shadow
  if ($script:he) { $outer.FlowDirection = 'RightToLeft' }
  $stack = New-Object Windows.Controls.StackPanel
  $outer.Child = $stack

  $top = New-Object Windows.Controls.Border
  $top.Padding = New-Object Windows.Thickness(28, 26, 28, 20)
  $topStack = New-Object Windows.Controls.StackPanel
  $top.Child = $topStack
  [void]$stack.Children.Add($top)

  # search / run box
  $searchWrap = New-Object Windows.Controls.Border
  $searchWrap.Height = 38; $searchWrap.CornerRadius = New-Object Windows.CornerRadius(19)
  $searchWrap.Background = Get-Brush $pal.SearchBg
  $searchWrap.BorderBrush = Get-Brush $pal.PopBorder; $searchWrap.BorderThickness = New-Object Windows.Thickness(1)
  $sg = New-Object Windows.Controls.Grid
  $sIcon = New-Glyph ([string][char]0xE721) 14 $script:fg2Brush
  $sIcon.HorizontalAlignment = 'Left'; $sIcon.Margin = New-Object Windows.Thickness(15, 0, 0, 0)
  $script:runBox = New-Object Windows.Controls.TextBox
  $runBox.Background = [Windows.Media.Brushes]::Transparent; $runBox.BorderThickness = New-Object Windows.Thickness(0)
  $runBox.Foreground = $script:fgBrush; $runBox.CaretBrush = $script:fgBrush; $runBox.FontSize = 13.5
  $runBox.VerticalContentAlignment = 'Center'; $runBox.Margin = New-Object Windows.Thickness(42, 0, 14, 0)
  $script:runHint = New-Object Windows.Controls.TextBlock
  $runHint.Text = (L 'runhint')
  $runHint.Foreground = $script:fg2Brush; $runHint.FontSize = 13.5; $runHint.IsHitTestVisible = $false
  $runHint.VerticalAlignment = 'Center'; $runHint.Margin = New-Object Windows.Thickness(43, 0, 14, 0)
  [void]$sg.Children.Add($sIcon); [void]$sg.Children.Add($runHint); [void]$sg.Children.Add($runBox)
  $searchWrap.Child = $sg
  [void]$topStack.Children.Add($searchWrap)
  $runBox.Add_TextChanged({ $script:runHint.Visibility = if ($script:runBox.Text.Length -gt 0) { 'Collapsed' } else { 'Visible' } })
  $runBox.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Escape') { $script:popup.IsOpen = $false; return }
    if ($e.Key -eq 'Return' -and $s.Text.Trim()) {
      $cmd = $s.Text.Trim(); $s.Text = ''; $script:popup.IsOpen = $false
      Invoke-RunText $cmd
    }
  })

  $pinnedLbl = New-Object Windows.Controls.TextBlock
  $pinnedLbl.Text = (L 'pinned'); $pinnedLbl.FontSize = 14; $pinnedLbl.FontWeight = 'SemiBold'
  $pinnedLbl.Foreground = $script:fgBrush; $pinnedLbl.Margin = New-Object Windows.Thickness(4, 24, 0, 12)
  [void]$topStack.Children.Add($pinnedLbl)

  $grid = New-Object Windows.Controls.Primitives.UniformGrid
  $grid.Columns = 6
  foreach ($it in @($cfg.menu)) {
    $btn = New-Object Windows.Controls.Button
    $btn.Style = $script:chip; $btn.Height = 84; $btn.Margin = New-Object Windows.Thickness(1)
    $btn.Padding = New-Object Windows.Thickness(2, 6, 2, 6); $btn.Tag = $it
    $col = New-Object Windows.Controls.StackPanel
    $ic = Get-FileIcon (Resolve-Exe $it.run)
    if ($ic) {
      $img = New-Object Windows.Controls.Image
      $img.Source = $ic; $img.Width = 32; $img.Height = 32; $img.HorizontalAlignment = 'Center'
      [Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'HighQuality')
      [void]$col.Children.Add($img)
    } else {
      $gl = New-Glyph $it.icon 26 $script:accentBrush; $gl.Height = 32
      [void]$col.Children.Add($gl)
    }
    $n = New-Object Windows.Controls.TextBlock
    $n.Text = (Tn $it.name); $n.Foreground = $script:fgBrush; $n.FontSize = 12; $n.TextAlignment = 'Center'
    $n.TextTrimming = 'CharacterEllipsis'; $n.MaxWidth = 76; $n.Margin = New-Object Windows.Thickness(0, 8, 0, 0)
    [void]$col.Children.Add($n)
    $btn.Content = $col
    $btn.Add_Click({ param($s, $e) $script:popup.IsOpen = $false; Invoke-Launch $s.Tag })
    [void]$grid.Children.Add($btn)
  }
  [void]$topStack.Children.Add($grid)

  # footer: user name, lock, quit
  $footer = New-Object Windows.Controls.Border
  $footer.Background = Get-Brush $pal.FooterBg
  $footer.CornerRadius = New-Object Windows.CornerRadius(0, 0, 8, 8)
  $footer.Padding = New-Object Windows.Thickness(28, 12, 20, 12)
  $fg = New-Object Windows.Controls.Grid
  $who = New-Object Windows.Controls.StackPanel; $who.Orientation = 'Horizontal'; $who.HorizontalAlignment = 'Left'
  $av = New-Object Windows.Controls.Border
  $av.Width = 30; $av.Height = 30; $av.CornerRadius = New-Object Windows.CornerRadius(15); $av.Background = Get-Brush $pal.Tile
  $av.Child = New-Glyph ([string][char]0xE77B) 14 $script:fgBrush
  $nm = New-Object Windows.Controls.TextBlock
  $nm.Text = $env:USERNAME; $nm.Foreground = $script:fgBrush; $nm.FontSize = 13; $nm.VerticalAlignment = 'Center'; $nm.Margin = New-Object Windows.Thickness(10, 0, 0, 0)
  [void]$who.Children.Add($av); [void]$who.Children.Add($nm)
  $acts = New-Object Windows.Controls.StackPanel; $acts.Orientation = 'Horizontal'; $acts.HorizontalAlignment = 'Right'
  $lock = New-Object Windows.Controls.Button
  $lock.Style = $script:chip; $lock.Width = 38; $lock.Height = 34; $lock.Padding = New-Object Windows.Thickness(0)
  $lock.Content = New-Glyph ([string][char]0xE72E) 15 $script:fgBrush; $lock.ToolTip = (L 'lock')
  $lock.Add_Click({ $script:popup.IsOpen = $false; Start-Process rundll32.exe -ArgumentList 'user32.dll,LockWorkStation' })
  $quit = New-Object Windows.Controls.Button
  $quit.Style = $script:chip; $quit.Width = 38; $quit.Height = 34; $quit.Padding = New-Object Windows.Thickness(0)
  $quit.Content = New-Glyph ([string][char]0xE7E8) 15 $script:fgBrush; $quit.ToolTip = (L 'quit')
  $quit.Add_Click({ $script:popup.IsOpen = $false; $script:win.Close() })
  [void]$acts.Children.Add($lock); [void]$acts.Children.Add($quit)
  [void]$fg.Children.Add($who); [void]$fg.Children.Add($acts)
  $footer.Child = $fg
  [void]$stack.Children.Add($footer)
  $popup.Child = $outer
  $script:popW = $popW
  $script:popupClosedAt = [DateTime]::MinValue
  $popup.Add_Closed({ $script:popupClosedAt = Get-Date })
  $popup.Add_Opened({ [void]$script:runBox.Dispatcher.BeginInvoke([Action]{ [void]$script:runBox.Focus() }) })
  Step 'menu built'
  }
  $script:menuBuilt = $false
  function Ensure-Menu {
    if (-not $script:menuBuilt) { $script:menuBuilt = $true; . $script:menuInit }
  }
  function Show-Menu {
    Ensure-Menu
    if (((Get-Date) - $script:popupClosedAt).TotalMilliseconds -lt 250) { return }   # click that just closed it
    if ($script:popup.IsOpen) { $script:popup.IsOpen = $false; return }
    $w = $script:win.ActualWidth
    $total = $script:popW + 28
    $y = 0; if ($script:isTop) { $y = $script:win.ActualHeight }
    $script:popup.PlacementRectangle = New-Object Windows.Rect((($w - $total) / 2), $y, $total, 0)
    $script:popup.IsOpen = $true
  }
  $script:isTop = $isTop
  # With useWindowsMenus the real Windows Start, Search and flyouts open (same keys as Win, Win+S ...).
  $startBtn.Add_Click({ try { if ($script:native) { $script:searchModeAt = [DateTime]::MinValue; $script:searchBox.Visibility = 'Visible'; [PillNative]::WinCombo(0) } else { Show-Menu } } catch { Step "start error: $($_ | Out-String)" } })
  $searchBtn.Add_Click({ try { if ($script:native) { $script:searchModeAt = Get-Date; [PillNative]::WinCombo(0x53) } else { Show-Menu } } catch { Step "search error: $($_ | Out-String)" } })
  $startBtn.Add_MouseRightButtonUp({ param($s, $e) try { [PillNative]::WinCombo(0x58) } catch { }; $e.Handled = $true })

  # ---------- tray buttons ----------
  function Open-Link([string]$addr) { try { Start-Process $addr } catch { } }
  $win.FindName('ChevBtn').Add_Click({
    param($s, $e)
    try {
      $entries = @(
        [pscustomobject]@{ Text = (L 'tray_net'); Cmd = 'uri'; Arg = 'ms-settings:network' },
        [pscustomobject]@{ Text = (L 'tray_sound'); Cmd = 'uri'; Arg = 'ms-settings:sound' },
        [pscustomobject]@{ Text = (L 'tray_bt'); Cmd = 'uri'; Arg = 'ms-settings:bluetooth' },
        [pscustomobject]@{ Text = (L 'tray_power'); Cmd = 'uri'; Arg = 'ms-settings:powersleep' },
        [pscustomobject]@{ Text = (L 'tray_display'); Cmd = 'uri'; Arg = 'ms-settings:display' },
        [pscustomobject]@{ Text = ''; Cmd = '-' },
        [pscustomobject]@{ Text = (L 'taskmgr'); Cmd = 'taskmgr' }
      )
      Show-ContextMenu $s $entries (New-Object Windows.Rect(0, 0, $s.ActualWidth, 0))
    } catch { Step "tray menu error: $($_ | Out-String)" }
  })
  $win.FindName('TaskViewBtn').Add_Click({ try { [PillNative]::WinCombo(0x09) } catch { } })
  $win.FindName('LangBtn').Add_Click({ if ($script:native) { [PillNative]::WinCombo(0x20) } else { Open-Link 'ms-settings:regionlanguage' } })
  $win.FindName('QuickBtn').Add_Click({ if ($script:native) { [PillNative]::WinCombo(0x41) } else { Open-Link 'ms-availablenetworks:' } })
  $win.FindName('ClockBtn').Add_Click({ if ($script:native) { [PillNative]::WinCombo(0x4E) } else { Open-Link 'ms-settings:dateandtime' } })
  $win.FindName('DesktopBtn').Add_Click({ try { (New-Object -ComObject Shell.Application).ToggleDesktop() } catch { } })
  $rtl = $script:rtl
  if ($rtl) {
    $trayPanel = $win.FindName('Tray'); $weatherPanel = $win.FindName('Weather')
    [Windows.Controls.Grid]::SetColumn($trayPanel, 0); [Windows.Controls.Grid]::SetColumn($weatherPanel, 2)
    $trayPanel.HorizontalAlignment = 'Left'; $weatherPanel.HorizontalAlignment = 'Right'
    $trayPanel.FlowDirection = 'RightToLeft'
    foreach ($b in $trayPanel.Children) { $b.FlowDirection = 'LeftToRight' }
    $searchBtn.FlowDirection = 'RightToLeft'
    Step 'right-to-left layout: tray on the left'
  }
  $wp = $win.FindName('Weather')
  $wp.Background = [Windows.Media.Brushes]::Transparent
  $wp.Add_MouseLeftButtonUp({ try { [PillNative]::WinCombo(0x57) } catch { } })

  # right-click on an empty part of the bar
  $rootBorder = $win.FindName('Root')
  $rootBorder.Add_MouseRightButtonUp({
    param($s, $e)
    try {
      $pt = $e.GetPosition($s)
      $r = New-Object Windows.Rect($pt.X, 0, 1, 0)
      if ($script:isTop) { $r = New-Object Windows.Rect($pt.X, $script:win.ActualHeight, 1, 0) }
      $entries = @(
        [pscustomobject]@{ Text = (L 'taskmgr'); Cmd = 'taskmgr' },
        [pscustomobject]@{ Text = (L 'tbsettings'); Cmd = 'tbsettings' },
        [pscustomobject]@{ Text = (L 'desktop'); Cmd = 'desktop' },
        [pscustomobject]@{ Text = ''; Cmd = '-' },
        [pscustomobject]@{ Text = (L 'quit'); Cmd = 'quit' }
      )
      Show-ContextMenu $s $entries $r
    } catch { Step "bar menu error: $($_ | Out-String)" }
  })

  # ---------- weather (optional; set "weather": "Your City" in config.json) ----------
  function Get-WeatherText([int]$code) {
    switch ($code) {
      0 { return (L 'w0') } 1 { return (L 'w1') } 2 { return (L 'w2') } 3 { return (L 'w3') }
      { $_ -in 45, 48 } { return (L 'w45') }
      { $_ -ge 51 -and $_ -le 57 } { return (L 'w51') }
      { $_ -ge 61 -and $_ -le 67 } { return (L 'w61') }
      { $_ -ge 71 -and $_ -le 77 } { return (L 'w71') }
      { $_ -ge 80 -and $_ -le 82 } { return (L 'w80') }
      { $_ -ge 85 -and $_ -le 86 } { return (L 'w85') }
      { $_ -ge 95 } { return (L 'w95') }
      default { return (L 'w3') }
    }
  }
  function Update-Weather {
    if (-not $script:wCity) { return }
    if ($script:wJob) {
      if ($script:wJob.State -ne 'Running') {
        try {
          $r = Receive-Job $script:wJob -ErrorAction Stop
          if ($r) {
            $parts = ([string]($r | Select-Object -Last 1)).Split('|')
            $code = [int]$parts[1]
            $script:win.FindName('WeatherTemp').Text = "$($parts[0])" + [string][char]0xB0 + 'C'
            $script:win.FindName('WeatherDesc').Text = Get-WeatherText $code
            $g = $script:win.FindName('WeatherGlyph')
            if ($code -le 1) { $g.Text = [string][char]0xE706; $g.Foreground = Get-Brush '#F5A623' }
            else { $g.Text = [string][char]0xE753; $g.Foreground = Get-Brush '#7FA3C7' }
          }
        } catch { Step "weather: $($_.Exception.Message)" }
        try { Remove-Job $script:wJob -Force } catch { }
        $script:wJob = $null
        $script:wLast = Get-Date
      }
      return
    }
    if (((Get-Date) - $script:wLast).TotalMinutes -ge 30) {
      $script:wLast = Get-Date
      try {
        $script:wJob = Start-Job -ArgumentList $script:wCity -ScriptBlock {
          param($city)
          $ErrorActionPreference = 'Stop'
          $g = Invoke-RestMethod -Uri ('https://geocoding-api.open-meteo.com/v1/search?count=1&name=' + [Uri]::EscapeDataString($city)) -TimeoutSec 15
          $p = $g.results[0]
          $w = Invoke-RestMethod -Uri ("https://api.open-meteo.com/v1/forecast?latitude=$($p.latitude)&longitude=$($p.longitude)&current=temperature_2m,weather_code") -TimeoutSec 15
          '{0}|{1}' -f [Math]::Round($w.current.temperature_2m), $w.current.weather_code
        }
      } catch { Step "weather job failed to start: $($_.Exception.Message)" }
    }
  }

  # ---------- docking ----------
  function Dock-Bar {
    $scale = $script:scale
    $barPx = [int][Math]::Round($script:barH * $scale)
    $wPx = [int][Math]::Round([Windows.SystemParameters]::PrimaryScreenWidth * $scale)
    $hPx = [int][Math]::Round([Windows.SystemParameters]::PrimaryScreenHeight * $scale)
    $edge = if ($script:isTop) { 1 } else { 3 }
    $r = [PillNative]::DockAppBar($script:hwnd, $edge, $barPx, $wPx, $hPx, $script:cover)
    Step "appbar rect $($r[0]),$($r[1]) to $($r[2]),$($r[3])"
    # Never trust the rect the shell hands back for size: always use our own full-size rect.
    $top = if ($script:isTop) { $r[1] } else { $r[3] - $barPx }
    if ($script:cover -and -not $script:isTop) { $top = $hPx - $barPx }
    $script:wantRect = @($r[0], $top, $wPx, $barPx)
    # WPF positions are in device-independent units; keep them in step with what we ask Windows for
    $script:win.Width = $wPx / $scale
    $script:win.Height = $script:barH
    [PillNative]::PlaceWindow($script:hwnd, $r[0], $top, $wPx, $barPx)
    $script:screenSig = "$wPx x $hPx"
  }

  function Fix-BarSize {
    if (-not $script:wantRect) { return }
    $g = [PillNative]::GetRect($script:hwnd)
    $w = $script:wantRect
    if (($g[3] - $g[1]) -ne $w[3] -or ($g[2] - $g[0]) -ne $w[2] -or $g[1] -ne $w[1] -or $g[0] -ne $w[0]) {
      [PillNative]::PlaceWindow($script:hwnd, $w[0], $w[1], $w[2], $w[3])
      Step ("bar was " + ($g -join ',') + " - resized to " + ($w[0]) + "," + ($w[1]) + " " + ($w[2]) + "x" + ($w[3]))
    }
  }

  $script:ownPid = [uint32]$PID
  $script:scale = 1.0
  $script:docked = $false
  $script:tick = 0
  $script:searchModeAt = [DateTime]::MinValue
  $script:taskViewOpen = $false
  $win.Add_Loaded({
    try {
      Step 'window loaded'
      $script:hwnd = (New-Object Windows.Interop.WindowInteropHelper $script:win).Handle
      $src = [Windows.PresentationSource]::FromVisual($script:win)
      if ($src) { $script:scale = $src.CompositionTarget.TransformToDevice.M11 }
      [PillNative]::HideFromAltTab($script:hwnd)
      if ($script:blur) {
        if ($src) { $src.CompositionTarget.BackgroundColor = [Windows.Media.Colors]::Transparent }
        $okBlur = [PillNative]::SetAcrylic($script:hwnd, $script:acrylic)
        Step "blur applied: $okBlur"
        if (-not $okBlur) { $script:win.FindName('Root').Background = Get-Brush $script:pal.BarBg }
      }
      Dock-Bar
      $script:docked = $true
      if ($script:hideTaskbar) {
        [PillNative]::ShowTaskbar($false)
        try {
          Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'), '-RestoreTaskbar', '-WaitPid', "$PID")
          Step 'real taskbar hidden; restore watchdog started'
        } catch { Step "watchdog failed: $($_.Exception.Message)" }
      }
      Step "docked (screen $($script:screenSig), scale $($script:scale))"
      Step ("window " + [PillNative]::Describe($script:hwnd))
    } catch { Step "ERROR in Loaded: $($_ | Out-String)" }
  })
  $win.Add_Closed({
    Step 'window closed'
    try { [PillNative]::RemoveAppBar($script:hwnd) } catch { }
    try { if ($script:hideTaskbar) { [PillNative]::ShowTaskbar($true) } } catch { }
    try { if ($script:wJob) { Remove-Job $script:wJob -Force } } catch { }
  })

  $timer = New-Object Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(400)
  $timer.Add_Tick({
    try {
      $now = Get-Date
      if ($script:cfg.clock24h -eq $true) { $tf = 'HH:mm' } elseif ($script:cfg.clock24h -eq $false) { $tf = 'h:mm tt' } else { $tf = 't' }
      $script:clockTime.Text = $now.ToString($tf)
      $script:clockDate.Text = $now.ToString('d')
      $f = [PillNative]::GetForegroundWindow()
      if ($f -ne $script:hwnd -and $f -ne [IntPtr]::Zero) { $script:lastFg = $f }
      # While the real Windows Search is open it draws its own search field over the bar:
      # hide Pillbar's Search box so two boxes are never stacked.
      if ($script:native -and $script:searchModeAt -gt [DateTime]::MinValue) {
        $isHost = $false
        if ($f -ne [IntPtr]::Zero -and $f -ne $script:hwnd) {
          $fi = Get-ProcInfo ([PillNative]::PidOf($f))
          if ($fi.Name -match '^(SearchHost|SearchApp|SearchUI|StartMenuExperienceHost)$') { $isHost = $true }
        }
        if ($isHost) { $script:searchBox.Visibility = 'Hidden' }
        elseif (((Get-Date) - $script:searchModeAt).TotalMilliseconds -gt 1500) {
          $script:searchModeAt = [DateTime]::MinValue
          $script:searchBox.Visibility = 'Visible'
        }
      }
      if ($script:hideTaskbar -and $script:docked -and $f -ne [IntPtr]::Zero -and $f -ne $script:hwnd) {
        $tv = $false
        if ([PillNative]::ClassOf($f) -eq 'XamlExplorerHostIslandWindow') {
          $gr = [PillNative]::GetRect($f)
          if (($gr[2] - $gr[0]) -ge ($script:wantRect[2] * 0.95) -and ($gr[3] - $gr[1]) -ge ($script:wantRect[1] * 0.9)) { $tv = $true }
        }
        if ($tv -ne $script:taskViewOpen) {
          $script:taskViewOpen = $tv
          [PillNative]::ShowTaskbar($tv)
          Step ("Task View " + $(if ($tv) { 'opened: real taskbar shown' } else { 'closed: real taskbar hidden' }))
        }
      }
      $script:tick++
      if ($script:tick -eq 10) { Step ('window after 4s ' + [PillNative]::Describe($script:hwnd)) }
      if ($script:docked) {
        $cur = "$([int][Math]::Round([Windows.SystemParameters]::PrimaryScreenWidth * $script:scale)) x $([int][Math]::Round([Windows.SystemParameters]::PrimaryScreenHeight * $script:scale))"
        if ($cur -ne $script:screenSig) { Dock-Bar }
        if ($script:tick % 6 -eq 0) {
          if ($script:hideTaskbar -and -not $script:taskViewOpen) { [PillNative]::HideTaskbarIfVisible() }
          Fix-BarSize
          [PillNative]::KeepTop($script:hwnd)
        }
      }
      if ($script:tick % 150 -eq 0) { $script:procCache = @{} }
      Update-Items
      Update-Weather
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
  "align": "center",
  "theme": "auto",
  "coverTaskbar": true,
  "hideWindowsTaskbar": true,
  "importPinned": true,
  "weather": "",
  "height": 48,
  "pinned": [
    {
      "name": "File Explorer",
      "icon": "\ue838",
      "run": "explorer.exe"
    },
    {
      "name": "Microsoft Edge",
      "icon": "\ue774",
      "run": "msedge.exe"
    },
    {
      "name": "Notepad",
      "icon": "\ue70f",
      "run": "notepad.exe"
    },
    {
      "name": "Calculator",
      "icon": "\ue8ef",
      "run": "calc.exe"
    },
    {
      "name": "Settings",
      "icon": "\ue713",
      "run": "ms-settings:"
    }
  ],
  "menu": [
    {
      "name": "File Explorer",
      "icon": "\ue838",
      "run": "explorer.exe"
    },
    {
      "name": "Edge",
      "icon": "\ue774",
      "run": "msedge.exe"
    },
    {
      "name": "Settings",
      "icon": "\ue713",
      "run": "ms-settings:"
    },
    {
      "name": "Notepad",
      "icon": "\ue70f",
      "run": "notepad.exe"
    },
    {
      "name": "Calculator",
      "icon": "\ue8ef",
      "run": "calc.exe"
    },
    {
      "name": "Paint",
      "icon": "\ue70f",
      "run": "mspaint.exe"
    },
    {
      "name": "Task Manager",
      "icon": "\ue9d9",
      "run": "taskmgr.exe"
    },
    {
      "name": "Control Panel",
      "icon": "\ue90f",
      "run": "control.exe"
    },
    {
      "name": "Command Prompt",
      "icon": "\ue756",
      "run": "cmd.exe"
    },
    {
      "name": "PowerShell",
      "icon": "\ue756",
      "run": "powershell.exe"
    },
    {
      "name": "Snipping Tool",
      "icon": "\ue70f",
      "run": "SnippingTool.exe"
    },
    {
      "name": "Run...",
      "icon": "\ue756",
      "run": "explorer.exe",
      "args": "shell:::{2559a1f3-21d7-11d4-bdaf-00c04f60b9f0}"
    }
  ],
  "acrylic": false,
  "mirror": "auto",
  "language": "auto"
}
::CFG-END::
