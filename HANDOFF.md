# Handoff notes: what Linux could not test

Branch: `freebuff/a6589028833874d03858f541` (pushed to GitHub).
Everything below was written or changed on Linux with Swift 6.1.2. Linux has no macOS SDK,
AppKit/SwiftUI runtimes, Speech/AVFoundation frameworks, or zsh, so the checks below still
need a macOS 26 / Xcode run.

## What is already verified on Linux

- `tools/fxtest` pure logic (line hand-off, Liquid Glass lens timing): **90 checks passed**.
- `tools/livetest` pure decoder, speech post-processing and caption queues: **7,249 checks
  passed**. This includes a deterministic simulated speech stream (24 phrases, 199 volatile
  drafts, wrong drafts, beam shortenings, retractions and finals) and direct tests of
  `VolatileTracker`, `FinalWords.filter`, `TranscriptTiming` and `LiveCaptions`.
- All `Sources/**/*.swift` files parse with `swiftc -parse -swift-version 5`.
- Liquid Glass / Halo / Spatial effect files typecheck with `-warnings-as-errors` against
  local SwiftUI stubs.
- The `NSLock.withLock` call shape used by `GenTranscriber` for `FinalWords.filter` was
  typechecked against Linux Foundation.
- `tools/livetest.sh`, `tools/fxtest.sh` and existing scripts were only read for syntax;
  they were not run with zsh.
- `git diff --check` is clean.

## Latest changes

First commit `806b837` pushed this handoff and the decoder changes to GitHub before the
follow-up work below.

- `Sources/Generate/LiveDecoder.swift` (new): `VolatileTracker` and `FinalWords` are
  Foundation-only and testable, moved out of `GenTranscriber.swift`.
  - New volatile words are timed near `fedSeconds - recognitionLag` (0.18 s), not glued
    to the previous word's end. A pause therefore starts the next word near the new audio,
    and a multi-word burst spreads back over the recent window with gaps 0.05-0.26 s.
  - Earlier words keep their times; revisions/truncation still follow the longest matching
    prefix; a final resets the tracker through the final end.
  - Removed dead burst state (`burstAnchor`, `prevBurstFed`, `burstFed`, `burstStartIndex`).
  - `GenTranscriber.resultsTask` now reads `fedSeconds` under the same lock as the tracker
    update, and filters final words under the lock through `FinalWords.filter`.
- `Sources/Generate/LiveCaptions.swift`:
  - A volatile draft that matches a confirmed word no longer rewrites that word's text or
    audio times. Only a final result can repair a confirmed word.
  - Consecutive omitted words inserted by a final keep their incoming order (stable sort).
  - Catch-up spacing counts only words actually scheduled, so skipped echo duplicates do
    not delay the rest of a burst.
- `tools/livetest.sh` + `tools/livetest/main.swift` + `tools/livetest/Support.swift`
  (new): offline tests for the decoder, final-word filter, transcript fragment timing,
  caption queue and a simulated volatile/final speech stream. `Support.swift` only provides
  a stand-in `FrameDemand` for the standalone test compile; it is not in the app build.

## 1. First check: build the real app

Linux could not compile the real targets or link the app.

1. On macOS with Xcode / Command Line Tools for macOS 26, run `./build.sh`.
2. Fix any compile errors in the files changed on Linux:
   - `Sources/Generate/LiveDecoder.swift` (new file; `build.sh` should pick it up with
     `Sources`, but confirm it is in the compile list if the script enumerates files).
   - `Sources/Generate/GenTranscriber.swift` (old private tracker and final filter removed;
     both now come from `LiveDecoder.swift` and are called under the shared lock).
   - `Sources/Generate/LiveCaptions.swift` (confirmed-word guard).
   - `Sources/Generate/GenTiming.swift`, `Sources/Core/Lyrics.swift` (unchanged here).
   - `Sources/UI/StagePreview.swift`, `Sources/App/main.swift` (Preview freeze).
   - `Sources/Styles/Effects/*.swift` (new Visualizers; only stubs were checked here).
3. Run the same scripts with zsh:
   - `tools/fxtest.sh`
   - `tools/livetest.sh`
   - If the SDK path differs from `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`,
     update the path in both scripts or invoke `swiftc` directly.

## 2. Preview time freeze + Visualizer checks on macOS

Linux could not launch the app or view rendering. Use `tools/previewframe.sh` (it sets
`LYRICSCREEN_PREVIEW_T=<seconds>` or `LYRICSCREEN_PREVIEW_FRAME=<120 fps frame>`):

- `tools/previewframe.sh 8.108`
- `tools/previewframe.sh 973 frame` (same point at 120 fps)
- Also try `0`, `4.225`, `32`, and a value past the 32 s loop to check wrapping.

Check:
- The app window opens automatically when a frozen time is set, and the log prints
  `[preview] frozen at t = ...`.
- The preview clocks are frozen: the lyric countdown, progress, word reveal, and Visualizer
  motion stop at that frame. Style changes and window resize still redraw it frozen.
- Unfreezing works by relaunching without the env vars.
- If both `T` and `FRAME` are set, `T` wins; invalid values fall back safely.
- Sample frames for Liquid Glass hand-off:
  - 0.508 s / frame 61: lens fades in on Style.
  - 4.225 s / 507: Style preview fades out.
  - 4.308 s / 517: See fades in.
  - 8.025 s / 963: move fades out.
  - 8.108 s / 973: Try fades in; lens is almost full by 8.183 s / 982.
  - 11.425 s / 1371: font fades out.
  - 11.508 s / 1381: Choose fades in.
  - 13.000 s / 1560: full lens.
  - 6.420 s / 770: mid-glide.
- Watch for:
  - Liquid Glass cut-out stays solid during fades (no see-through gaps or ghost text).
  - No blank frame or double image at line hand-off. Spatial exit is now 0.75 s.
  - Halo and Spatial hand-offs at 8.108 s and 11.508 s.
  - Reduce Motion behaves sensibly.
  - Frame cost at 120 fps using `tools/fxbench.sh`; check liquidGlass, halo, spatial.
- The preview label/gating for the new Visualizers was not visually inspected on Linux.

## 3. Live decoder and Speech framework checks on macOS

`VolatileTracker` logic is tested, but the actual SpeechAnalyzer stream, its latency, and its
volatile/final behavior are not. Do a real session with music or speech:

1. Run the built app with `GEN_DEBUG=1` so `gdbg` lines and `SyncLog` live-caption stats are
   visible.
2. Check the live captions on real audio:
   - Words appear near the voice/lyric onset after pauses, not clustered at the previous
     word.
   - Multi-word bursts appear in order, spread across the recent window; nothing appears far
     in the future or jumps backward.
   - A newly revealed word near `fedSeconds - 0.18` does not cause late or early display
     after `LiveCaptions` catch-up scheduling.
   - Prefix revisions, punctuation/case updates, beam shortening, and truncation update the
     visible line without duplicates or flicker.
   - Final results confirm existing words in place, repair text/timing, insert omitted middle
     words, and do not replay old lines.
   - After a final, the next phrase starts after the final end and opens a new line when the
     gap is large.
   - Long songs: watch memory/CPU (`volatileTracker.tracked` is only reset by finals) and
     check `SyncLog` lines for `live captions:` drift/rejects.
3. Tune if needed in `Sources/Generate/LiveDecoder.swift`:
   - `recognitionLag` (currently 0.18 s): increase if Speech results arrive well after the
     audio clock, decrease if words appear ahead of the voice.
   - `minGap` (0.05), `maxGap` (0.26), `singleGap` (0.14), word durations. `LiveCaptions`
     drops incoming words that start within 0.045 s of the previous word, so keep `minGap`
     above that.
   - Confirm the real analyzer's volatile `range.start` and fed audio clock stay on the same
     timeline with `segment: nil`; the tracker assumes that.
4. Verify thread safety/ordering of the changed lock in `GenTranscriber.resultsTask`: reading
   `converted` and updating `volatileTracker` now happens atomically, but only a real run can
   validate the result timing.

## 4. Other known limits / follow-ups

- `LiveCaptions` alignment heuristics and DP scoring are now covered by offline tests and a
  simulated stream, but real correction/insertion cases depend on Speech output and may
  need tuning.
- `FinalWords.filter` heuristics (low-confidence drops, filler repeats, overlap clamping)
  are tested offline against synthetic finals; real Speech confidence values and timings
  are still unverified.
- `TranscriptTiming.words` is tested with timed, un-timed, punctuation and zero-duration
  fragments; the `SpeechTranscriber.Result` adapter around it is still unverified.
- `GenPipeline` onset snapping and final-timing paths were not exercised here.
- `StagePreview.swift` and `App/main.swift` were not typechecked against real SwiftUI/AppKit
  on Linux; only parsed.
- `package.sh`, code signing, Info.plist, notarization, and an Intel/universal build were
  not tested.
- On macOS, if any script relies on `build/` artifacts, do not commit `build/`; it is
  generated output.

## Ranked follow-up ideas (not started)

1. **Replay real SpeechAnalyzer results in `tools/livetest`.** Save real volatile and final
   results from macOS as fixture files, then replay them through the decoder and captions.
   Reason: synthetic streams cannot show real latency, confidence values, or correction
   patterns.
2. **Add an automated macOS audio-file test.** Feed known audio clips through `GenPipeline`
   and check words, start times, duplicates, drops, and delay. Reason: this tests the real
   Speech framework and gives measured numbers to tune constants.
3. **Extract the `resultsTask` flow into a pure state machine.** Cover final and volatile
   order, final resets, cuts, bad ranges, and lock timing in `tools/livetest`. Reason: this
   ordering is currently untested on Linux and can cause missing or repeated words.
4. **Log `LiveCaptions` decisions behind `GEN_DEBUG=1`.** Count rejected drafts, inserted
   words, confirmed words, and stale words. Reason: a real session can then show why a word
   was dropped or flickered.
5. **Add harder property tests.** Use more seeds, many phrases in a row, long phrases over
   4 seconds, duplicate words, Unicode, bad timestamps, and an end-of-stream cut. Reason:
   the current simulation uses one seed and short phrases, so rare alignment bugs can hide.
6. **Test caption line limits and the 4-second final window.** Check long utterances, line
   trimming, and finals that span several lines. Reason: the current stream test keeps every
   phrase inside the final window and does not stress line removal.
7. **Measure memory and CPU for multi-minute sessions.** Check `VolatileTracker` growth,
   `LiveCaptions` alignment cost, and onset-curve trimming. Reason: a full song or a long
   continuous vocal can run much longer than the current tests.
8. **Tune `FinalWords.filter` and `TranscriptTiming` with real data.** Use real confidence
   and timing fixtures to check false drops of quiet sung words and kept noise. Reason: the
   current thresholds are guesses checked only against synthetic values.
9. **Test live caption display state at 120 fps.** Cover word entrance, catch-up spacing,
   line changes, and fades using a pure display-state helper or frame snapshots. Reason:
   schedule tests do not prove the motion is smooth or free of flicker.
10. **Test session lifecycle and saved lyrics.** Cover pause, resume, seek, cancel, finish,
    audio gaps, and compare the saved final words with the live confirmed words. Reason:
    these paths run in the app but are not exercised by the offline tests.

## Suggested order for the next agent

1. `./build.sh` until the real app compiles.
2. `tools/fxtest.sh` and `tools/livetest.sh`.
3. Preview freeze checks and the Visualizer frame list above.
4. Live audio run with `GEN_DEBUG=1`; observe, tune `VolatileTracker` constants if needed,
   and add tests for any real-audio failure.
5. `tools/fxbench.sh` performance check, then packaging/signing.
