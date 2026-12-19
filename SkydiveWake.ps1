$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
Add-Type -AssemblyName System.Windows.Forms
$recognizer = [System.Speech.Recognition.SpeechRecognitionEngine]::new([Globalization.CultureInfo]::GetCultureInfo('en-US'))
$statusPath = Join-Path $PSScriptRoot 'listener-status.txt'
try {
    $phrases = [System.Speech.Recognition.Choices]::new([string[]]@('Skydive', 'Yo Skydive', 'Goodbye Skydive', 'Good bye Skydive'))
    $grammar = [System.Speech.Recognition.GrammarBuilder]::new()
    $grammar.Culture = $recognizer.RecognizerInfo.Culture
    $grammar.Append($phrases)
    $recognizer.LoadGrammar([System.Speech.Recognition.Grammar]::new($grammar))
    $recognizer.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(150)
    $recognizer.SetInputToDefaultAudioDevice()
    $null = Register-ObjectEvent $recognizer SpeechRecognized -SourceIdentifier WakePhrase
    $null = Register-ObjectEvent $recognizer RecognizeCompleted -SourceIdentifier ListenerCompleted
    $recognizer.RecognizeAsync([System.Speech.Recognition.RecognizeMode]::Multiple)
    "Listening locally. PID $PID." | Set-Content -LiteralPath $statusPath
    $lastWake = [DateTime]::MinValue
    while ($true) {
        $speechEvent = Wait-Event
        Remove-Event -EventIdentifier $speechEvent.EventIdentifier
        if ($speechEvent.SourceIdentifier -eq 'ListenerCompleted') {
            throw "Speech recognition stopped. $($speechEvent.SourceEventArgs.Error)"
        }
        $result = $speechEvent.SourceEventArgs.Result
        $now = [DateTime]::UtcNow
        if ($result.Confidence -ge 0.65 -and ($now - $lastWake).TotalSeconds -ge 0.8) {
            if ($result.Text -match '^good\s*bye ') {
                $windows = Get-Process -Name Skydive -ErrorAction SilentlyContinue |
                    Where-Object MainWindowHandle
                foreach ($window in $windows) {
                    $null = $window.CloseMainWindow()
                }
                $action = 'Skydive close requested'
            }
            else {
                [System.Windows.Forms.SendKeys]::SendWait('^ ')
                $action = 'Ctrl+Space sent'
            }
            $lastWake = $now
            "Listening locally. PID $PID. Last command: $action at $($now.ToLocalTime())." | Set-Content -LiteralPath $statusPath
        }
    }
}
catch {
    "Stopped: $($_.Exception.Message)" | Set-Content -LiteralPath $statusPath
    throw
}
finally {
    $recognizer.Dispose()
}
