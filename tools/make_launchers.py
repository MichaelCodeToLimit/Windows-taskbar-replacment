#!/usr/bin/env python3
"""Build the self-contained launchers (Pillbar.vbs and Pillbar.bat) from Pillbar.ps1 + config.json.
Run from the repo root:  python3 tools/make_launchers.py
"""
import pathlib
root = pathlib.Path(__file__).resolve().parent.parent
ps1 = (root / "Pillbar.ps1").read_text(encoding="utf-8")
cfg = (root / "config.json").read_text(encoding="utf-8")
for name, txt in (("Pillbar.ps1", ps1), ("config.json", cfg)):
    txt.encode("ascii")  # VBS writes plain ASCII; keep sources ASCII-only (use \uXXXX escapes)

def emit(text):
    out = []
    for line in text.replace("\r\n", "\n").split("\n"):
        line = line.rstrip("\n")
        esc = line.replace('"', '""')
        chunks = [esc[i:i + 700] for i in range(0, len(esc), 700)] or [""]
        # never split in the middle of a doubled quote
        fixed, carry = [], ""
        for c in chunks:
            c = carry + c
            carry = ""
            n = len(c) - len(c.rstrip('"'))
            if n % 2 == 1:
                c, carry = c[:-1], '"'
            fixed.append(c)
        if carry:
            fixed[-1] += carry
        for c in fixed[:-1]:
            out.append('PA "%s"' % c)
        out.append('P "%s"' % fixed[-1])
    return "\n".join(out)

head = r'''' Pillbar - standalone launcher for locked-down Windows PCs. No admin, no install.
'
' Everything is inside this one file. On first run it unpacks Pillbar to
' %LOCALAPPDATA%\Pillbar and starts it.
'
'   Pillbar.vbs            start the taskbar
'   Pillbar.vbs /startup   start it and also start it at every login
'   Pillbar.vbs /config    open config.json in Notepad
'   Pillbar.vbs /debug     start it in a visible window that shows errors
'   Pillbar.vbs /restore   show the normal Windows taskbar again
Option Explicit
Dim sh, fso, dir, buf, mode, q, logp, lnk, t, ts
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
q = Chr(34)
dir = sh.ExpandEnvironmentStrings("%LOCALAPPDATA%") & "\Pillbar"
If Not fso.FolderExists(dir) Then fso.CreateFolder dir
mode = ""
If WScript.Arguments.Count > 0 Then mode = LCase(WScript.Arguments(0))
buf = ""

Sub P(s)
  buf = buf & s & vbCrLf
End Sub
Sub PA(s)
  buf = buf & s
End Sub
Sub Save(path, overwrite)
  Dim f
  If overwrite Or Not fso.FileExists(path) Then
    Set f = fso.CreateTextFile(path, True, False)
    f.Write buf
    f.Close
  End If
  buf = ""
End Sub

'''
tail = r'''
' tiny hidden launcher used by the login shortcut
P "CreateObject(" & q & "WScript.Shell" & q & ").Run " & q & "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " & q & q & dir & "\Pillbar.ps1" & q & q & q & ", 0, False"
Save dir & "\Run.vbs", True

If mode = "/restore" Then
  sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " & q & dir & "\\Pillbar.ps1" & q & " -RestoreTaskbar", 0, True
  WScript.Quit
End If

If mode = "/config" Then
  sh.Run "notepad.exe " & q & dir & "\config.json" & q, 1, False
  WScript.Quit
End If

If mode = "/startup" Then
  Set lnk = sh.CreateShortcut(sh.SpecialFolders("Startup") & "\Pillbar.lnk")
  lnk.TargetPath = sh.ExpandEnvironmentStrings("%WINDIR%") & "\System32\wscript.exe"
  lnk.Arguments = "//B " & q & dir & "\Run.vbs" & q
  lnk.WorkingDirectory = dir
  lnk.Save
End If

logp = dir & "\pillbar-error.log"
If fso.FileExists(logp) Then fso.DeleteFile logp, True

If mode = "/debug" Then
  sh.Run "cmd /k powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File " & q & dir & "\Pillbar.ps1" & q & " -ShowErrors", 1, False
Else
  sh.Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File " & q & dir & "\Pillbar.ps1" & q, 0, False
  WScript.Sleep 5000
  If fso.FileExists(logp) Then
    Set ts = fso.OpenTextFile(logp, 1)
    t = ts.ReadAll
    ts.Close
    MsgBox "Pillbar could not start:" & vbCrLf & vbCrLf & Left(t, 800), 48, "Pillbar"
  End If
End If
'''
body = emit(ps1) + "\nSave dir & \"\\Pillbar.ps1\", True\n\n" + emit(cfg) + "\nSave dir & \"\\config.json\", False\n"
vbs = (head + body + tail).replace("\r\n", "\n").replace("\n", "\r\n")
(root / "Pillbar.vbs").write_bytes(vbs.encode("ascii"))
print("wrote Pillbar.vbs", len(vbs), "bytes")

# ---------------- Pillbar.bat (no VBScript needed) ----------------
bat_head = r"""@echo off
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
"""
bat = bat_head + "::PS1-BEGIN::\n" + ps1.replace("\r\n", "\n").rstrip("\n") + "\n::PS1-END::\n::CFG-BEGIN::\n" + cfg.replace("\r\n", "\n").rstrip("\n") + "\n::CFG-END::\n"
bat = bat.replace("\r\n", "\n").replace("\n", "\r\n")
(root / "Pillbar.bat").write_bytes(bat.encode("ascii"))
print("wrote Pillbar.bat", len(bat), "bytes")
