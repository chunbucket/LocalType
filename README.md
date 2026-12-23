# LocalType

LocalType is an offline dictation app for Apple silicon Macs running macOS 26 or later. Hold **Fn** to dictate into the active app, or double-tap **Fn** to go hands-free. A glass pill follows the pointer and reacts to your voice.

## Install

1. Download `LocalType.dmg` from [Releases](https://github.com/chunbucket/LocalType/releases/latest) (or `https://ency.world/LocalType.dmg`). The DMG includes the Core ML speech model. GitHub’s source archives require a separate build and model download.
2. To check the download, save `LocalType.dmg.sha256` beside the DMG and run `shasum -a 256 -c LocalType.dmg.sha256` from that directory.
3. Open `LocalType.dmg`, quit any running copy, and drag `LocalType.app` to Applications. Open it and look for the waveform in the menu bar.
4. Releases are Developer ID signed and Apple notarized. You can also build from source below.
5. Allow microphone access. Enable Accessibility for Fn and automatic paste. Check the history and clipboard behavior below before dictating sensitive text.

The packaged app loads NVIDIA Parakeet TDT 0.6B v3 from its bundle. No account or API key is required. See [third-party credits](THIRD_PARTY.md).

## Use

In System Settings → Keyboard, set “Press 🌐 key to” to “Do Nothing” so macOS leaves Fn available. Control-Command-Space still opens Emoji & Symbols. Quit other Fn dictation utilities. Allow Microphone and Accessibility for LocalType. Accessibility lets the app intercept Fn and send Command-V.

| Gesture | Result |
| --- | --- |
| Hold Fn | Speak when the glass pill appears. Release to transcribe. |
| Double-tap Fn | The menu bar waveform turns into a lock. Release both taps, speak, then tap Fn once more to finish. |
| Escape | Cancel without pasting or saving a transcript. |
| Control-Option-Space | Hold to dictate if Fn is unavailable. |

For a double-tap, keep the first press under 420 ms and press again within 650 ms of release. A slower system double-click setting can extend the gap to 850 ms. LocalType measures both key events on the same clock and checks the duration of captured audio before discarding the first tap. A recording with at least 420 ms of audio counts as a hold even if the key events arrive together.

The microphone pauses between taps. The pill stays visible across a short gap. Typing cancels a pending double-tap. If typing interrupts a longer Fn hold, use the recovery menu below. Hands-free dictation continues while typing. The menu also lets you start and finish manually. Recording ends automatically after two minutes.

The app replaces the local clipboard with the transcript. Without Accessibility or if another app takes focus, paste manually. Check the insertion point before dictating, especially before switching windows. Clipboard managers and destination apps can keep or sync text independently. Audio stays in memory. The copy shortcuts keep the most recent successful dictation in memory. With history on, they restore the newest saved entry after a restart. The clipboard survives quit.

Clips up to six seconds start with the installed US English SpeechTranscriber when available. Longer clips start with Parakeet. If the first recognizer returns no text or fails, LocalType tries the other one when available. Both run locally. The first nonempty result wins.

## Recover a dictation

You can start a new recording while the previous one transcribes. Each take keeps its own destination and settings. LocalType processes finished recordings in order and saves successful transcripts before attempting to paste. While a transcription is pending, the copy commands are disabled to prevent copying stale text.

- If a system shortcut listener is interrupted during a recording, LocalType tries to finish the transcript without pasting. Look for **Copy last transcript** or open **History & Analytics**.
- If the destination field stays empty, check **History & Analytics** for the recording time. The app name identifies the frontmost app when recording started. It cannot confirm that a particular field accepted the paste. Click the intended field and paste the saved entry manually.
- If recognition fails or typing interrupts a held Fn recording with at least 420 ms of audio, open the waveform menu and choose **Retry and copy** by time. This runs recognition again with a short silent ending and copies the result. Recovering an older clip leaves the newer dictation as the latest.
- Up to three failed or interrupted clips stay in memory for five minutes each, even if text history is paused. **Discard unsaved recordings** removes them immediately. Quitting releases them. Escape cancels the current take without retaining it for retry. No audio is written to disk.
- If a history write fails, LocalType keeps the unsaved text in memory and retries on the next save. **Retry saving to History** retries immediately. Pausing, clearing history or quitting clears pending history writes.

By default Remove ums and uhs strips standalone hesitation sounds and tidies nearby punctuation. Turn it off with Clean up speech off for verbatim text plus spacing. Saved history retains the original wording alongside the result. Enable Clean up speech to remove fillers, repeated words and some false starts. For supported inputs longer than 12 characters, optional Apple Intelligence polishing is off by default. It requires an available on-device model and may change meaning. Review edited text. Copy original wording recovers the last unedited transcript. With cleanup enabled, Messages uses a casual, single-paragraph style and drops the final period. Other apps retain standard punctuation. The editor gets the current dictation and the chosen style. It does not read chat history.

For spacing, the app checks one character before the caret in supported apps. If caret data is unavailable it can use the last character pasted in the same app for 90 seconds, until another keypress or click. A new empty field, selection or existing whitespace takes precedence over that fallback. No cloud model is selected. The normal executable loads existing speech assets only and applies a deny-network sandbox profile at startup. The sandbox API is deprecated and may stop working on future releases of macOS.

## History and analytics

Open History & Analytics from the waveform menu. Search both versions of the text, filter by app or date, and copy an entry or expand its original wording. The totals reflect the current filters. Words are whitespace-separated tokens in the final text. Words per minute divides that count by the total recorded minutes, including pauses.

Save Dictation History is on by default. Successful dictations across apps, including copy-only results, stay in `~/Library/Application Support/LocalType/History.sqlite` until deleted. Each row contains the start time, recording duration, frontmost app name at recording start, original transcript, final text, and word count. This does not establish whether anything was sent. The database contains no audio, typed edits, screen contents, canceled recordings, empty results, or CLI tests.

Use Save Dictation History to pause future saves. The trash icon deletes one entry, and Clear History deletes all entries regardless of filters. Neither changes the system clipboard, in-memory copy shortcuts, destination apps, or backups. Show in Finder reveals the SQLite file. It is owner-only, with no separate database encryption. Other software running under your account may have access.

## Development

Use Swift 6.2 or newer with the macOS 26 SDK. For a source build, fetch the dependency and model once while online. The setup command stores the model under `~/Library/Application Support/FluidAudio/Models`.

    swift run -c release -Xswiftc -DMODEL_SETUP LocalType

For a local build that uses the cached model, quit LocalType first and run

    ./build.sh
    open ~/Applications/LocalType.app

Ad hoc signing may require reauthorizing the app in Privacy & Security after rebuilding.

To build a standalone DMG and SHA-256 checksum in `dist/`, run `./package.sh` after model setup (set `SIGN_IDENTITY` and `NOTARY_PROFILE` for Developer ID signing and notarization). This leaves the installed app unchanged.

Test speech decoding without microphone access.

    say -o .build/test.aiff 'This is a test of local dictation. I love making music on my computer.'
    .build/release/LocalType --test .build/test.aiff

The smoke test checks the Fn gesture logic, basic cleanup, app styles, spacing and the word music. It does not test the microphone, shortcuts or paste.

Run the input tests without opening the microphone or installing global shortcuts.

    mkdir -p .build
    swiftc Sources/LocalType/FnMonitor.swift Sources/LocalType/Gesture.swift Tests/Fn/main.swift -o .build/fn-tests
    .build/fn-tests

The Fn listener handles modifier changes at the hardware event tap. A second listener handles session events and provides a fallback for Fn. The Globe companion event (key code 179) is consumed separately so it cannot count as typing or an extra tap. To check a physical keyboard, double-tap Fn, release both presses and confirm that the lock remains visible for at least a second. Press Escape to discard the test.

## Indicator

The indicator springs outward horizontally from its center. Its height stays fixed as the sides slide back in on release. Reduce Motion skips both transitions. The 80 × 38 point Liquid Glass pill carries one continuous light strand. Five microphone bands drive the wave. Pearl supplies the five measured levels and their upper frequency limits to the system renderer. During pauses the strand ripples slowly. Changes in voiced pitch and sudden syllables briefly boost the corresponding bands. The native wave handles its own smoothing. On release the last ripple decays as the pill fades, independently of paste. Reduce Motion keeps the strand still.

Follow Cursor is on by default for recording and status notices, including “No speech detected” and clipboard confirmations. The pill stays below the pointer, moves above it near the bottom edge, and ignores clicks. Turn off Follow Cursor in the waveform menu for a fixed bottom-center position. Pointer tracking stops when the indicator hides. The visual meter responds down to roughly −54 dBFS without changing the microphone gain.

Indicator Color defaults to Pearl, a white highlight with cool and warm edges. Choose a solid preset or Custom… for a fixed tint. Hands-free mode increases the highlight intensity.

On macOS build 26B131, Pearl uses SwiftUI’s private Siri glass and attending wave over a refractive AppKit lens. The system animates the wave. LocalType adjusts its light and moves the ends with speech. The shoulders of the glass gently change curvature independently. No Siri session or network access is involved. The private Swift interface is restricted to the tested OS build. On other builds, Pearl tries the installed DesignLibrary Metal kernel `siriEffect` and then a local light strand. Fixed colors and reduced motion use the local strand.

Use `.build/release/LocalType --preview` to check the animation with simulated input. Test local files with `.build/release/LocalType --transcribe file1.wav file2.wav`.

Run the queue and storage tests against isolated temporary databases.

    swiftc Sources/LocalType/{Dictation,HistoryStore,HistoryView}.swift Tests/Recovery/main.swift -o .build/recovery-test && .build/recovery-test

    swiftc Sources/LocalType/HistoryStore.swift Tests/History/main.swift -o .build/history-smoke && .build/history-smoke
