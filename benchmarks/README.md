# Ember 0.1.1 versus four Mac players

See the [current 0.1.4 report](0.1.4/README.md) for the latest paired measurements and the [0.1.3 release report](0.1.3/README.md) for updated playback and startup measurements against a rebuilt 0.1.1 and the [21-file test](formats/README.md) for compatibility. The original five-player results below use a different launch method.

28 December 2026 · Apple M2 · 8 GB · macOS 27.2.1 · AC power

**Ember's strongest result is its size.** The installed bundle is 6.75 MB including the sample, artwork and five media libraries. It played all four test files. FFWD, the next smallest third-party player here, occupies 26.95 MB. QuickTime comes with macOS and can use shared components outside its bundle.

**4K playback is the clearest optimization opportunity.** Ember used about 112 MB in both 4K MP4 samples. That was much less than IINA and somewhat more than VLC. QuickTime and FFWD each used under 75 MB and substantially less main-process CPU than Ember. On 1080p MP4 the difference between Ember and QuickTime CPU readings was too small to establish a winner.

## What the players did

The 4K MP4 and MKV contain the same encoded HEVC Main 10 video and silent AAC stereo audio. Packet payloads match on each track. Matroska starts the video timestamps 21 ms later. QuickTime opened the MP4 and returned an incompatibility error for the MKV. It returned the same error for VP9 WebM. That isolates a practical container issue on this Mac, without diagnosing any personal file.

All four third-party players played all four clips under the conditions below. The test confirms that the playhead progressed. Only VLC exposed frame counters in this test. There was no cross-player frame-accuracy, HDR, audio fidelity or sync comparison.

### Average CPU as a percentage of one core

| Player | H.264 1080p MP4 | HEVC 4K MP4 | HEVC 4K MKV | VP9 720p WebM |
| --- | ---: | ---: | ---: | ---: |
| QuickTime Player 10.5 | 2.0% | 1.8–2.5% | Rejected | Rejected |
| Ember 0.1.1 | 1.9% | 6.5–6.8% | 8.0% | 8.0% |
| FFWD 0.6.11 | 6.8% | 2.1–2.5% | 6.2% | 6.6% |
| IINA 1.5.0 | 3.4% | 7.3–21.8% | 21.9% | 6.7% |
| VLC 3.0.24 | 9.6% | 14.2% | 15.9% | 28.0% |

### Median physical footprint of the main process in decimal MB

| Player | H.264 1080p MP4 | HEVC 4K MP4 | HEVC 4K MKV | VP9 720p WebM | App bundle |
| --- | ---: | ---: | ---: | ---: | ---: |
| QuickTime Player | 62.0 | 61.5–71.7 | Rejected | Rejected | 5.59 |
| Ember | 117.3 | 111.9–112.0 | 115.3 | 96.6 | 6.75 |
| FFWD | 87.3 | 60.6–60.7 | 92.7 | 96.4 | 26.95 |
| IINA | 518.4 | 666.0–812.9 | 779.0 | 278.1 | 203.27 |
| VLC | 100.6 | 105.6 | 104.6 | 128.9 | 150.87 |

The MP4 4K ranges are the low and high readings across two 12-second windows per player except VLC, which has one. Every other successful combination has one window. These are exploratory observations. Differences in window size, visibility, rendering mode, cache state and prior playback can affect the result. A comparison of CPU use alone cannot establish battery life or picture quality.

## How the test worked

- The same generated local files were used throughout. They contain a moving test pattern, visible time counter, moving marker and silent stereo track. All are SDR, BT.709, 30 fps. The 90-second MP4 and MKV use AAC. The 36-second WebM uses Opus. The source pattern is scaled from 720p, so decoding these 4K files may be easier than detailed camera footage.
- The sampler captured the main executable at 5 Hz while each player ran at normal speed. The 22 reported windows contain 1,318 process samples. CPU equals the change in cumulative user plus system CPU time divided by the observed wall interval. A busy core would read 100%. The 12-second windows span 11.6 to 11.8 seconds between first and last observed samples. Memory is the median of macOS physical footprint readings. Helpers, shared decoder services, WindowServer and GPU work are outside the comparison.
- Normal app windows and local Open dialogs were used for Ember, IINA, FFWD and QuickTime. Titles and playback positions were checked at the start and end of playback. Samples begin four seconds after starting or resuming each timed test. Player windows were left at each app's own sizing. The CPU timings exclude file picking, initial launch and playback commands.
- Ember's 4K MP4 measurements cover two parts of one session, with a pause between them. QuickTime reopened from the start. FFWD's two windows were adjacent. IINA was relaunched with one movie for each 4K measurement. It resumed close to 01:03 in one trial and started at zero in the other. Its CPU readings were 21.8% and 7.3%, respectively. Earlier multi-window and retained-cache trials were discarded. The reported MKV test for IINA began at zero in a fresh process.
- The first Ember HD measurement overlapped activity in QuickTime and was discarded. The replacement resumed around 00:16, after Ember had already played 4K material. Its 117.3 MB result includes any retained allocations. The HD number is not a minimum memory requirement.
- VLC's initial 4K window stalled. A repeat with its default video window reported zero displayed frames at 5, 13 and 21 seconds. The reported VLC figures use its macOS interface with video in a separate window, window auto-resize disabled and the console statistics interface enabled. The sample ran from 7 to 19 seconds after launch. All four VLC playheads advanced, with 473–480 additional displayed frames between the 5- and 21-second probes. VLC logged the end of its playlist but needed termination after the runner's 28-second timeout. See `vlc-counters.csv`.
- App sizes are the sum of regular file lengths inside the installed or staged bundle, excluding symlinks, caches and external components. IINA contains Intel and Apple silicon code. The other third-party bundles are Apple silicon builds. The sizes here are uncompressed. The Ember release ZIP was 3.52 MB.
- QuickTime, IINA and Ember were the installed builds. [VideoLAN's 3.0.24 release](https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/) and [FFWD's 0.6.11 release](https://github.com/Mstormer/FFWD/releases/tag/v0.6.11) were run from temporary copies after checksum, signature and Gatekeeper checks. The standalone mpv development build failed Gatekeeper assessment and was excluded. No file associations were changed. Generated filenames may remain in local recent-item lists.

## Reading the evidence

Open `compare.html` for the interactive comparison. `apps.csv` contains bundle metadata. `results.csv` contains every accepted window. `samples.csv` contains the underlying counters with relative timestamps and CPU time in nanoseconds since the first sample. `clips.sha256` identifies the measured files. VideoToolbox encoders can produce different bytes on a rerun.

From the project or extracted benchmark archive root, recompute the window results with Python 3.

```sh
python3 tests/bench/summarize.py
```

To repeat the experiment on an Apple silicon Mac, generate the media with an FFmpeg build supporting drawtext, VideoToolbox, libvpx and libopus. Compile the sampler with the Xcode command line tools. Add other player executable paths to the sampler arguments as needed.

```sh
./tests/bench/clips.sh
clang -O2 -Wall -Wextra tests/bench/process.c -o build/bench-sampler
build/bench-sampler -i 200 -n 1500 \
  "$HOME/Applications/Ember.app/Contents/MacOS/Ember" \
  "/System/Applications/QuickTime Player.app/Contents/MacOS/QuickTime Player" \
  "/Applications/IINA.app/Contents/MacOS/IINA" > build/counters.csv
```

Record a manifest with the CSV header `app,clip,begin,end`. Use the executable basename, one of HD, UHD, MKV or VP9, and Unix seconds for the 12-second window. Confirm the playhead advanced, discard overlaps and capture neither startup nor controls in the interval. For the VLC configuration, stage a verified VLC bundle under `build/players` and use `python3 tests/bench/vlc.py Bench-4K.mp4`. Extract the accepted windows into a separate file.

```sh
python3 tests/bench/summarize.py --samples build/repeat-samples.csv \
  --extract build/windows.csv build/counters.csv > build/repeat-results.csv
```

## What to measure next

Prioritize the 4K MP4 decode and display path. Measure CPU inside the demuxer, hardware decoder callbacks and display submission, then compare the working set after switching from 4K back to HD. For a public speed claim, test on-screen launch and seeks with a common visible-frame endpoint, fixed output size, repeated randomized trials, matched audio and frame-drop checks. Ember's earlier offscreen launch results and internal seek tests have different endpoints and are excluded here.
