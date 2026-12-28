# Ember 0.1.2 playback on Apple M2

28 December 2026 · 8 GB MacBook Air · macOS 27.2.1 · AC power

[Interactive results](compare.html) · [Playback runs](steady/results.csv) · [After a seek](preview/results.csv) · [Startup timings](startup.csv)

The goals for this iteration were **0.3% of one CPU core and 7 MB of physical memory during 4K playback**. Both remain open. Ember 0.1.2 fits under 7 MB on disk. The signed app contains 6,767,435 bytes including artwork, sample film and codec libraries. Its executable grew by 18,064 bytes to 405,312 bytes.

## What changed

The Blood session owns playback decisions, queue state, controls and transcript search. These optimizations are in the macOS bridge. Eligible streams stay compressed until the system renderer takes them. Core Media reuses packet storage, the player sends adjacent audio samples together and the media queue wakes less often. A thumbnail uses a separate hardware session that transfers a sync frame to a small surface. Its idle timer releases the decoder. The general FFmpeg path remains available.

## Matched playback runs

Each value is the median across two fresh launches per version and format. The preview test has one launch per version. Each run contributes its average CPU and its median physical footprint in decimal MB. Lower is better.

| Scenario | CPU 0.1.1 | CPU 0.1.2 | CPU decrease | MB 0.1.1 | MB 0.1.2 | MB decrease |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 4K MP4 | 4.83% | 2.96% | 39% | 99.0 | 27.8 | 72% |
| 4K MKV | 6.31% | 3.28% | 48% | 98.7 | 27.6 | 72% |
| 4K MP4 after preview and seek | 4.72% | 2.29% | 52% | 72.4 | 28.0 | 61% |

In every measured interval the media clock advanced about 12 seconds, the final retrievable picture was 3840 × 2160, and AVFoundation reported zero dropped or corrupted frames. The renderer's frame counter advanced by 360–363 per window. It updates asynchronously, so the counts can vary around 360 at the observation boundaries. These counters cannot establish exactly which frames reached the physical display.

The [empty-window control](window.csv) measured 10.4–10.6 MB immediately after ordering a plain layer-backed AppKit window in five separate processes. It used no media, controls or Blood runtime. This observation helps explain the 7 MB challenge on this Mac. It does not establish a universal lower bound.

## One-minute check with non-silent audio

The [sustained run](sustained/results.csv) used 0.1.2 and the same 4K MP4 video with two distinct tones encoded as 48 kHz AAC stereo. The player decoded the track with the output muted. The playhead advanced 59.98 seconds. The renderer reported 1,797 frames, 0 dropped and 0 corrupted.

CPU averaged 3.58% of one core. Across 300 readings the median physical footprint was 28.5 MB and the highest was 28.9 MB. The median of the first 50 readings was 28.5 MB and the median of the last 50 was 26.8 MB. This single longer run is separate from the paired comparisons above.

## Conditions and limitations

- Both test bundles used arm64 size optimization and the same measurement hook. The 0.1.1 source archive had SHA-256 `a76fa61ae04f7fcae5d622fd3c7139b62128edcb8cf56e7d4faede9921854937`. The [baseline patch](benchmark-hook.patch) adds only the test harness.
- Both generated 90-second comparison files contain identical compressed HEVC Main 10 SDR video and AAC stereo payloads. The 30 fps test pattern moves and carries a timestamp. The audio track contains silence and is decoded normally. The clip checksums are in [clips.sha256](clips.sha256). VideoToolbox can produce different bytes when regenerating the media.
- The runner opens the file directly at 1× with a normal-position window and muted output. Each process has isolated preferences. Test mode skips Now Playing registration and the display-sleep assertion. The window was reported visible and controls hidden at the two endpoints. No screen capture or profiler ran in the timed process. The second round reverses both file and build order.
- The runner allows four seconds from window creation for startup and for the controls to fade. In the preview scenario it requests a keyframe at 5.5 seconds and seeks to 10.5 seconds one second into warm-up. This scenario measures playback after the interaction. It excludes the transient cost of generating the thumbnail itself.
- The external sampler uses macOS process counters at 5 Hz. Across the matched scenarios it retained 601 samples. CPU equals the change in cumulative user and kernel time divided by elapsed time between the first and last sample. A fully busy core reads 100%. Memory uses `ri_phys_footprint`. The results cover the main process. System media services, GPU work, WindowServer and battery consumption are outside this measurement.
- These are short runs on one machine. CPU varied with system conditions. This test does not rank other players. The earlier [five-player measurements](../README.md) used a different launch method and already-running applications. The selected streams have frames in presentation order. Results for reordered video, HDR, other codecs, long sessions or complex audio can differ.

## Regression checks

- All 17 Blood tests, the app integration tests and both two-hour timeline exercises passed. The long fixtures test search, preview, restore, track selection and seeking near the end. They were not played continuously for two hours.
- The normal decoder matched all 50 independently identified seek targets. For each picture the test compared a grid of 3,600 luma values with a sequential software decode. Compressed display surfaces are converted to linear buffers only in the test. Median verification latencies were 54.8 ms for MKV and 56.7 ms for MP4. The method includes conversion and comparison, so direct timing comparisons with older tests are limited.
- Forced failure at MP4 open and MKV seek recovered through the general decoder. All 50 additional frame comparisons passed. Copy Frame produced full-resolution Core Image output. Twelve preview requests produced three different keyframe pictures per container. The MKV native test also passed with AddressSanitizer and UndefinedBehaviorSanitizer enabled.
- The two tone-bearing AAC fixtures matched the separate FFmpeg command-line decode exactly across 288,768 and 289,792 stereo frames before muted output. Both AC-3 and Opus track-switching tests produced nonzero samples on both tracks. These tests do not establish audible output quality or long-term A/V synchronization.

### Launch check

Six fresh processes per file and version in alternating order. Timing runs from process creation to the first frame retrievable from an offscreen renderer, with ordinary filesystem caching. Finder handoff and physical screen presentation are outside this measurement.

| File | 0.1.1 median | 0.1.2 median | 0.1.2 slowest |
| --- | ---: | ---: | ---: |
| 1080p MP4 | 247.9 ms | 233.9 ms | 247.2 ms |
| 4K MKV | 251.5 ms | 240.0 ms | 285.7 ms |
| 4K MP4 | 226.8 ms | 238.6 ms | 290.9 ms |

The MP4 4K median increased by 11.8 ms. Both other medians decreased. The small sample and ordinary system load limit precision. In a separate verification run that overlapped sanitizer testing, a 1080p launch reached 977.9 ms.

## Reproduce

Run the following commands from the extracted source root on Apple silicon. The build and FFmpeg requirements are in the [project guide](../../README.md). The visible benchmark opens and closes test windows. Omit `--baseline` to measure only the current version. To rebuild the earlier test bundle, apply `benchmark-hook.patch` with `patch -p1` in a separate copy of the 0.1.1 source and run `./scripts/build.sh test` there.

```sh
./scripts/verify.sh --full
./tests/bench/clips.sh
python3 tests/bench/playback.py --visible --runs 2 --baseline build/0.1.1/Bench.app \
  --out build/repeat-steady build/bench-clips/Bench-4K.{mp4,mkv}
python3 tests/bench/playback.py --visible --preview --runs 1 --baseline build/0.1.1/Bench.app \
  --out build/repeat-preview build/bench-clips/Bench-4K.mp4
./tests/bench/tone.sh
python3 tests/bench/playback.py --visible --runs 1 --seconds 60 \
  --out build/repeat-sustained build/bench-clips/Bench-Tones.mp4
python3 tests/launch.py --runs 6 --baseline build/0.1.1/Bench.app \
  build/fixtures/{FullHD.mp4,paired.mkv,paired.mp4}
clang -Oz -fobjc-arc -framework Cocoa tests/bench/window.m -o build/window
for run in 1 2 3 4 5; do build/window; done
```

To recompute the published CPU and memory figures without running a video, use the portable counter logs.

```sh
python3 tests/bench/summarize.py --samples benchmarks/0.1.2/steady/samples.csv
python3 tests/bench/summarize.py --samples benchmarks/0.1.2/preview/samples.csv
python3 tests/bench/summarize.py --seconds 60 --samples benchmarks/0.1.2/sustained/samples.csv
```
