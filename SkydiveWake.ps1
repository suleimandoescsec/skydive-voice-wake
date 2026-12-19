param([ValidateSet('Listen','Wake','Close')][string]$Action='Listen')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech,System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class SkydiveBarProbe {
    [StructLayout(LayoutKind.Sequential)]
    struct KeyboardInput {
        public ushort Key, Scan;
        public uint Flags, Time;
        public UIntPtr Extra;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct MouseInput {
        public int X, Y;
        public uint Data, Flags, Time;
        public UIntPtr Extra;
    }
    [StructLayout(LayoutKind.Explicit)]
    struct InputData {
        [FieldOffset(0)] public KeyboardInput Keyboard;
        [FieldOffset(0)] public MouseInput Mouse;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Input {
        public uint Type;
        public InputData Data;
    }
    [DllImport("user32.dll", SetLastError=true)]
    static extern uint SendInput(uint count, Input[] inputs, int size);
    [DllImport("user32.dll")]
    static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")]
    static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);

    static Input Key(ushort key, uint flags) {
        Input input = new Input();
        input.Type = 1;
        input.Data.Keyboard.Key = key;
        input.Data.Keyboard.Flags = flags;
        return input;
    }

    public static void PressShortcut() {
        const ushort Ctrl = 0xA2, Space = 0x20;
        const uint Up = 2;
        foreach (int key in new int[] { 0x10, 0x11, 0x12, 0x5B, 0x5C, Space }) {
            if (GetAsyncKeyState(key) < 0)
                throw new InvalidOperationException("A modifier or Space is already held. Shortcut skipped.");
        }

        Input[] chord = { Key(Ctrl, 0), Key(Space, 0), Key(Space, Up), Key(Ctrl, Up) };
        int size = Marshal.SizeOf(typeof(Input));
        uint sent = SendInput((uint)chord.Length, chord, size);
        if (sent == chord.Length) return;

        int error = Marshal.GetLastWin32Error();
        if (sent == 0 && error == 5) {
            try {
                keybd_event((byte)Ctrl, 29, 0, UIntPtr.Zero);
                keybd_event((byte)Space, 57, 0, UIntPtr.Zero);
            }
            finally {
                keybd_event((byte)Space, 57, Up, UIntPtr.Zero);
                keybd_event((byte)Ctrl, 29, Up, UIntPtr.Zero);
                if (GetAsyncKeyState(Ctrl) < 0)
                    throw new InvalidOperationException("Windows did not release Left Ctrl.");
            }
            return;
        }
        if (sent > 0) {
            if (sent == 2) keybd_event((byte)Space, 57, Up, UIntPtr.Zero);
            keybd_event((byte)Ctrl, 29, Up, UIntPtr.Zero);
        }
        throw new InvalidOperationException("Windows accepted " + sent + "/4 shortcut events (error " + error + ").");
    }

    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(long point);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
}
'@
function Get-SkydiveBar {
    $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $center = $screen.Left + [int]($screen.Width / 2)
    foreach ($offset in @(36, 48, 24, 60)) {
        $point = ([long]($screen.Top + $offset) -shl 32) -bor ($center -band 0xffffffffL)
        $handle = [SkydiveBarProbe]::WindowFromPoint($point)
        [uint32]$owner = 0
        $null = [SkydiveBarProbe]::GetWindowThreadProcessId($handle,[ref]$owner)
        if ($owner -eq 0) { continue }
        $process = Get-Process -Id $owner -ErrorAction SilentlyContinue
        if ($process.ProcessName -eq 'Skydive') { return $process }
    }
}

function Wait-SkydiveBar([bool]$Visible,[int]$Milliseconds) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ([bool](Get-SkydiveBar) -eq $Visible) { return $true }
        Start-Sleep -Milliseconds 35
    } while ($watch.ElapsedMilliseconds -lt $Milliseconds)
    return $false
}

function Invoke-SkydiveCommand([string]$Command) {
    if ($Command -eq 'Close') {
        [SkydiveBarProbe]::PressShortcut()
        Start-Sleep -Milliseconds 500
        [SkydiveBarProbe]::PressShortcut()
        if (Wait-SkydiveBar $false 750) { return 'Skydive bar hidden after two Ctrl+Space presses' }
        return 'Skydive bar still visible after two Ctrl+Space presses'
    }
    $bar = Get-SkydiveBar
    if ($Command -eq 'Wake' -and $bar.MainWindowTitle -eq 'Skydive task') {
        return 'Skydive voice task already visible'
    }

    if ($bar) {
        for ($press=0; $press -lt 2; $press++) {
            [SkydiveBarProbe]::PressShortcut()
            if (Wait-SkydiveBar $false 550) { break }
        }
        if (Get-SkydiveBar) { return 'Skydive remained visible after two Ctrl+Space presses' }
    }


    [SkydiveBarProbe]::PressShortcut()
    if (Wait-SkydiveBar $true 1400) { return 'Skydive bar visible after Ctrl+Space' }
    return 'Ctrl+Space sent, Skydive bar was not detected'
}

if ($Action -ne 'Listen') {
    Invoke-SkydiveCommand $Action
    return
}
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
            $command = if ($result.Text -match '^good\s*bye ') { 'Close' } else { 'Wake' }
            try { $outcome = Invoke-SkydiveCommand $command }
            catch { $outcome = $_.Exception.Message }
            $lastWake = $now
            "Listening locally. PID $PID. Last command: $outcome at $($now.ToLocalTime())." | Set-Content -LiteralPath $statusPath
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
