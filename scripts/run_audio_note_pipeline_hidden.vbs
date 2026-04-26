' run_audio_note_pipeline_hidden.vbs
' Runs transcription + todo creation fully hidden and sequentially.

Option Explicit

Dim oShell, oFSO, scriptsDir, transcribeScript, todoScript, cmd1, cmd2, rc
Set oShell = CreateObject("WScript.Shell")
Set oFSO = CreateObject("Scripting.FileSystemObject")

scriptsDir = oFSO.GetParentFolderName(WScript.ScriptFullName)
transcribeScript = scriptsDir & "\transcribe_audio_notes.ps1"
todoScript = scriptsDir & "\create_todo_from_ai_tasks.ps1"

cmd1 = "powershell.exe -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & transcribeScript & """"
cmd2 = "powershell.exe -NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & todoScript & """"

' 0 = hidden window, True = wait for completion
rc = oShell.Run(cmd1, 0, True)

' Run todo step even if transcribe found no files; skip only if powershell invocation itself failed hard.
If rc >= 0 Then
  oShell.Run cmd2, 0, True
End If
