# Audiobook Notetaker — Android app

A standalone Android audio player that writes timestamps to the same
`timestamp_log.json` used by the Obsidian vault, so `process_timestamps.py`
can fill in transcript text exactly as it does for the in-Obsidian player.

## Quick Start

For a first-time install on Windows:

1. Install prerequisites:
  - Node.js 18+
  - JDK 17
  - Android Studio with SDK 33+
2. Clone the repo and install dependencies:

```powershell
git clone https://github.com/Lakens/audiobook_notetaker.git
cd audiobook_notetaker
npm install
```

3. Build and run:

```powershell
npx react-native run-android
```

4. For release APK:

```powershell
cd android
./gradlew assembleRelease
```

5. Open the app settings and configure timestamp path:

```text
/storage/emulated/0/obsidian/99 - System/timestamp_log.json
```

## Features

| Feature | How |
|---------|-----|
| Background audio | Android foreground service (MediaSession) |
| Lock screen / notification controls | ⏮ ⏪ ▶/⏸ ⏩ |
| **Mark timestamp** | Tap ⏱ button in app |
| **Mark from lock screen** | Tap ⏮ (Previous) in notification |
| **Mark via headphones** | Triple-press centre button → "previous track" → mark |
| Speed control | 0.5× – 2× |
| +/- 30 s skip | ⏪ ⏩ buttons |
| Resume last file on reopen | Saved in AsyncStorage |
| Pending queue | Timestamps queued if no path set; flushed on next open |

---

## Prerequisites

| Tool | Version |
|------|---------|
| Node.js | ≥ 18 |
| JDK | 17 (required by React Native 0.73) |
| Android Studio | Hedgehog or newer |
| Android SDK | API 33+ target, API 24+ min |

Ensure `ANDROID_HOME` and `JAVA_HOME` are set in your environment.

---

## Setup

### 1 — Scaffold the React Native project

```bash
npx react-native@0.73.6 init AudiobookNotetaker --template react-native-template-typescript
cd AudiobookNotetaker
```

### 2 — Replace generated files with this project's source

Copy from this folder (`audiobook_notetaker/`) into the newly created `AudiobookNotetaker/`:

```
App.tsx          → replace the generated App.tsx
index.js         → replace the generated index.js
src/             → copy the whole src/ folder
```

### 3 — Install dependencies

```bash
npm install \
  react-native-track-player@^4.1.1 \
  react-native-fs@^2.20.0 \
  react-native-document-picker@^9.1.1 \
  @react-native-community/slider@^4.5.2 \
  @react-navigation/native@^6.1.17 \
  "@react-navigation/native-stack@^6.9.26" \
  @react-native-async-storage/async-storage@^1.23.1 \
  react-native-screens@^3.31.1 \
  react-native-safe-area-context@^4.10.5 \
  react-native-permissions@^4.1.5
```

### 4 — Apply Android permissions

Open `android/app/src/main/AndroidManifest.xml` and add the permissions listed in
`android_patches/AndroidManifest_additions.xml` — paste them inside `<manifest>` but
outside `<application>`.

`react-native-track-player` autolinking should add its own service declaration, but if
background audio fails, also add:

```xml
<service
    android:name="com.doublesymmetry.trackplayer.service.MusicService"
    android:exported="false"
    android:foregroundServiceType="mediaPlayback" />
```

inside `<application>`.

### 5 — Grant storage permission on the device

On **Android 11+** the app needs "All files access" to write to the OneDrive folder:

> Settings → Apps → Audiobook Notetaker → Permissions → Files and media
> → **Allow management of all files**

The Settings screen inside the app shows a banner and an "Open Settings" shortcut if
the permission is missing.

On **Android 10 and below** the app requests `WRITE_EXTERNAL_STORAGE` at runtime.

### 6 — Build and run

```bash
# With a device connected (USB debugging on) or an emulator running:
npx react-native run-android
```

For a release APK you can sideload:

```bash
cd android && ./gradlew assembleRelease
# APK at: android/app/build/outputs/apk/release/app-release.apk
```

---

## Configuration (in-app)

Open **⚙ Settings** and set the **Timestamp log path** to the full on-device path of
`timestamp_log.json` inside your vault.

Android path:

```
/storage/emulated/0/obsidian/99 - System/timestamp_log.json
```

The app pre-fills this path. Tap **Test path** to verify the directory exists, then
**Save path**.

---

## How timestamps are stored

Each mark writes one JSON entry identical to what the Obsidian button produces:

```json
{
  "note_path": "09_audio_video_notes/Laudan - 1977 - Progress….md",
  "note_title": "Laudan - 1977 - Progress…",
  "timestamp": "1:26:10",
  "seconds": 5170,
  "logged_at": "2026-04-19T10:06:06.801Z",
  "processed": false
}
```

The note path is derived from the audio filename (extension stripped).
Make sure the MP3 filename matches the Obsidian note stem exactly.

Run `process_timestamps.py` (or click the Obsidian shell command) as usual —
the new entries will be picked up alongside any made inside Obsidian.

---

## Headphone triple-tap — how it works

Android routes media button events to the active `MediaSession`.
Most Bluetooth and wired headphones map button taps as:

| Taps | Android key code | TrackPlayer event |
|------|-----------------|-------------------|
| 1 | `MEDIA_PLAY_PAUSE` | `RemotePlay` / `RemotePause` |
| 2 | `MEDIA_NEXT` | `RemoteNextTrack` |
| **3** | **`MEDIA_PREVIOUS`** | **`RemotePreviousTrack` → mark** |

The app intercepts `RemotePreviousTrack` in `AudioService.ts` and calls
`markTimestamp()` instead of seeking backwards.

If your headphones use a different triple-tap action, or if you prefer a different
gesture, the `Event.RemoteNextTrack` handler can be repurposed similarly.

---

## Pending queue

If no log path is saved yet (first launch), timestamps are queued in AsyncStorage.
They are flushed to disk automatically when:

- The log path is saved in Settings
- The app comes back to the foreground while a path is configured

The Settings screen shows a "Flush N pending timestamps" button if the queue is
non-empty.

---

## Troubleshooting

| Problem | Fix |
|---------|-----|
| No notification / background audio stops | Check `FOREGROUND_SERVICE` permission and the MusicService declaration in AndroidManifest |
| Write fails — "permission denied" | Grant "All files access" on Android 11+, or `WRITE_EXTERNAL_STORAGE` on Android ≤10 |
| Triple-tap does nothing | Verify headphones send `MEDIA_PREVIOUS`; some models only send `MEDIA_PLAY_PAUSE` for all taps |
| OneDrive path not found | Open OneDrive app, enable offline sync for the vault folder, then check the exact path with a file manager |
| App crashes on startup | Run `npx react-native log-android` and check for native module link issues; try `cd android && ./gradlew clean` |

---

## Second app variant: Audio Note Recorder

This repository now also includes a recorder-only variant with one action button:

- Press and hold the button: start recording
- Release the button: stop and save file
- Output filename format: `audio_note_YYYYMMDDHHMMSS.m4a`
- Top mode switch:
  - Left: `audio_note` (default) -> save to `audio_notes`
  - Right: `AI_task` -> save to `AI_task`

### Files

- `AppAudioNote.tsx`
- `index.audio-note.js`
- `src/screens/AudioNoteRecorderScreen.tsx`

### Output folder

By default, recordings are written to:

```
/storage/emulated/0/obsidian/09_audio_video_notes/audio_notes
```

When `AI_task` mode is selected, recordings are written to:

```
/storage/emulated/0/obsidian/09_audio_video_notes/AI_task
```

### Required Android permissions

In addition to storage permissions, add microphone permission in AndroidManifest:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO" />
```

### How to run this variant

The default entry (`index.js`) still points to the audiobook app.

To run the recorder variant, temporarily change `index.js` to import `AppAudioNote` instead of `App`:

```js
import { AppRegistry } from 'react-native';
import AppAudioNote from './AppAudioNote';
import { name as appName } from './app.json';

AppRegistry.registerComponent(appName, () => AppAudioNote);
```

Or copy `index.audio-note.js` over `index.js` before building.

---

## Windows watcher script for transcription (Ollama + Whisper)

This repo includes a scheduled-task-friendly script:

- [scripts/transcribe_audio_notes.ps1](scripts/transcribe_audio_notes.ps1)

What it does on each run:

1. Checks whether Ollama is running.
2. If not running, starts `ollama serve` and waits until ready.
3. Scans `audio_note_*` files in both folders:
  - `C:\Users\dlakens\OneDrive - TU Eindhoven\obsidian\09_audio_video_notes\audio_notes`
  - `C:\Users\dlakens\OneDrive - TU Eindhoven\obsidian\09_audio_video_notes\AI_task`
4. For files without a matching `.md` yet, runs local transcription with your Whisper model.
5. Writes transcripts as `.md` files in the same folder as each source audio file.

Default command:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\transcribe_audio_notes.ps1
```

Optional parameters:

```powershell
.
\scripts\transcribe_audio_notes.ps1 \
  -AudioFolders "C:\Users\dlakens\OneDrive - TU Eindhoven\obsidian\09_audio_video_notes\audio_notes","C:\Users\dlakens\OneDrive - TU Eindhoven\obsidian\09_audio_video_notes\AI_task" \
  -WhisperModel whisper \
  -LogPath "C:\Users\dlakens\OneDrive - TU Eindhoven\obsidian\09_audio_video_notes\audio_notes\transcribe_audio_notes.log"
```

To re-transcribe everything (overwrite existing `.md` files):

```powershell
.\scripts\transcribe_audio_notes.ps1 -ReprocessAll
```

If `-LogPath` is omitted, the script logs to:

```text
<FirstAudioFolder>\transcribe_audio_notes.log
```

### Import ready Task Scheduler job

An importable XML is included at:

- [scripts/task_scheduler/transcribe_audio_notes_task.xml](scripts/task_scheduler/transcribe_audio_notes_task.xml)

Import steps:

1. Open **Task Scheduler**.
2. Select **Task Scheduler Library**.
3. Click **Import Task...**.
4. Choose `scripts/task_scheduler/transcribe_audio_notes_task.xml`.
5. Save the task.

The imported task is configured to:

- Run every 5 minutes
- Start when available if a run was missed
- Ignore overlapping runs
- Execute the PowerShell script over both `audio_notes` and `AI_task` folders with the default log path in `audio_notes`

## Release Safety Checklist

Before pushing to a public repository:

1. Search for personal machine paths and usernames:
  - Example pattern: `C:\Users\<name>`
2. Remove vault-specific private paths from defaults:
  - Prefer USERPROFILE-based defaults or placeholders.
3. Check for credentials/secrets:
  - API keys
  - tokens
  - passwords
  - private keys
4. Ensure `.gitignore` excludes local runtime artifacts:
  - logs
  - env files
  - build outputs
5. Re-scan before commit with ripgrep:

```powershell
rg -n "api[_-]?key|token|secret|password|BEGIN RSA|BEGIN OPENSSH|C:\\Users\\" -S
```

6. Confirm docs use generic placeholders:
  - `C:\path\to\...`
  - `C:\Users\<you>\...`

## Windows automation pipeline for audio notes and AI tasks (new setup)

This repository now includes a full Windows background automation pipeline:

- [scripts/transcribe_audio_notes.ps1](scripts/transcribe_audio_notes.ps1)
- [scripts/create_todo_from_ai_tasks.ps1](scripts/create_todo_from_ai_tasks.ps1)
- [scripts/run_audio_note_pipeline_hidden.vbs](scripts/run_audio_note_pipeline_hidden.vbs)

### End-to-end flow

1. The scheduled task runs hidden via VBS launcher.
2. Transcription script scans both folders:
  - audio_notes
  - AI_task
3. New audio_note_*.m4a or other supported audio files are transcribed to .md files.
4. Source audio is deleted after successful transcript write.
5. AI_task transcript notes are converted into exactly one Obsidian task line per file.
6. Task lines are appended to 01 - Tasks/To-Do.md.
7. Processed source AI_task note files are deleted.

### Task line generation details

The task-conversion script calls Claude CLI non-interactively and enforces one-line task output in Obsidian Tasks format.

Important implementation detail:

- Claude outputs ASCII placeholders first (DUE:, SCHEDULED:, PRIORITY:...)
- PowerShell replaces placeholders with emoji afterward

This avoids UTF-8 emoji corruption when piping CLI output through PowerShell.

Priority mapping:

- highest -> ⏫
- high -> 🔼
- medium -> omitted
- low -> 🔽
- lowest -> ⏬

Date mapping:

- SCHEDULED:YYYY-MM-DD -> ⏳ YYYY-MM-DD
- DUE:YYYY-MM-DD -> 📅 YYYY-MM-DD

### Default commands

Transcribe only:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\transcribe_audio_notes.ps1
```

Convert AI_task transcripts to To-Do lines:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\create_todo_from_ai_tasks.ps1
```

Reprocess existing files:

```powershell
.\scripts\transcribe_audio_notes.ps1 -ReprocessAll
.\scripts\create_todo_from_ai_tasks.ps1 -ReprocessAll
```

### Task Scheduler setup

Importable XML:

- [scripts/task_scheduler/transcribe_audio_notes_task.xml](scripts/task_scheduler/transcribe_audio_notes_task.xml)

The final task design is:

- Task path: \Obsidian\
- Task name: TranscribeAudioNotes
- Trigger: every 5 minutes
- Overlap policy: IgnoreNew
- Action: one hidden launcher action
  - Execute: wscript.exe
  - Arguments: //B "...\\scripts\\run_audio_note_pipeline_hidden.vbs"

Why one action instead of two separate powershell.exe actions:

- Two sequential powershell.exe actions can still produce brief console flashes.
- A single wscript.exe //B launcher running both scripts fully hidden prevents visible pop-ups.

### Known Windows Task Scheduler gotcha

When using Register-ScheduledTask -Xml in PowerShell, importing XML that includes the XML declaration can fail with:

- unable to switch the encoding

Workaround used in this project:

- Strip the XML declaration before registering the task XML string.

### Silent-run checklist for future tasks

Use these patterns to avoid popups:

- Python scripts: pythonw.exe instead of python.exe
- VBScript launchers: wscript.exe //B
- PowerShell actions: add -WindowStyle Hidden and -NonInteractive
- Prefer one hidden launcher for multi-step workflows
