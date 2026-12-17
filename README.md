# LocalType

LocalType is an offline dictation app for Apple silicon Macs running macOS 26 or later. Hold **Fn** to dictate into the active app, or double-tap **Fn** to go hands-free. A glass pill follows the pointer and reacts to your voice.

## Install

1. Download the arm64 ZIP from [Releases](https://github.com/chunbucket/LocalType/releases/latest). The ZIP includes the Core ML speech model. GitHub’s source archives require a separate build and model download.
2. To check the download, save the matching SHA-256 file beside the ZIP and run `shasum -a 256 -c LocalType-0.35-arm64.zip.sha256` from that directory.
3. Unzip, quit any running copy, and move LocalType.app to Applications. Open it and look for the waveform in the menu bar.
4. The build is ad hoc signed and has no Apple notarization. macOS may block it. If you trust the download, review the app-specific **Open Anyway** option in System Settings → Privacy & Security after the first launch attempt. You can also build from source below.
5. Allow microphone access. Enable Accessibility for Fn and automatic paste. Check the history and clipboard behavior below before dictating sensitive text.

The packaged app loads NVIDIA Parakeet TDT 0.6B v3 from its bundle. No account or API key is required. See [third-party credits](THIRD_PARTY.md).

## Use

In System Settings → Keyboard, set “Press 🌐 key to” to “Do Nothing” so macOS leaves Fn available. Control-Command-Space still opens Emoji & Symbols. Quit other Fn dictation utilities. Allow Microphone and Accessibility for LocalType. The latter lets the app intercept Fn and send Command-V. Hold Fn alone and speak when the pill appears. Release to transcribe. Taps shorter than 320 ms pause the microphone and discard the first tap’s audio. Double-tap Fn to lock hands-free recording, then tap Fn once to finish. Escape discards recording. Press another key while holding Fn to cancel. Control-Option-Space is the backup hold shortcut. A waveform menu also lets you start and finish manually. Recording ends automatically after two minutes.

The app replaces the local clipboard with the transcript. Without Accessibility or if another app takes focus, paste manually. Check the insertion point before dictating, especially before switching windows. Clipboard managers and destination apps can keep or sync text independently. Audio stays in memory. The copy shortcuts retain the latest original and cleaned text in memory until quit. The clipboard survives quit.

LocalType chooses one recognizer per recording. Clips up to six seconds use the installed US English SpeechTranscriber when available. Longer clips and Macs without that speech asset use Parakeet. Short clips are assumed to be English. No second transcript is generated.

By default Remove ums and uhs strips standalone hesitation sounds and tidies nearby punctuation. Turn it off with Clean up speech off for verbatim text plus spacing. Saved history retains the original wording alongside the result. Enable Clean up speech to remove fillers, repeated words and some false starts. For supported inputs longer than 12 characters, optional Apple Intelligence polishing is off by default. It requires an available on-device model and may change meaning. Review edited text. Copy original wording recovers the last unedited transcript. With cleanup enabled, Messages uses a casual, single-paragraph style and drops the final period. Other apps retain standard punctuation. The editor gets the current dictation and the chosen style. It does not read chat history.

For spacing, the app checks one character before the caret in supported apps. If caret data is unavailable it can use the last character pasted in the same app for 90 seconds, until another keypress or click. A new empty field, selection or existing whitespace takes precedence over that fallback. No cloud model is selected. The normal executable loads existing speech assets only and applies a deny-network sandbox profile at startup. The sandbox API is deprecated and may stop working on future releases of macOS.

## History and analytics

Open History & Analytics from the waveform menu. Search both versions of the text, filter by app or date, and copy an entry or expand its original wording. The totals reflect the current filters. Words are whitespace-separated tokens in the final text. Words per minute divides that count by the total recorded minutes, including pauses.

Save Dictation History is on by default. Successful dictations across apps, including copy-only results, stay in `~/Library/Application Support/LocalType/History.sqlite` until deleted. Each row contains the start time, recording duration, frontmost app name at recording start, original transcript, final text, and word count. This does not establish whether anything was sent. LocalType does not save audio, typed edits, screen contents, canceled recordings, empty results, or CLI tests.

Use Save Dictation History to pause future saves. The trash icon deletes one entry, and Clear History deletes all entries regardless of filters. Neither changes the system clipboard, in-memory copy shortcuts, destination apps, or backups. Show in Finder reveals the SQLite file. It is owner-only, with no separate database encryption. Other software running under your account may have access.

## Development

Use Swift 6.2 or newer with the macOS 26 SDK. For a source build, fetch the dependency and model once while online. The setup command stores the model under `~/Library/Application Support/FluidAudio/Models`.

    swift run -c release -Xswiftc -DMODEL_SETUP LocalType

For a local build that uses the cached model, quit LocalType first and run

    ./build.sh
    open ~/Applications/LocalType.app

Ad hoc signing may require reauthorizing the app in Privacy & Security after rebuilding.

To build a standalone ZIP and SHA-256 checksum in `dist/`, run `./package.sh` after model setup. This leaves the installed app unchanged.

Test speech decoding without microphone access.

    say -o .build/test.aiff 'This is a test of local dictation. I love making music on my computer.'
    .build/release/LocalType --test .build/test.aiff

The smoke test checks the Fn gesture logic, basic cleanup, app styles, spacing and the word music. It does not test the microphone, shortcuts or paste.

## Indicator

The indicator springs outward horizontally from its center. Its height stays fixed as the sides slide back in on release. Reduce Motion skips both transitions. The 80 × 38 point Liquid Glass pill carries one continuous light strand. Five microphone bands drive the wave. Pearl supplies the five measured levels and their upper frequency limits to the system renderer. During pauses the strand ripples slowly. Changes in voiced pitch and sudden syllables briefly boost the corresponding bands. The native wave handles its own smoothing. On release the last ripple decays as the pill fades, independently of paste. Reduce Motion keeps the strand still.

Follow Cursor is on by default for recording and status notices, including “No speech detected” and clipboard confirmations. The pill stays below the pointer, moves above it near the bottom edge, and ignores clicks. Turn off Follow Cursor in the waveform menu for a fixed bottom-center position. Pointer tracking stops when the indicator hides. The visual meter responds down to roughly −54 dBFS without changing the microphone gain.

Indicator Color defaults to Pearl, a white highlight with cool and warm edges. Choose a solid preset or Custom… for a fixed tint. Hands-free mode increases the highlight intensity.

On macOS build 26B131, Pearl uses SwiftUI’s private Siri glass and attending wave over a refractive AppKit lens. The system animates the wave. LocalType adjusts its light and moves the ends with speech. The shoulders of the glass gently change curvature independently. No Siri session or network access is involved. The private Swift interface is restricted to the tested OS build. On other builds, Pearl tries the installed DesignLibrary Metal kernel `siriEffect` and then a local light strand. Fixed colors and reduced motion use the local strand.

Use `.build/release/LocalType --preview` to check the animation with simulated input. Test local files with `.build/release/LocalType --transcribe file1.wav file2.wav`.

Run the storage smoke test against an isolated temporary database.

    swiftc Sources/LocalType/HistoryStore.swift Tests/History/main.swift -o .build/history-smoke && .build/history-smoke
