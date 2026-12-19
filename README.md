# Skydive Voice Wake

A Windows helper by Suleiman Alnsour that opens and closes OpenAI Skydive by voice. It uses the installed English Windows speech recognizer and has no package dependencies.

## Run

1. Set up Skydive voice mode in the ChatGPT desktop app and confirm that **Ctrl+Space** opens Skydive.
2. Open Windows PowerShell in this folder and run `powershell.exe -NoProfile -STA -File .\SkydiveWake.ps1`.
3. Say **Skydive** or **Yo Skydive** to open it. Say **Goodbye Skydive** to hide the bar.
4. Press **Ctrl+C** in PowerShell to turn off the helper.

The helper uses the default microphone continuously while running. Recognition happens on the device. The helper stores no recordings and writes only its latest status and action time to `listener-status.txt`. Skydive handles its own voice session after it opens. Automatic shutoff is pending.

The helper requires an installed en-US desktop recognizer and a Windows user session that can receive the Skydive shortcut. It does not start automatically at sign-in. This is an independent helper and is unaffiliated with OpenAI.

The helper checks the default top-center overlay position on the primary display. It sends Ctrl+Space again on close only if the overlay stays visible after the first press. Opening from the hidden state starts a voice session on the tested Windows build.
