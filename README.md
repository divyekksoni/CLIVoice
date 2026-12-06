# CLIVoice

Talk to the **Claude Code** CLI on Windows, and hear its replies read aloud.

> CLIVoice is an independent community project that works with Claude Code. It is not made, supported or endorsed by Anthropic.

📖 **[Full user manual](MANUAL.md)**: setup, every command, tips and troubleshooting.

## What it does

| Command | Short | What it does |
|---|---|---|
| `Start-ClaudeVoice` | `voicechat` | Hands-free voice chat. Speak, Claude answers, the answer is read aloud. Follow-up questions continue the same conversation. |
| `Switch-VoiceTyping` | `voicetype` | Opens Windows voice typing (Win+H) so you can dictate into the terminal, even inside a normal `claude` session. Run again to close. |
| `Set-ClaudeSpeech on` / `off` / `uninstall` | `voiceread` | Reads every reply aloud in normal `claude` sessions. |
| `Out-ClaudeSpeech` | `voicesay` | Reads any text aloud: `"hello" \| voicesay` |
| `Stop-ClaudeSpeech` | `voicestop` | Stops speaking right away. |
| `Show-ClaudeVoiceHelp` | `voicehelp` | Opens a small help window: click a command to run it. `voicehelp -Text` prints help in the terminal. |

## Requirements

- Windows 10 or 11, with Windows PowerShell 5.1 (built in). Also works when loaded in PowerShell 7.
- [Claude Code](https://docs.claude.com/en/docs/claude-code) installed, so the `claude` command works.
- A microphone, with **Settings > Privacy & security > Microphone > Let desktop apps access your microphone** turned on.
- Speech recognition installed: **Settings > Time & language > Speech**. English (United States) works best.

## Install

```powershell
Install-Module CLIVoice -Scope CurrentUser
```

To have the commands in every new terminal, add this line to your PowerShell profile (`notepad $PROFILE`):

```powershell
Import-Module CLIVoice
```

## Using it

**New here?** Type `voicehelp`. A small window opens with every command; click one to run it. The first time the module loads, a short getting-started guide also appears in the terminal.

**Voice chat:** type `voicechat`. Talk, then pause or say "send it". Say "exit voice" or press Ctrl+C to stop.

Voice chat runs Claude in print mode, where actions that need your approval (like editing files) are refused. To allow file edits:

```powershell
voicechat -ClaudeArgs '--permission-mode','acceptEdits'
```

Other Claude Code options can be passed the same way, e.g. `voicechat -ClaudeArgs '--model','sonnet'`.

**Dictation:** type `voicetype` and speak; your words are typed into the terminal.

**Read replies aloud:** type `voiceread on`, then restart `claude`. Type `voicestop` to stop the current reply, `voiceread off` to pause read-aloud.

## What `voiceread on` changes

`voiceread on` adds a *Stop hook* to your Claude Code settings file, `~/.claude/settings.json`, which runs after each reply. Specifically it:

1. Saves a copy of your current settings as `~/.claude/settings.json.bak`.
2. Writes a small script, `~/.claude/claudevoice-hook.ps1`.
3. Adds one entry under `hooks.Stop` that runs that script. Your other settings are kept as they are.
4. Creates `~/.claude/voice-tts.on`, the on/off switch.

To undo it:

- `voiceread off` pauses read-aloud. The hook stays but does nothing.
- `voiceread uninstall` removes the hook entry and the script. Your other settings are kept.
- You can also restore `settings.json.bak` by hand.

If `settings.json` has an error in it, `voiceread on` refuses to change it.

## License

MIT
