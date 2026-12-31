# Ember

**A local video player for Apple silicon Macs, written in Blood and Objective-C.**

[**Download Ember 0.4.0**](https://github.com/9tykeshav/ember/releases/download/v0.4.0/Ember-macOS-arm64.zip) · [Install](#install) · [Release notes](https://github.com/9tykeshav/ember/releases/tag/v0.4.0) · [Benchmarks](#benchmarks) · [Build from source](#build-and-test)

macOS 15 or later · 3.24 MB download · 6.18 MB installed · Ad hoc signed, without Apple notarization

Open MP4, MOV, MKV or WebM files without installing extra codecs. Ember fits the window to the picture, including portrait phone recordings. Move the pointer away to hide the controls, or click the video to pause and bring them back.

<img src="docs/screenshots/search.gif" alt="Typing suitcase in Ember's Find panel lists two matching lines of dialogue, then jumps to each scene" width="760">

*Press **⌘F** to find a line in the current video. Press **⇧⌘F** to search a folder of subtitled videos.*

## What’s new in 0.4.0

- **Find a scene across files.** Choose a line to open the right video, subtitle track and moment. Press **B** to mark it, then **⇧⌘B** to add a note or export your bookmarks to Markdown.
- **Work through a course or series.** Press **⌘L**, drag videos into order, save an M3U8 playlist and pick up where you left off. Ember can prepare the next file while the current one finishes.
- **Hear the words.** Skip quiet gaps, boost dialogue, normalize volume or adjust the three-band EQ. Auto-Sync estimates a single subtitle delay that you can undo.
- **Inspect a cut.** Show the waveform and hold **Option** as you release the timeline. Use the comma and period keys to step through frames. Press **⇧⌘I** for frame counts, the decoder and memory use.

[Folder workflows](#work-through-a-folder) · [Audio and timing](#audio-and-precise-timing) · [Clips and stills](#review-and-share) · [Keyboard shortcuts](#controls)

<table>
  <tr>
    <td><img src="docs/screenshots/dual-subtitles.png" alt="Ember playing a video with Spanish subtitles above and English subtitles below"></td>
    <td><img src="docs/screenshots/home.png" alt="Ember's home screen with Open Video and Open Folder buttons over a sunset landscape"></td>
  </tr>
  <tr>
    <td>Two subtitle languages at once</td>
    <td>Drop in a video or a whole folder</td>
  </tr>
</table>

## Install

1. On an Apple silicon Mac running macOS 15 or newer, download [Ember-macOS-arm64.zip](https://github.com/9tykeshav/ember/releases/download/v0.4.0/Ember-macOS-arm64.zip).
2. Quit any running copy, unzip the download and drag **Ember** into **Applications**. Replace the previous version if prompted.
3. Open Ember. This build is ad hoc signed and has no Apple notarization. If macOS blocks it, check the source of your download before choosing **System Settings → Privacy & Security → Open Anyway**.

[SHA-256 checksums](https://github.com/9tykeshav/ember/releases/download/v0.4.0/SHA256SUMS) · [Source with codec archives](https://github.com/9tykeshav/ember/releases/download/v0.4.0/Ember-source.zip) · [M2 benchmark data](https://github.com/9tykeshav/ember/releases/download/v0.4.0/Ember-benchmarks-M2.zip)

To build from source, run these commands from the project root with the Xcode command line tools and Python 3 installed.

```sh
./scripts/build.sh package
open dist/Ember.app
```

The first build downloads its pinned compiler and codec sources. See [Build and test](#build-and-test) for details.

It plays MP4, MOV, MKV, WebM and other common containers. All 21 combinations in the [format tests](benchmarks/formats/README.md) passed on 0.1.3. Those results apply to that build.

## Try it in 20 seconds

1. Drop a movie on the window, or press **⌘O**. Tap **Space** to pause.
2. Press **⌘F** and type a word from the dialogue, then use **↓** to step through the matches. Each one plays with a short lead-in. A gold mark on the timeline keeps your place.
3. Press **Esc** to return to the exact point where you paused, or **Return** to keep watching the selected scene.
4. Press **T** and choose **Second Subtitles** to see two languages at once. Press **R** to replay the last completed line.

Find also accepts a chapter title, a bookmark or a timestamp such as `42:18` or `1:02:03`. It searches the current subtitle track in the open file. It reads the subtitle text on your Mac and does not use speech recognition or a cloud service.

## Work through a folder

- **Find a scene across videos.** Press **⇧⌘F**, choose a folder and start typing. Use **↑ / ↓** and **Return** to open the scene with the matching subtitles. The search reads embedded text tracks and matching subtitle files at the top level of the folder. You can type while the index builds. The first 500 hits appear in filename order. Refine the search to narrow the results.
- **Take notes.** Press **B** to bookmark a moment. **⇧⌘B** pauses the movie while you name bookmarks, edit notes or browse thumbnails. Save to make the notes searchable with **⌘F**. The Markdown export includes timestamps, names and notes.
- **Arrange the queue.** Open **⌘L**, clear the filename filter and drag a row or use **⌥↑ / ⌥↓**. The current video keeps playing. Use the save button or **File → Save Playlist As…** to write the new order to an M3U8 file. Reopen with **⌥⌘O** or drop the playlist on Ember. Opening the same playlist or folder resumes its last video.
- **Read ahead.** With Play Next or Repeat Queue selected, Ember prepares one upcoming local file near the end of playback. It discards the prepared file if probing reads more than 4 MiB and checks the file again at the transition. A changed file opens normally. The next decoder and sound output still start at the transition, so a brief gap is possible.

Playlists contain absolute paths. Check them before sharing. Ember also reads UTF-8 M3U and M3U8 lists with paths relative to the playlist. Missing files, streams and nested playlists are skipped. Folder dialogue search holds its index in memory while the search is open, up to 4,096 videos, 250,000 cues or 32 MiB of indexed data.

## Audio and precise timing

**Playback → Show Audio Waveform** displays audio peaks along the timeline. **Skip Silence** jumps over quiet gaps of at least one second between audible sections, leaving 180 ms after the sound stops and 240 ms before it starts again. It stays out of the way during scrubbing, search previews, line replays and active loops.

For subtitles that are consistently early or late, choose **Audio & Subtitles → Auto-Sync Subtitles**. Ember compares line starts with changes in the selected audio track. It checks a range of ±15 seconds, needs at least five distinct cues and leaves ambiguous matches alone. **Undo Auto-Sync** restores the previous delay. A single offset cannot fix timing that drifts over the movie.

These tools share an on-demand audio scan for videos up to eight hours long. Switching files, audio tracks or audio delay clears the scan and turns off the waveform and silence skipping.

**Audio & Subtitles → Audio Enhancements…** has a dialogue boost, automatic volume normalization and three EQ bands adjustable by ±12 dB. Changes apply to playback and carry across videos. **Reset** turns processing off. The default path bypasses the filters.

Hold **Option** as you release a timeline drag to pause at the displayed frame's start. Step with **,** and **.** to inspect adjacent pictures, even when a recording changes frame rate. **⇧⌘I** toggles the performance display, which samples the decoder, renderer counts and app memory once a second. The fps value is the source frame rate.

## Review and share

Press **⌘K** to search Ember’s commands. You can type words in any order or abbreviate them. Use **↑ / ↓** and **Return**, or click a result. **⌘,** opens the shortcut editor. Choose an action and press the new keys. Delete removes a binding and Esc cancels recording. The **Gestures & Jumps** tab sets click, double-click, pinch, scroll and jump distances. Turn double-click off to get an immediate single click.

- **Save a clip.** Press **⌘S** to save up to the last 30 seconds. For a custom range, press **I** at the start and **O** at the end, then **⌘E**. An In mark alone uses the current position as the end. The gold selection keeps playing normally. Press **L** to loop it or **X** to clear it. You can also export an existing loop.
- **Review dialogue.** Use **⌥← / ⌥→** to move between lines and **⌘Z** to return. **⌥L** loops a line. **⌘D** copies the current or just-finished line, including its translation when available. **⇧⌘D** copies the timestamped transcript from the loaded text subtitles, limited to a marked range if present. Both actions respect the two subtitle delays.
- **Capture frames.** Use **⌥⌘S** to save the displayed frame at source resolution or **G** for numbered PNGs. Choose a folder on the first press. Further presses skip existing names. **Review → Change Frame Folder** chooses another location. Opening a new video clears the folder choice. **⌥⌘E** saves a timestamped contact sheet with up to 12 frames from the selection or the entire video.
- **Crop embedded bars.** Press **C** on a bright, representative frame to detect matching black borders. Press it again to restore the original framing. The crop affects viewing only. PNGs keep the full picture and respect rotation.

Clip export uses macOS passthrough on compatible local MP4, MOV and M4V files. The output is a new MOV containing the original media, without player zoom, custom rotation, external captions or speed changes. **A clip can retain hidden tracks and compressed frames outside the visible range.** Use a dedicated redaction tool to remove sensitive material.

## Controls

| Action | Shortcut or gesture |
| --- | --- |
| Open playlist, save playlist | ⌥⌘O, ⌥⇧⌘S |
| Find dialogue in a folder, edit bookmark notes | ⇧⌘F, ⇧⌘B |
| Open video, open folder, close video | ⌘O, ⇧⌘O, ⌘W |
| Play or pause, momentary 2× | Click the video or tap Space, hold Space during playback |
| Jump 5, 10 or 60 seconds by default | ⇧← / ⇧→, ← / →, ⇧⌘← / ⇧⌘→ |
| Start over | 0 |
| Preview and fine scrub | Hover the timeline. Drag upward while scrubbing for smaller adjustments. ⌘Z undoes the last scrub. |
| Volume, mute | ↑ / ↓, M |
| Audio and subtitles, add subtitles | T, ⇧⌘S or drop an SRT, VTT, ASS or SSA file |
| Toggle subtitles, change size, move earlier or later | S, − / =, [ / ] in 100 ms steps |
| Previous or next frame | **,** / **.** |
| Pause on a frame | Hold Option as you release the timeline |
| Set loop start, set loop end, clear loop | Press L three times |
| Move a queue entry | ⌥↑ / ⌥↓ with the filename filter cleared |
| Bookmark, find, replay a line | B, ⌘F, R |
| Queue, previous or next video | ⌘L, ⌘[ / ⌘] |
| Previous or next chapter | ⌘← / ⌘→ |
| Slower or faster by 0.05×, normal speed | ⌘− / ⌘=, ⌘0 |
| Full screen, Picture in Picture, floating window | F, P, ⇧⌘M |
| Fit, fill, zoom up to 4× | Framing button, or pinch. Drag to pan while zoomed. |
| Zoom in, out, reset | ⇧⌘=, ⇧⌘−, ⇧⌘0 |
| Rotate clockwise | ⇧⌘R |
| Copy frame, video details, performance HUD | ⇧⌘C, ⌘I, ⇧⌘I |
| Private playback | ⇧⌘P or the eye button on the home screen |

Select a speed between 0.25× and 4× from the player controls. Open multiple files together to queue them. A folder opens its top-level videos in natural filename order. Same-name subtitle files load automatically. Find thumbnails show nearby keyframes, so the actual scene can differ slightly.

The window opens to match the video, including phone recordings with rotation metadata. Small videos stay compact. In Fit mode, dragging a window edge keeps the picture's proportions.

Move the pointer out of the window to hide the controls, even while paused. Move it back in to reveal them. During playback they also fade away when the pointer is idle. Click the video to show the controls and pause or resume. Double-click for full screen, or drag to move the window. The picture stays in place as the controls appear and disappear.

Under **View**, choose **Keep Controls Visible** to put the controls outside the picture in a standard window. Full screen and the floating window always use overlays. Choose **Show Milliseconds** for a finer time display. Time is relative to the movie. The display does not read camera timecode.

**Playback → When Video Ends** offers Play Next, Stop, Repeat Video and Repeat Queue. Opening a single movie queues just that file by default. An active A–B loop takes priority. An unsaved queue lasts for the session. The playback policy sticks across launches.

To add neighboring videos without reloading the current movie, use **⇧⌘L** or enable **File → Automatically Queue Nearby Videos**. Automatic queuing stays off in Private Playback. Press **⌘L** to filter the queue by filename. For example, `03 trip` finds `Trip-03.mov`. Arrow keys highlight results, and Return or a click opens one.

**Audio & Subtitles** lets you prefer a matching file over a saved track. The second track appears above the picture content in pale gold. It has independent 100 ms timing controls in its submenu. Swap places to change the primary language and search that transcript. Each track keeps its own delay when you swap. Two embedded tracks can be restored together. Ember does not remember the path of a manually added subtitle.

### Watching outside the window

- **P** uses the macOS Picture in Picture window. If macOS declines the request, Ember tries its own floating window. System PiP only receives the video layer. Use **⇧⌘M** for a floating window with Ember’s subtitles.
- **View → AirPlay** opens Apple’s local player and route picker for eligible MOV, MP4 and M4V files. Select a device there. **Return to Ember** brings the position and play state back. The sheet uses system-compatible tracks in the file. External subtitles, the second caption overlay, loops and custom framing stay in Ember. The system player can have different codec support and device-specific behavior. Opening an MKV in Ember does not make it playable over AirPlay.
- The tests cover actual system PiP start, pause, resume and stop on this Mac. AirPlay sheet tests cover local playback, rate, seek, cancellation and handoff. No physical receiver was tested.

## What is saved

Ember keeps up to 20 recent paths, the last video in up to 50 playlists or folders and up to 150 video records in local macOS preferences. Each record can hold a resume point, playback speed, audio and subtitle selections, subtitle timing and up to 250 bookmarks. Custom shortcuts, gesture and jump settings, automatic folder queuing, queue policy, time precision, control visibility and matching-subtitle preference are independent of file history. It skips resume during the first three seconds and the last 2.5 seconds. A search preview preserves the original resume point until you accept it.

Enable **Private Playback** before opening a video to skip Ember history reads and writes and hide Now Playing metadata. Private Playback also disables bookmark editing, playlist saving and automatic read-ahead. macOS and Finder manage their own histories. Clear Ember's saved records with **File → Open Recent → Clear History and Bookmarks**. Thumbnail caches live in memory.

## Benchmarks

### Ember 0.4.0 on an M2 MacBook Air

The release build reuses a file’s frame index during scrubbing and narrows complete subtitle matches as you type. We compared the final build with the earlier 0.4.0 development build on the same Mac.

| Operation | Earlier build | Release | Speedup |
| --- | ---: | ---: | ---: |
| Locate 48 frame timestamps in a two-hour 4K MP4 | 1,121 ms | 38.67 ms | **29.0×** |
| Locate 48 frame timestamps in a two-hour 4K MKV | 124.53 ms | 10.05 ms | **12.4×** |
| Refine a folder search eight times across 200,000 subtitle lines | 6.417 ms | 0.218 ms | **29.4×** |
| Run 19 mixed folder searches on the same index | 12.452 ms | 2.138 ms | **5.8×** |

Frame lookup ends before decoding and display. Search timing includes delivery of results and excludes indexing and drawing. Median launch times ranged from **232 to 237 ms** across the three test files, within 7 ms of the earlier build. These launch tests measure time to the first retrievable picture in an offscreen renderer. Audible playback can start later.

[Methods and audio results](benchmarks/0.4.0/performance.md) · [Operation timings](benchmarks/0.4.0/operations.csv) · [All 60 launches](benchmarks/0.4.0/performance-launch.csv) · [Next-file preparation](benchmarks/0.4.0/README.md#opening-the-next-file)

### Playback comparisons from Ember 0.2.0

The charts below use Ember **0.2.0** on an M2 MacBook Air. We have not repeated the cross-player energy and memory tests for 0.4.0.

Playing a 1080p H.264 video. Shorter bars indicate lower resource use.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="benchmarks/0.2.0/charts/summary-dark.svg">
  <img src="benchmarks/0.2.0/charts/summary-light.svg" alt="Bar charts for 1080p playback. CPU energy: Ember 7.2 mW, QuickTime 34.1, IINA 28.5, VLC 31.7. Player memory: Ember 35 MB, QuickTime 76, IINA 432, VLC 97." width="760">
</picture>

Across the files each player could open, Ember 0.2.0 used 74–79% less CPU energy than QuickTime on this Mac.

| Compared with | CPU energy | Player memory | App size |
| --- | ---: | ---: | ---: |
| QuickTime | **74–79% less** | **54–60% less** | 7% larger |
| IINA | **75–88% less** | **87–96% less** | **97% smaller** |
| VLC | **77–92% less** | **64–75% less** | **96% smaller** |

[How we measured](#how-we-measured) · [Full report](benchmarks/0.2.0/README.md) · [Every run](benchmarks/0.2.0/raw.csv)

Values are medians. Expand **Exact numbers** under a chart to see the results for each player.

### CPU energy

Player plus the macOS video decoder service, in milliwatts.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="benchmarks/0.2.0/charts/energy-dark.svg">
  <img src="benchmarks/0.2.0/charts/energy-light.svg" alt="Bar charts of CPU energy for four test files. Ember is lowest on every file." width="760">
</picture>

<details>
<summary>Exact numbers</summary>

| Test file | Ember | QuickTime | IINA | VLC |
| --- | ---: | ---: | ---: | ---: |
| 1080p H.264, MP4 | **7.2** | 34.1 (79% less) | 28.5 (75% less) | 31.7 (77% less) |
| 4K HEVC, MP4 | **10.2** | 38.8 (74% less) | 58.1 (82% less) | 56.8 (82% less) |
| 4K HEVC, MKV | **6.0** | Does not open | 49.0 (88% less) | 48.5 (88% less) |
| VP9, WebM | **5.2** | Does not open | 22.9 (77% less) | 68.8 (92% less) |

</details>

### Player memory

Megabytes, excluding the separate macOS decoder service.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="benchmarks/0.2.0/charts/memory-dark.svg">
  <img src="benchmarks/0.2.0/charts/memory-light.svg" alt="Bar charts of player memory for four test files. Ember is lowest on every file." width="760">
</picture>

<details>
<summary>Exact numbers</summary>

| Test file | Ember | QuickTime | IINA | VLC |
| --- | ---: | ---: | ---: | ---: |
| 1080p H.264, MP4 | **35.2** | 75.9 (54% less) | 431.9 (92% less) | 97.3 (64% less) |
| 4K HEVC, MP4 | **30.3** | 75.8 (60% less) | 764.0 (96% less) | 100.8 (70% less) |
| 4K HEVC, MKV | **30.4** | Does not open | 735.6 (96% less) | 98.2 (69% less) |
| VP9, WebM | **30.6** | Does not open | 235.8 (87% less) | 123.1 (75% less) |

</details>

### Player CPU time

Percent of one core.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="benchmarks/0.2.0/charts/cpu-dark.svg">
  <img src="benchmarks/0.2.0/charts/cpu-light.svg" alt="Bar charts of player CPU time for four test files. QuickTime is lowest on the two MP4 files and Ember is lowest on MKV and WebM." width="760">
</picture>

<details>
<summary>Exact numbers</summary>

| Test file | Ember | QuickTime | IINA | VLC |
| --- | ---: | ---: | ---: | ---: |
| 1080p H.264, MP4 | 2.34 | **0.95** | 13.01 (82% less) | 9.31 (75% less) |
| 4K HEVC, MP4 | 2.46 | **1.51** | 21.07 (88% less) | 11.84 (79% less) |
| 4K HEVC, MKV | **2.56** | Does not open | 22.12 (88% less) | 14.54 (82% less) |
| VP9, WebM | **2.42** | Does not open | 15.95 (85% less) | 32.28 (93% less) |

</details>

QuickTime wins on CPU time and still uses more energy. macOS ran 89–96% of its work on the fast, power-hungry performance cores. Nearly all of Ember's work ran on efficiency cores.

### App size

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="benchmarks/0.2.0/charts/size-dark.svg">
  <img src="benchmarks/0.2.0/charts/size-light.svg" alt="Bar chart of installed app size. QuickTime 5.6 MB, Ember 6.0, VLC 150.9, IINA 203.3." width="760">
</picture>

<details>
<summary>Exact numbers</summary>

| Ember | QuickTime | VLC | IINA |
| ---: | ---: | ---: | ---: |
| 5.98 MB | **5.59 MB** | 150.87 MB | 203.27 MB |

</details>

QuickTime relies on codecs that ship with macOS. The IINA copy is a universal build that also contains Intel code.

### How we measured

We ran each player on an 8 GB M2 MacBook Air with macOS 27.2.1, on battery, on 28 December 2026. The clips were generated 30 fps SDR test patterns. Ember dropped no frames in ten runs.

- This is a small sample, with two or three runs per player and file, on a Mac that was running other apps. The report lists the full ranges.
- Energy comes from macOS per-process CPU counters. It excludes the GPU, the display and shared system services, so these numbers do not translate directly into battery life.
- We measured IINA and VLC about 25 minutes before the final Ember and QuickTime runs.
- The report also covers FFWD. We left it out here because we could not confirm that it was playing during the test.

To repeat the test on your Mac, start with the [benchmark runner](tests/bench/players.py). [This script](tests/bench/charts.py) draws the charts from the raw results.

### How Ember reduces playback work

- H.264 and HEVC video that qualifies stays compressed until it reaches Apple's own renderer, so Ember does not keep a second set of decoded frames.
- Stereo sound at normal speed goes straight to Core Audio in buffers of up to 85 ms. Playback needs less CPU time, and the sound supplies the clock for the picture.
- Blood code works out when the next subtitle, loop point or saved position is due. With the controls hidden, the interface sleeps until then.

## How the code is organized

- `modules/ember` is the Blood application core. It declares the menus and player controls, consumes typed input values and UTF-8 events, and owns the queue, previews, replay, resume policy, seek history, loops, volume and speed. Blood also handles frame timestamp lookup, subtitle matching, silence detection, subtitle alignment and audio filters.
- `modules/captions` contains the Blood text parser, current-line lookup, search, replay logic, tests and microbenchmarks.
- `native/Bridge.m` links the compiled Blood static library into the application. The session runs on one worker. Input is coalesced where appropriate and old file callbacks are discarded.
- `native/App.m` and `native/Views.m` implement the AppKit window, menus, accessibility labels, macOS media commands, storage and input. `native/ReelMedia.m` and `native/EmberThumb.m` handle decoding, playback timing and previews.
- A single replaceable shared library packages the required parts of FFmpeg 8.1.4 and dav1d 1.6.0. The player uses VideoToolbox when available, plus AVFoundation renderers on a shared clock. Eligible stereo AAC passes to Core Media as compressed packets. For other sources the player mixes samples to stereo. FFmpeg only has the file protocol. AirPlay uses macOS services when requested. The app has no separate player process, browser runtime, analytics or account.
- `scripts/art.swift` draws the landscape and icon at build time. `tests/media/Film.mkv` is a short original film used by the tests. Its narration was generated with OpenAI Sound and mixed into the animation as mono AAC. Swift and the FFmpeg command-line program are build or test tools only.

## Build and test

Use an Apple silicon Mac with Xcode command line tools and Python 3. Build with the macOS 26 or newer SDK for native glass. The first build fetches the pinned Blood 0.0.25 compiler, any missing FFmpeg and dav1d archives and three build-only wheels for Meson, Ninja and pkgconf. Downloads are verified against SHA-256 digests. Build dependencies remain inside the project. Run from the project root.

```sh
./scripts/build.sh package
open dist/Ember.app
```

Packaging verifies the local ad hoc signature, unpacks the ZIP, checks the extracted app and creates a separate source ZIP including the unmodified FFmpeg and dav1d source archives. The release build has an ad hoc signature. It does not have a Developer ID signature or notarization. See `THIRD-PARTY-NOTICES.txt` and the licenses in the app resources.

For tests install Python 3 and a separate FFmpeg command-line tool with ffprobe, libx264, libvpx, libopus and Apple VideoToolbox encoding. Additional format and benchmark requirements are in their respective reports. Fixtures are generated in `build/fixtures`. The full run uses roughly 300 MB for generated media. The integration app uses an isolated preferences domain and muted playback.

```sh
./scripts/verify.sh
./scripts/verify.sh --full
./tests/bench/commands.sh
python3 tests/formats.py
./tests/verify-order.sh --all
./tests/verify-rates.sh
```

The regular run includes Blood checks, unit tests, macOS integration, a 4,000-file queue, shortcut changes, playlist round trips, next-file preparation, real PCM filtering, folder dialogue search, bookmark editing, waveform analysis, subtitle sync, variable-rate frame stepping, clip integrity, PNG capture, crop detection, invalid input, timeline previews and two-track 4K playback. The full run adds folder search and stereo output benchmarks, muted AirPlay sheet checks, forced decoder recovery at open and seek, complete pre-render audio comparisons, a long-timeline exercise, queue and transcript benchmarks and repeated fresh-process launches. For a quick rebuild, `./scripts/build.sh` produces the app alone.

The [0.4.0 performance pass](benchmarks/0.4.0/performance.md) measures frame lookup, folder search, stereo mixing and audio effects. The [0.4.0 timing report](benchmarks/0.4.0/README.md) covers launch times, next-file preparation and interaction latency. The [0.3.0 report](benchmarks/0.3.0/README.md) covers command search, queue filtering and transcript formatting.

To compare builds, keep the previous test bundle in a separate directory before rebuilding. The following example uses ten rounds per file and reverses both file and build order in alternating rounds.

```sh
python3 tests/launch.py --baseline build/previous/EmberTests.app --runs 10 \
    build/fixtures/FullHD.mp4 build/fixtures/paired.mkv build/fixtures/paired.mp4
```

## What the tests establish

- Window tests cover small 4:3 videos, phone rotation metadata, manual rotation, resizing, timeline previews, and returning from Find. Pointer tests check that controls fade while paused, stay hidden after a scrub ends outside the window, and return on re-entry or a click.
- The app test plays the test MKV, searches both dialogue matches, returns to the paused point and exercises replay with captions hidden. It opens queued H.264/AAC MP4 and MKV, loads a dropped subtitle file, changes audio, checks resume and privacy, plays VP9/Opus WebM, loops a segment and recovers from a missing file.
- The seek test uses two six-second 3840 × 2160 Main 10 HEVC files with the same encoded picture and audio. It samples a grid of 3,600 luma values from the displayed frame and matches it to a sequential software decode. The intended frame must win at all 25 paused destinations per container. Timing includes polling and frame comparison. The audio test verifies nonzero decoded samples from both selected streams before the muted output stage. The full run compares all stereo samples from the default tracks against a separate FFmpeg decode. The frame-copy test also converts a full-size image with Core Image without modifying the clipboard.
- The two-hour fixtures repeat an eight-second synthetic animation. Each file carries two AAC tracks, 12 chapters and 3,600 timed lines. The test starts at 42:18, searches near 1:59:56, cancels, undoes a scrub, reopens with the saved track and rate, and seeks near the end. This exercises long timelines without requiring a continuous two-hour viewing run.
- Launch timing starts immediately before creating a new test process and ends at its first retrievable frame from an offscreen renderer. The full verification run uses seven launches per file. The [0.4.0 paired comparison](benchmarks/0.4.0/README.md) uses three sets of eight per build and file. Both allow ordinary filesystem caching. Finder handoff, physical screen presentation and audible startup require separate measurement.
- The order test compares 115 paused targets per clip with a sequential software decode, checks the exact end and looks for reversed pictures at half speed. Run without options for H.264 and VP9. Use `--all` to include HEVC, VP8 and AV1, with libx265 and libaom-av1 available in the fixture generator. It specifically tests the optimized paths on Apple silicon with hardware VP9 available.
- The rate test checks clock advance, repeated seeks and decoder selection at 2× and 4×. It reports renderer frame drops separately. The six inputs include a video-only H.264 file from `tests/bench/everyday.sh`.
- To exercise the actual macOS PiP window locally, run `EMBER_TEST=1 EMBER_VISIBLE=1 EMBER_PIP_TEST=1 build/EmberTests.app/Contents/MacOS/Ember build/bench-clips/Everyday.mp4` after the order test. The sample is muted. This is separate from unattended verification.

## Known limits

These results cover specific files. Codec profiles, corrupt media, variable frame rates and unusual timestamps can behave differently. Frame stepping uses nearby presentation timestamps and falls back to estimated timing if the file lacks usable timestamps or exceeds the local read budget. Subtitles keep bold, italic, underline, strikethrough and color. Other styling is dropped. Image-only subtitles, full ASS rendering, arbitrary streaming URLs, Chromecast and DLNA are outside this build. System PiP does not include the AppKit subtitle overlay. AV1 playback on this M2 uses software. High-resolution software decoding can require substantially more CPU. Hardware AV1 playback on later Macs still needs a device test. Audio output fidelity, long-term sync, HDR tone mapping, accessibility coverage, battery life and memory over extended playback still need real-world validation. The Blood toolchain is pre-alpha and the app runs outside the Mac App Sandbox.

## License

Ember is open source under the [MIT License](LICENSE). The app also includes FFmpeg (LGPL 2.1 or later), dav1d (BSD 2-Clause) and Blood runtime code (MIT). Their terms are in [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).

## More

[Changelog](CHANGELOG.md) · [What people ask for in a video player](Player-demand.md) · [Early research](Mac-video-player-research.md) · [Third-party notices](THIRD-PARTY-NOTICES.txt)
