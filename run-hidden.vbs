' Starts the keeper with no console window. Used by the sign-in entry.
Set sh = CreateObject("WScript.Shell")
dir = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
sh.Run "pwsh.exe -NoProfile -ExecutionPolicy Bypass -File """ & dir & "\chromekeeper.ps1""", 0, False
