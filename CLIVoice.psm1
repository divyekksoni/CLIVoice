#requires -Version 5.1
<#
  CLIVoice - voice in / voice out for the Claude Code CLI (`claude`) on Windows.
  An independent community project; not made or endorsed by Anthropic.

  Commands (aliases in brackets):
    Start-ClaudeVoice  [voicechat]  Hands-free chat: speak -> Claude answers -> answer is read aloud.
    Switch-VoiceTyping [voicetype]  Toggles Windows voice typing (Win+H) so you can dictate into the terminal.
    Set-ClaudeSpeech   [voiceread]  `voiceread on` / `voiceread off` - read every reply aloud in normal `claude` sessions.
                                    `voiceread uninstall` removes the hook from settings.json entirely.
    Out-ClaudeSpeech   [voicesay]   Speak any text:  "hello" | voicesay
    Stop-ClaudeSpeech  [voicestop]  Stop talking right now.

  Speech uses System.Speech, which ships only with Windows PowerShell 5.1, so speech work
  always runs in powershell.exe. The module itself works in both PowerShell 5.1 and 7+.
#>

$script:WinPS      = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:StateDir   = Join-Path $HOME '.claude'
$script:TtsFlag    = Join-Path $script:StateDir 'voice-tts.on'
$script:HookScript = Join-Path $script:StateDir 'claudevoice-hook.ps1'
$script:SpeakerPid = Join-Path $env:TEMP 'claudevoice-speaker.pid'
$script:HookMatch  = 'claudevoice-hook'

# ---------------------------------------------------------------- helpers

function Write-Utf8Bom([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding $true))
}

function Invoke-WinPSScript {
    # Runs a script in Windows PowerShell 5.1 (where System.Speech lives).
    # Errors stop the script and give a non-zero exit code; the temp file is always cleaned up.
    param([string]$Code, [switch]$Detached)
    $file = Join-Path $env:TEMP ("claudevoice-{0}.ps1" -f [guid]::NewGuid())
    Write-Utf8Bom $file ("`$ErrorActionPreference = 'Stop'`ntry {`n$Code`n} finally { Remove-Item -LiteralPath `$PSCommandPath -ErrorAction SilentlyContinue }")
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$file`"")
    if ($Detached) { Start-Process $script:WinPS -ArgumentList $argList -WindowStyle Hidden -PassThru }
    else { & $script:WinPS @argList }
}

function ConvertTo-SpeechText {
    # Strip markdown so the voice doesn't read out "asterisk asterisk".
    # (Also copied into the hook script, so keep it self-contained.)
    param([string]$Text)
    $t = [regex]::Replace($Text, '(?s)```.*?```', ' (code block omitted) ')
    $t = $t -replace '\[([^\]]+)\]\([^)]+\)', '$1' -replace 'https?://\S+', 'link'
    $t = $t -replace '[`#*_>|~]', ' ' -replace '\s+', ' '
    $t.Trim()
}

# ---------------------------------------------------------------- speaking (TTS)

function Stop-ClaudeSpeech {
    if (Test-Path $script:SpeakerPid) {
        $id = Get-Content $script:SpeakerPid -ErrorAction SilentlyContinue
        if ($id) {
            Get-Process -Id $id -ErrorAction SilentlyContinue |
                Where-Object ProcessName -eq 'powershell' | Stop-Process -Force
        }
        Remove-Item $script:SpeakerPid -ErrorAction SilentlyContinue
    }
}

function Out-ClaudeSpeech {
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline)][string]$Text,
        [ValidateRange(-10, 10)][int]$Rate = 1,
        [switch]$NoWait      # speak in the background and return immediately
    )
    begin   { $sb = New-Object Text.StringBuilder }
    process { [void]$sb.AppendLine($Text) }
    end {
        $clean = ConvertTo-SpeechText $sb.ToString()
        if (-not $clean) { return }
        Stop-ClaudeSpeech
        $txt = Join-Path $env:TEMP ("claudevoice-{0}.txt" -f [guid]::NewGuid())
        Write-Utf8Bom $txt $clean
        $p = $txt -replace "'", "''"
        $code = @"
try {
    Add-Type -AssemblyName System.Speech
    `$s = New-Object System.Speech.Synthesis.SpeechSynthesizer
    `$s.Rate = $Rate
    `$s.Speak((Get-Content -Raw -Encoding UTF8 -LiteralPath '$p'))
} finally { Remove-Item -LiteralPath '$p' -ErrorAction SilentlyContinue }
"@
        if ($NoWait) {
            $proc = Invoke-WinPSScript $code -Detached
            Set-Content -Path $script:SpeakerPid -Value $proc.Id
        } else {
            Invoke-WinPSScript $code
        }
    }
}

# ---------------------------------------------------------------- listening (speech-to-text)

function Read-ClaudeVoice {
    <#
      Listens on the default microphone and returns what you said.
      Keeps listening across short pauses; stops when you say a send word ("send it")
      or stay silent for -SilenceSec seconds. Saying "exit voice" returns 'exit voice' at once.
    #>
    [CmdletBinding()]
    param(
        [int]$SilenceSec = 6,
        [string[]]$SendWords = @('send it')
    )
    $words = ($SendWords | ForEach-Object { [regex]::Escape($_) -replace "'", "''" }) -join '|'
    $code = @"
Add-Type -AssemblyName System.Speech
`$ui = [Globalization.CultureInfo]::CurrentUICulture.Name
`$ri = @([System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers()) |
       Sort-Object { `$_.Culture.Name -ne `$ui }, { `$_.Culture.Name -ne 'en-US' } | Select-Object -First 1
if (-not `$ri) { [Console]::Error.WriteLine('Speech recognition is not installed. Add it in Settings > Time & language > Speech (English (United States) works best).'); exit 1 }
`$r = New-Object System.Speech.Recognition.SpeechRecognitionEngine(`$ri)
`$r.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
try { `$r.SetInputToDefaultAudioDevice() }
catch { [Console]::Error.WriteLine('Can''t use the microphone. Check one is connected, then turn on Settings > Privacy & security > Microphone > "Let desktop apps access your microphone".'); exit 1 }
`$r.InitialSilenceTimeout = [TimeSpan]::FromSeconds($SilenceSec)
`$r.EndSilenceTimeout     = [TimeSpan]::FromSeconds(1.2)
`$parts = @()
while (`$true) {
    `$res = `$r.Recognize()
    if (-not `$res) { break }
    `$t = `$res.Text.Trim()
    [Console]::Error.WriteLine('  heard: "' + `$t + '"')
    if (`$t -match '(?i)\b(exit|quit) voice\W*`$') { `$parts = @('exit voice'); break }
    if (`$t -match '(?i)\b($words)\W*`$') {
        `$parts += (`$t -replace '(?i)\W*\b($words)\W*`$', '')
        break
    }
    `$parts += `$t
}
`$r.Dispose()
(`$parts -join ' ').Trim()
"@
    $out = Invoke-WinPSScript $code
    if ($LASTEXITCODE -ne 0) { throw "Couldn't start listening. See the message above." }
    ($out -join ' ').Trim()
}

# ---------------------------------------------------------------- 1) hands-free chat

function Start-ClaudeVoice {
    <#
      Voice conversation with Claude. Each turn: listen -> `claude -p` (same session) -> print + speak.
      Pass extra CLI flags with -ClaudeArgs, e.g.  voicechat -ClaudeArgs '--model','sonnet'
      Print mode denies tools that need approval; allow edits with  voicechat -ClaudeArgs '--permission-mode','acceptEdits'
    #>
    [CmdletBinding()]
    param(
        [switch]$Mute,
        [string[]]$ClaudeArgs = @(),
        [int]$SilenceSec = 6
    )
    if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { throw "Can't find the claude command. Install Claude Code, then open a new terminal and try again." }

    $prevOut = $OutputEncoding; $prevCon = [Console]::OutputEncoding
    $OutputEncoding = [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    $session = $null
    Write-Host 'Voice chat is on. Talk, then pause or say "send it". Say "exit voice" or press Ctrl+C to stop.' -ForegroundColor Cyan
    try {
        while ($true) {
            Write-Host "`nListening..." -ForegroundColor Yellow
            $prompt = Read-ClaudeVoice -SilenceSec $SilenceSec
            if (-not $prompt) {
                $typed = Read-Host "Didn't catch that. Type your message, press Enter to try the mic again, or type q to quit"
                if ($typed -eq 'q') { break }
                if (-not $typed) { continue }
                $prompt = $typed
            }
            if ($prompt -match '^(?i)\W*(exit|quit)( voice)?\W*$') { break }

            Write-Host "You: $prompt" -ForegroundColor Green
            Write-Host "Thinking..." -ForegroundColor DarkGray
            $cargs = @('-p', '--output-format', 'json') + $ClaudeArgs
            if ($session) { $cargs += @('--resume', $session) }
            $raw = $prompt | & claude @cargs        # prompt goes in on stdin: no quoting problems
            $exit = $LASTEXITCODE
            $out = $null
            try { $out = ($raw -join "`n") | ConvertFrom-Json -ErrorAction Stop } catch { }
            if (-not $out -or $out.is_error) {
                $msg = if ($out -and $out.result) { $out.result } else { ($raw -join "`n") }
                Write-Warning "Claude couldn't answer that (exit code $exit). Your conversation is kept, so just try again. Details: $msg"
                continue                             # keep the current session
            }

            if ($out.session_id) { $session = $out.session_id }
            Write-Host "`nClaude: " -ForegroundColor Magenta -NoNewline
            Write-Host $out.result
            if (-not $Mute) { $out.result | Out-ClaudeSpeech }   # waits, so the mic doesn't hear the speaker
        }
    } finally {
        $OutputEncoding = $prevOut; [Console]::OutputEncoding = $prevCon
        Write-Host 'Voice chat is off.' -ForegroundColor Cyan
    }
}

# ---------------------------------------------------------------- 2) one-key dictation toggle

function Switch-VoiceTyping {
    # Presses Win+H: Windows voice typing opens and types into the focused terminal.
    # Run it again (or press Win+H yourself, even inside a running `claude` session) to toggle.
    if (-not ('ClaudeVoice.Keys' -as [type])) {     # compiled on first use, not at import
        Add-Type -Namespace ClaudeVoice -Name Keys -MemberDefinition @'
[DllImport("user32.dll")]
public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
'@
    }
    $k = [ClaudeVoice.Keys]; $ext = 1; $up = 2; $z = [UIntPtr]::Zero
    $k::keybd_event(0x5B, 0, $ext, $z); $k::keybd_event(0x48, 0, 0, $z)
    $k::keybd_event(0x48, 0, $up, $z); $k::keybd_event(0x5B, 0, $ext -bor $up, $z)
}

# ---------------------------------------------------------------- 3) read replies aloud in normal sessions

function Get-ClaudeHookScript {
    # A standalone script for the Stop hook: no module import, so it is fast, works whichever
    # PowerShell edition installed the module, and survives module updates.
    $template = @'
# Written by the CLIVoice PowerShell module (`voiceread on`). Claude Code runs it after each reply.
param([string]$SpeakFile)
$ErrorActionPreference = 'Stop'
$pidFile = Join-Path $env:TEMP 'claudevoice-speaker.pid'

if ($SpeakFile) {
    # Speaker mode: runs hidden in the background, reads the text, cleans up.
    try {
        Add-Type -AssemblyName System.Speech
        $s = New-Object System.Speech.Synthesis.SpeechSynthesizer
        $s.Rate = 1
        $s.Speak([IO.File]::ReadAllText($SpeakFile, [Text.Encoding]::UTF8))
    } finally { Remove-Item -LiteralPath $SpeakFile -ErrorAction SilentlyContinue }
    return
}

if (-not (Test-Path -LiteralPath '__FLAG__')) { return }    # `voiceread off`

function ConvertTo-SpeechText {
__CONVERT__
}

try {
    # Claude Code sends UTF-8 JSON; read it as UTF-8, not the console codepage.
    $reader = New-Object IO.StreamReader([Console]::OpenStandardInput(), (New-Object Text.UTF8Encoding $false))
    $in = $reader.ReadToEnd() | ConvertFrom-Json

    $text = $in.last_assistant_message
    if (-not $text -and $in.transcript_path -and (Test-Path -LiteralPath $in.transcript_path)) {
        $lines = @(Get-Content -LiteralPath $in.transcript_path -Tail 200 -Encoding UTF8)
        for ($i = $lines.Count - 1; $i -ge 0 -and -not $text; $i--) {
            try { $e = $lines[$i] | ConvertFrom-Json } catch { continue }
            if ($e.type -eq 'assistant') {
                $text = (@($e.message.content) | Where-Object type -eq 'text' | ForEach-Object text) -join "`n"
            }
        }
    }
    $text = ConvertTo-SpeechText $text
    if (-not $text) { return }

    # Cut off whatever is still being read, then speak in the background so Claude isn't blocked.
    if (Test-Path $pidFile) {
        $old = Get-Content $pidFile -ErrorAction SilentlyContinue
        if ($old) { Get-Process -Id $old -ErrorAction SilentlyContinue | Where-Object ProcessName -eq 'powershell' | Stop-Process -Force }
    }
    $txt = Join-Path $env:TEMP ("claudevoice-{0}.txt" -f [guid]::NewGuid())
    [IO.File]::WriteAllText($txt, $text, (New-Object Text.UTF8Encoding $true))
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p = Start-Process $ps -WindowStyle Hidden -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-SpeakFile', "`"$txt`"")
    Set-Content -LiteralPath $pidFile -Value $p.Id
} catch { exit 0 }    # never bother Claude Code with errors from read-aloud
'@
    $template.Replace('__FLAG__', ($script:TtsFlag -replace "'", "''")).
              Replace('__CONVERT__', ${function:ConvertTo-SpeechText}.ToString())
}

function Read-ClaudeSettings([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]@{} }
    $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)     # UTF-8 with or without BOM
    if (-not $raw.Trim()) { return [pscustomobject]@{} }
    try { $raw | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "Your Claude settings file has an error, so nothing was changed. Fix $Path and try again. Details: $($_.Exception.Message)" }
}

function Write-ClaudeSettings([string]$Path, $Settings) {
    # Windows PowerShell 5.1 serializes some arrays as {"value":[..],"Count":n}; this type data causes it.
    if ($PSVersionTable.PSEdition -ne 'Core') { Remove-TypeData System.Array -ErrorAction SilentlyContinue }
    $json = $Settings | ConvertTo-Json -Depth 50
    $null = $json | ConvertFrom-Json -ErrorAction Stop                 # never write something unreadable
    if (Test-Path -LiteralPath $Path) { Copy-Item -LiteralPath $Path "$Path.bak" -Force }
    [IO.File]::WriteAllText($Path, $json, (New-Object Text.UTF8Encoding $false))   # UTF-8, no BOM
}

function Install-ClaudeSpeakHook {
    # Adds a Stop hook to ~/.claude/settings.json (a backup is saved first). Safe to run twice.
    New-Item -ItemType Directory -Force $script:StateDir | Out-Null
    Write-Utf8Bom $script:HookScript (Get-ClaudeHookScript)            # refreshed every time
    $settingsPath = Join-Path $script:StateDir 'settings.json'
    $settings = Read-ClaudeSettings $settingsPath

    $existing = @($settings.hooks.Stop | ForEach-Object { $_.hooks } | Where-Object { $_.command -match $script:HookMatch })
    if ($existing.Count) { return }

    $cmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f ($script:HookScript -replace '\\', '/')
    if (-not $settings.PSObject.Properties['hooks']) { $settings | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) }
    $stop = @($settings.hooks.Stop | Where-Object { $_ }) + [pscustomobject]@{
        hooks = @([pscustomobject]@{ type = 'command'; command = $cmd })
    }
    if ($settings.hooks.PSObject.Properties['Stop']) { $settings.hooks.Stop = $stop }
    else { $settings.hooks | Add-Member -NotePropertyName Stop -NotePropertyValue $stop }

    Write-ClaudeSettings $settingsPath $settings
    Write-Host "Set up read-aloud in $settingsPath (your previous settings are saved as settings.json.bak). Restart claude for it to take effect." -ForegroundColor DarkGray
}

function Uninstall-ClaudeSpeakHook {
    # Removes the hook from settings.json and deletes the hook script. Other settings are kept.
    $settingsPath = Join-Path $script:StateDir 'settings.json'
    $settings = Read-ClaudeSettings $settingsPath
    if ($settings.PSObject.Properties['hooks'] -and $settings.hooks.PSObject.Properties['Stop']) {
        $groups = foreach ($g in @($settings.hooks.Stop)) {
            $keep = @($g.hooks | Where-Object { $_.command -notmatch $script:HookMatch })
            if ($keep.Count) { $g.hooks = $keep; $g }
        }
        $groups = @($groups)
        if ($groups.Count) { $settings.hooks.Stop = $groups } else { $settings.hooks.PSObject.Properties.Remove('Stop') }
        if (-not @($settings.hooks.PSObject.Properties).Count) { $settings.PSObject.Properties.Remove('hooks') }
        Write-ClaudeSettings $settingsPath $settings
    }
    Remove-Item -LiteralPath $script:HookScript, $script:TtsFlag -ErrorAction SilentlyContinue
    Write-Host "Removed read-aloud from $settingsPath. Your other settings are unchanged." -ForegroundColor Cyan
}

function Set-ClaudeSpeech {
    param([Parameter(Mandatory)][ValidateSet('on', 'off', 'uninstall')][string]$State)
    switch ($State) {
        'on' {
            Install-ClaudeSpeakHook
            New-Item -ItemType File -Force $script:TtsFlag | Out-Null
            Write-Host "Claude's replies will be read aloud. Type voicestop to stop the current one, or voiceread off to turn this off." -ForegroundColor Cyan
        }
        'off' {
            Remove-Item $script:TtsFlag -ErrorAction SilentlyContinue
            Stop-ClaudeSpeech
            Write-Host 'Read-aloud is off. Type voiceread on to turn it back on, or voiceread uninstall to remove it from your Claude settings.' -ForegroundColor Cyan
        }
        'uninstall' {
            Stop-ClaudeSpeech
            Uninstall-ClaudeSpeakHook
        }
    }
}

# ---------------------------------------------------------------- 4) help: welcome text + clickable help window

$script:ManualUrl = 'https://github.com/divyekksoni/CLIVoice/blob/main/MANUAL.md'
$script:Version   = try { (Import-PowerShellDataFile (Join-Path $PSScriptRoot 'CLIVoice.psd1')).ModuleVersion } catch { '' }

function Write-ClaudeVoiceWelcome {
    $v = $script:Version
    Write-Host ''
    Write-Host "  CLIVoice $v is ready - talk to Claude Code with your voice." -ForegroundColor Cyan
    Write-Host ''
    $rows = @(
        @('voicechat',        'Talk to Claude hands-free (say "exit voice" to stop)'),
        @('voicetype',        'Type by speaking, in any window (same as Win+H)'),
        @('voiceread on',     'Read every Claude reply aloud (voiceread off to stop)'),
        @('voicesay "hello"', 'Read any text aloud'),
        @('voicestop',        'Stop speaking')
    )
    foreach ($r in $rows) {
        Write-Host ('    {0,-18}' -f $r[0]) -ForegroundColor Yellow -NoNewline
        Write-Host $r[1]
    }
    Write-Host ''
    Write-Host '  Type ' -NoNewline; Write-Host 'voicehelp' -ForegroundColor Yellow -NoNewline
    Write-Host ' for a clickable help window. Manual: ' -NoNewline; Write-Host $script:ManualUrl -ForegroundColor DarkCyan
    Write-Host ''
}

function Show-ClaudeVoiceHelp {
    <#
      Opens a small help window. Click a command to run it in this terminal.
      voicehelp -Text prints the same help in the terminal instead.
    #>
    [CmdletBinding()]
    param([switch]$Text)
    if ($Text) { Write-ClaudeVoiceWelcome; return }
    try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop }
    catch { Write-ClaudeVoiceWelcome; return }

    [System.Windows.Forms.Application]::EnableVisualStyles()
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'CLIVoice - quick help'
    $form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false; $form.MinimizeBox = $false
    $form.StartPosition = 'CenterScreen'; $form.TopMost = $true; $form.ShowInTaskbar = $true
    $form.AutoScaleMode = 'Dpi'; $form.AutoSize = $true; $form.AutoSizeMode = 'GrowAndShrink'
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $form.Padding = New-Object System.Windows.Forms.Padding(14)
    $form.Add_Shown({ $this.Activate() })

    $grid = New-Object System.Windows.Forms.TableLayoutPanel
    $grid.ColumnCount = 2; $grid.AutoSize = $true; $grid.AutoSizeMode = 'GrowAndShrink'
    $grid.Location = New-Object System.Drawing.Point(14, 14)
    $form.Controls.Add($grid)

    $head = New-Object System.Windows.Forms.Label
    $head.Text = "Talk to Claude Code with your voice.`nClick a command to run it in your terminal."
    $head.AutoSize = $true; $head.Margin = New-Object System.Windows.Forms.Padding(3, 0, 3, 12)
    $grid.Controls.Add($head, 0, 0); $grid.SetColumnSpan($head, 2)

    $rows = @(
        @('voicechat',        'voicechat',     'Talk to Claude hands-free. Pause or say "send it" to send; say "exit voice" to stop.'),
        @('voicetype',        'voicetype',     'Type by speaking into any window (same as Win+H). Run again to close.'),
        @('voiceread on',     'voiceread on',  'Read every Claude reply aloud in normal claude sessions. Restart claude after.'),
        @('voiceread off',    'voiceread off', 'Stop reading replies aloud.'),
        @('voicesay "hello"', 'voicesay',      'Test your speakers. In the terminal: "any text" | voicesay'),
        @('voicestop',        'voicestop',     'Stop speaking right now.'),
        @('Open manual',      'manual',        'Setup, tips and troubleshooting (opens your browser).')
    )
    $row = 1
    foreach ($r in $rows) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $r[0]; $b.Tag = $r[1]; $b.AutoSize = $true
        $b.MinimumSize = New-Object System.Drawing.Size(150, 34)
        $b.Font = New-Object System.Drawing.Font('Consolas', 10)
        $b.Add_Click({ $f = $this.FindForm(); $f.Tag = $this.Tag; $f.Close() })
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $r[2]; $l.AutoSize = $true; $l.Anchor = 'Left'
        $l.MaximumSize = New-Object System.Drawing.Size(430, 0)
        $grid.Controls.Add($b, 0, $row); $grid.Controls.Add($l, 1, $row); $row++
    }

    [void]$form.ShowDialog()
    $choice = $form.Tag
    $form.Dispose()
    if (-not $choice) { return }

    if ($choice -ne 'manual') { Write-Host "> $choice" -ForegroundColor DarkGray }   # so people learn the command
    switch ($choice) {
        'voicechat'     { Start-ClaudeVoice }
        'voicetype'     { Start-Sleep -Milliseconds 400; Switch-VoiceTyping }    # let focus return to the terminal
        'voiceread on'  { Set-ClaudeSpeech on }
        'voiceread off' { Set-ClaudeSpeech off }
        'voicesay'      { 'Hello! CLIVoice is working.' | Out-ClaudeSpeech }
        'voicestop'     { Stop-ClaudeSpeech }
        'manual'        { Start-Process $script:ManualUrl }
    }
}

# ---------------------------------------------------------------- exports

Set-Alias voicechat Start-ClaudeVoice
Set-Alias voicetype Switch-VoiceTyping
Set-Alias voiceread Set-ClaudeSpeech
Set-Alias voicesay  Out-ClaudeSpeech
Set-Alias voicestop Stop-ClaudeSpeech
Set-Alias voicehelp Show-ClaudeVoiceHelp

Export-ModuleMember -Function Start-ClaudeVoice, Read-ClaudeVoice, Switch-VoiceTyping, Set-ClaudeSpeech,
    Out-ClaudeSpeech, Stop-ClaudeSpeech, Install-ClaudeSpeakHook, Uninstall-ClaudeSpeakHook, Show-ClaudeVoiceHelp `
    -Alias voicechat, voicetype, voiceread, voicesay, voicestop, voicehelp

# First load of each new version in an interactive terminal: show how to get started (once).
try {
    $interactive = [Environment]::UserInteractive -and $Host.Name -eq 'ConsoleHost' -and
                   -not ([Environment]::GetCommandLineArgs() -match '^-noni')
    $seenFile = Join-Path $script:StateDir 'clivoice-welcome.txt'
    $seen = if (Test-Path -LiteralPath $seenFile) { Get-Content -LiteralPath $seenFile -TotalCount 1 }
    $ver = "$script:Version"
    if ($interactive -and $seen -ne $ver) {
        Write-ClaudeVoiceWelcome
        New-Item -ItemType Directory -Force $script:StateDir | Out-Null
        Set-Content -LiteralPath $seenFile -Value $ver
    }
} catch { }
