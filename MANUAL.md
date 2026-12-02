# CLIVoice User Manual

CLIVoice adds voice to the Claude Code CLI on Windows. You can talk to Claude instead of typing, dictate into any terminal, and have Claude's replies read aloud.

> CLIVoice is an independent community project that works with Claude Code. It is not made, supported or endorsed by Anthropic.

**Contents**
1. [Before you start](#1-before-you-start)
2. [Install](#2-install)
3. [Quick start](#3-quick-start)
4. [Commands](#4-commands)
5. [Voice chat in detail](#5-voice-chat-in-detail)
6. [Read-aloud in normal Claude sessions](#6-read-aloud-in-normal-claude-sessions)
7. [Privacy](#7-privacy)
8. [Troubleshooting](#8-troubleshooting)
9. [Update and uninstall](#9-update-and-uninstall)

---

## 1. Before you start

You need:

| What | How to check or set it up |
|---|---|
| Windows 10 or 11 | Windows PowerShell 5.1 is built in. CLIVoice also works when loaded in PowerShell 7. |
| Claude Code | Type `claude --version` in a terminal. If it isn't found, install Claude Code first. |
| A microphone | Turn on **Settings > Privacy & security > Microphone > Let desktop apps access your microphone**. |
| Speech recognition | **Settings > Time & language > Speech**. English (United States) works best. |
| Speakers or headphones | For hearing replies. Headphones work best in voice chat. |

---

## 2. Install

Open PowerShell and run:

```powershell
Install-Module CLIVoice -Scope CurrentUser
```

If you're asked to trust the PSGallery repository, answer **Y**.

Load the module:

```powershell
Import-Module CLIVoice
```

To load it automatically in every new terminal, open your profile with `notepad $PROFILE`, add the line `Import-Module CLIVoice`, and save. If Notepad says the file doesn't exist, run `New-Item -Force $PROFILE` first.

If you see *"running scripts is disabled on this system"*, run this once:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

---

## 3. Quick start

Try these four commands in order:

```powershell
"Hello, CLIVoice is working" | say      # 1. you hear this
Read-ClaudeVoice                        # 2. speak a sentence, end with "send it"
cv                                      # 3. voice chat with Claude
voice on                                # 4. read replies aloud in normal claude sessions
```

Important: anything in quotes that you're told to *say* to CLIVoice means **speak it into the microphone**, not type it.

---

## 4. Commands

| Command | Short | What it does |
|---|---|---|
| `Start-ClaudeVoice` | `cv` | Hands-free voice chat with Claude |
| `Switch-VoiceTyping` | `mic` | Turns Windows voice typing on or off |
| `Set-ClaudeSpeech on` / `off` / `uninstall` | `voice` | Reads replies aloud in normal `claude` sessions |
| `Out-ClaudeSpeech` | `say` | Reads any text aloud |
| `Stop-ClaudeSpeech` | `hush` | Stops speaking right away |
| `Read-ClaudeVoice` | | Listens once and returns what you said as text |

### `cv`: voice chat

```powershell
cv
cv -Mute                                         # show replies without reading them aloud
cv -SilenceSec 10                                # wait longer before deciding you've finished
cv -ClaudeArgs '--permission-mode','acceptEdits' # let Claude edit files
cv -ClaudeArgs '--model','sonnet'                # pass any Claude Code option
```

See [Voice chat in detail](#5-voice-chat-in-detail).

### `mic`: dictation

```powershell
mic
```

This opens the Windows voice typing bar. Whatever you say is typed into the window you're in. It works anywhere, including inside a normal `claude` session. Run `mic` again, or press **Win+H**, to close it.

`mic` uses Windows' own voice typing, which is usually more accurate than `cv`'s built-in listener. If you prefer typing-style control, use `mic` inside `claude`.

### `voice`: read replies aloud

```powershell
voice on          # turn on (restart claude afterwards)
voice off         # pause
voice uninstall   # remove completely
```

See [Read-aloud in normal Claude sessions](#6-read-aloud-in-normal-claude-sessions).

### `say`: speak any text

```powershell
"Build finished" | say
say "Tests passed" -Rate 3        # speed from -10 (slow) to 10 (fast); default 1
Get-Content notes.txt | say -NoWait   # speak in the background and return immediately
```

Markdown symbols are removed before speaking, links are read as "link", and code blocks are skipped.

Handy pattern: get notified when a long command ends.

```powershell
npm run build; "Build done" | say
```

### `hush`: stop speaking

```powershell
hush
```

Stops anything being read in the background: `say -NoWait` and replies read by `voice on`.

### `Read-ClaudeVoice`: listen once

```powershell
$text = Read-ClaudeVoice
Read-ClaudeVoice -SilenceSec 10
Read-ClaudeVoice -SendWords 'send it', 'done'
```

Useful in your own scripts. It returns what you said, without the send word.

---

## 5. Voice chat in detail

1. Type `cv`. You'll see **Listening...**
2. Speak your question. Short pauses are fine; it keeps listening.
3. To send, either say **"send it"** at the end, or stay quiet for about 6 seconds.
4. Claude's answer is shown and read aloud. CLIVoice doesn't listen while it's speaking, so it won't hear itself.
5. Ask a follow-up. The conversation carries on, so "make it shorter" or "double it" work.
6. To stop, say **"exit voice"** or press **Ctrl+C**.

**If nothing is heard**, you can type your message instead, press Enter to try the mic again, or type `q` to quit.

**About approvals:** voice chat runs Claude in print mode, where actions that would normally ask for your approval (like editing files or running commands) are refused. To allow file edits, start with:

```powershell
cv -ClaudeArgs '--permission-mode','acceptEdits'
```

Only allow what you're comfortable with Claude doing without asking.

**Tips for better recognition:**
- Speak at a normal pace and avoid long "umm"s.
- Use a headset or reduce background noise.
- Train the recognizer: **Control Panel > Speech Recognition > Train your computer to better understand you**.
- For long or technical prompts, `mic` inside `claude` is often more accurate.

---

## 6. Read-aloud in normal Claude sessions

`voice on` makes every Claude reply speak itself, while you keep typing as usual.

```powershell
voice on
claude
```

Restart any `claude` session that was already open so it picks up the change.

- A new reply cuts off the previous one if it's still being read.
- `hush` stops the current reply.
- `voice off` pauses read-aloud. `voice on` resumes it.

### What `voice on` changes

It adds a *Stop hook* to your Claude Code settings file, `~/.claude/settings.json`, which runs after each reply. Specifically it:

1. Saves your current settings as `~/.claude/settings.json.bak`.
2. Writes a small script, `~/.claude/claudevoice-hook.ps1`.
3. Adds one entry under `hooks.Stop` that runs that script. Your other settings are kept as they are.
4. Creates `~/.claude/voice-tts.on`, the on/off switch.

To undo:
- `voice uninstall` removes the hook entry and the script, keeping your other settings.
- Or restore `settings.json.bak` by hand.

If your `settings.json` has an error in it, `voice on` refuses to change it and tells you.

---

## 7. Privacy

- **Speech recognition and text-to-speech run on your PC**, using Windows' built-in speech engine. Your voice audio isn't sent anywhere by CLIVoice.
- **The text of your prompts goes to Claude**, exactly as if you had typed it into `claude`.
- `mic` uses Windows voice typing, which is covered by Microsoft's speech privacy settings (**Settings > Privacy & security > Speech**).
- CLIVoice needs no API keys or accounts of its own and collects no data.

---

## 8. Troubleshooting

| Problem | Fix |
|---|---|
| *"Speech recognition is not installed"* | Add a speech language in **Settings > Time & language > Speech**. English (United States) works best. |
| *"Can't use the microphone"* | Check a mic is connected and turn on **Settings > Privacy & security > Microphone > Let desktop apps access your microphone**. |
| *"Didn't catch that"* every time | Start speaking within about 6 seconds of **Listening...**, or use `cv -SilenceSec 10`. Check the right mic is the default in **Settings > System > Sound > Input**. |
| Words recognized wrongly | Train the recognizer (see [tips](#5-voice-chat-in-detail)), use a headset, or use `mic` instead. |
| *"Can't find the claude command"* | Install Claude Code, then open a new terminal. |
| Claude says it can't edit files in `cv` | Start with `cv -ClaudeArgs '--permission-mode','acceptEdits'`. |
| `voice on` but replies aren't read | Restart `claude`. Run `voice on` again (it's safe to repeat). In Claude Code, `/hooks` should list the Stop hook. |
| *"Your Claude settings file has an error"* | Fix the JSON error in `~/.claude/settings.json`, then run `voice on` again. |
| `mic` does nothing | Press **Win+H** yourself to check voice typing works on your PC. Click into the terminal first so it has focus. |
| Typing `say "text".` gives a *Rate* error | Leave out the trailing period, or put it inside the quotes. |
| *"running scripts is disabled"* | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
| Speech won't stop | `hush`. In voice chat, press Ctrl+C. |

Still stuck? Open an issue: https://github.com/divyekksoni/CLIVoice/issues

---

## 9. Update and uninstall

**Update:**

```powershell
Update-Module CLIVoice
```

Then open a new terminal. If you use `voice on`, run it once more to refresh the hook script.

**Uninstall:**

```powershell
voice uninstall               # if you used voice on
Uninstall-Module CLIVoice
```

Then remove `Import-Module CLIVoice` from your profile (`notepad $PROFILE`).
