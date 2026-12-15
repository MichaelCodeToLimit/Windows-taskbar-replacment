' Pillbar launcher - double-click to start the taskbar (no console window, no admin).
' Run with "/startup" (or use the prompt) to also start it automatically at login.
Option Explicit
Dim sh, fso, dir, ps1, lnk, startup, args
Set sh  = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
ps1 = dir & "\Pillbar.ps1"

If Not fso.FileExists(ps1) Then
  MsgBox "Pillbar.ps1 must be in the same folder as this file." & vbCrLf & dir, 48, "Pillbar"
  WScript.Quit 1
End If

If WScript.Arguments.Count > 0 Then
  If LCase(WScript.Arguments(0)) = "/startup" Then
    startup = sh.SpecialFolders("Startup")
    Set lnk = sh.CreateShortcut(startup & "\Pillbar.lnk")
    lnk.TargetPath = WScript.FullName
    lnk.Arguments = """" & WScript.ScriptFullName & """"
    lnk.WorkingDirectory = dir
    lnk.Save
  End If
End If

sh.CurrentDirectory = dir
sh.Run "powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & ps1 & """", 0, False
