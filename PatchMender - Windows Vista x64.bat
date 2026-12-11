@echo off
setlocal
title PatchMender - Windows Vista x64
set "LPLOG=%~dp0PatchMender - Windows Vista x64 log.txt"
reg query "HKU\S-1-5-19" >nul 2>&1
if errorlevel 1 (
  echo This must be run as administrator. Right-click the file and choose "Run as administrator".
  pause
  exit /b
)
echo ============================================================
echo  PatchMender - Windows Vista x64
echo  Finds and installs available Windows updates.
echo ============================================================
echo.
set "VBS=%TEMP%\patchmender.vbs"
more +28 "%~f0" > "%VBS%"
cscript //nologo "%VBS%"
set "RC=%errorlevel%"
echo.
if "%RC%"=="3010" (
  choice /c YN /m "Restart now" 2>nul
  if not errorlevel 2 shutdown /r /t 10 /c "PatchMender: restarting to finish updates"
)
del "%VBS%" >nul 2>&1
echo Done. (exit code %RC%)
pause
exit /b
On Error Resume Next
Dim s, srch, r, i, u, list, dl, inst, res, n
WScript.Echo "Connecting to the Windows Update Agent..."
Set s = CreateObject("Microsoft.Update.Session")
If Err.Number <> 0 Then
  WScript.Echo "The Windows Update Agent is not installed on this PC (0x" & Hex(Err.Number) & ")."
  WScript.Echo "Install the Windows Update Agent for your edition, then run this file again."
  WScript.Quit 2
End If
s.ClientApplicationID = "PatchMender"
Set srch = s.CreateUpdateSearcher
WScript.Echo "Searching for updates..."
Err.Clear
Set r = srch.Search("IsInstalled=0 and Type='Software'")
If Err.Number <> 0 Then
  WScript.Echo "Search failed: 0x" & Hex(Err.Number) & " " & Err.Description
  WScript.Echo "Microsoft no longer serves updates to this version of Windows, and its"
  WScript.Echo "servers now need TLS 1.2, which this OS does not support. Updates have to"
  WScript.Echo "be installed from offline packages (.msu / .exe) instead."
  WScript.Quit 1
End If
If r.Updates.Count = 0 Then
  WScript.Echo "No updates found."
  WScript.Quit 0
End If
Set list = CreateObject("Microsoft.Update.UpdateColl")
For i = 0 To r.Updates.Count - 1
  Set u = r.Updates.Item(i)
  If u.InstallationBehavior.CanRequestUserInput = False Then
    If u.EulaAccepted = False Then u.AcceptEula
    WScript.Echo "  + " & u.Title
    list.Add u
  End If
Next
If list.Count = 0 Then WScript.Quit 0
WScript.Echo "Downloading " & list.Count & " update(s)..."
Set dl = s.CreateUpdateDownloader
dl.Updates = list
dl.Download
Set inst = s.CreateUpdateInstaller
Set n = CreateObject("Microsoft.Update.UpdateColl")
For i = 0 To list.Count - 1
  If list.Item(i).IsDownloaded Then n.Add list.Item(i)
Next
If n.Count = 0 Then
  WScript.Echo "Nothing finished downloading."
  WScript.Quit 1
End If
WScript.Echo "Installing " & n.Count & " update(s)..."
inst.Updates = n
inst.AllowSourcePrompts = False
Set res = inst.Install
If Err.Number <> 0 Then
  WScript.Echo "Install failed: 0x" & Hex(Err.Number) & " " & Err.Description
  WScript.Quit 1
End If
WScript.Echo "Result code: " & res.ResultCode & " (2 = success)"
If res.RebootRequired Then
  WScript.Echo "A restart is required."
  WScript.Quit 3010
End If
WScript.Quit 0
