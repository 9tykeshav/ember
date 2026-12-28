# Ember 0.1.3 playback on Apple M2

28 December 2026 · 8 GB MacBook Air · macOS 27.2.1 · AC power

[Interactive results](compare.html) · [All playback runs](steady/results.csv) · [Raw counters](steady/samples.csv) · [Startup measurements](startup.csv) · [Format coverage](../formats/README.md)

CPU fell **41.5–50.2%** across the six files compared with Ember 0.1.1. For 1080p H.264 with B-frames, CPU fell from 7.12% to 3.55% of one core in MP4 and from 7.21% to 3.87% in MKV. The biggest memory reduction was in 4K playback, about 71% in both containers. Memory changed little at 720p and 1080p. The everyday MP4 footprint increased by 0.18 MB. Startup medians changed by less than 6 ms on each tested file.

The targets of **0.3% of one core** and **7 MB of physical memory** remain open. A separate [minimal AppKit window experiment](../0.1.2/window.csv) used 10.4–10.6 MB on this Mac before adding a player or media. This is useful context for the memory goal. It does not establish a universal minimum.

The locally signed arm64 app contains **6,913,407 bytes** on disk, including five shared media libraries, the original sample, icons and artwork. The Ember executable is 457,472 bytes. The installation ZIP is 3,812,011 bytes. The app calls macOS frameworks and may use system decoding services, which are excluded from its bundle size.

## Visible playback

Both versions played six local clips in two rounds. Each cell is the median across two fresh processes. CPU uses the mean over each 12-second interval and memory uses the median physical footprint within the interval. Changes use the unrounded readings. A negative change is a reduction. A few tenths of a point in these short tests may simply reflect run-to-run variation.

| Video | CPU 0.1.1 | CPU 0.1.3 | Change | MB 0.1.1 | MB 0.1.3 | Change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1080p MP4 H.264 with B-frames | 7.12% | 3.55% | -50.2% | 34.22 | 34.40 | +0.5% |
| 1080p MKV H.264 with B-frames | 7.21% | 3.87% | -46.3% | 34.16 | 33.40 | -2.2% |
| 720p WebM VP9 | 7.07% | 3.77% | -46.7% | 29.12 | 28.36 | -2.6% |
| 1080p MP4 H.264 without B-frames | 6.55% | 3.83% | -41.5% | 32.00 | 31.91 | -0.3% |
| 4K MP4 HEVC | 6.61% | 3.59% | -45.6% | 100.22 | 28.95 | -71.1% |
| 4K MKV HEVC | 7.05% | 4.01% | -43.0% | 99.27 | 28.76 | -71.0% |

The renderer reported **4,319 frames, 0 drops and 0 corrupt frames** during the 12 measured intervals for Ember 0.1.3. The previous version reported 0 drops. All 24 runs showed a visible window with controls hidden at both measurement endpoints. The playhead advanced approximately 12 seconds in each interval. The last retrieved image matched the encoded resolution. Renderer counts are asynchronous and may cross the time boundaries. They do not prove that every picture made it to the physical display.

### An additional pass on B-frames

The [first paired experiment](prototype/results.csv) exposed dropped frames in the second 1080p H.264 run. MP4 dropped five and MKV dropped six. An immediate [30-second check](recheck/results.csv) reproduced the problem on both. The original [samples](prototype/samples.csv) are preserved.

A diagnostic build tracked the gap between media callbacks, the time queued at the start of a refill and the renderer’s cumulative drop counter. At ten fills per second, about 280 ms of decode time was still queued before refilling. Doubling the frequency raised CPU and drops persisted. With B-frames, decode order and presentation order can differ. Ember now tells the renderer the earliest possible timestamp for a future picture after each batch. It checks that decode timestamps increase and that each presentation timestamp is at least its decode timestamp. A seek resets that promise. The clock still requests ten refills per second on these files.

The [diagnostic trials](diagnostic/experiments.csv) and [clock samples](diagnostic/clock.csv) are separate from the primary comparison. The 10 Hz and 20 Hz tests lasted 14 seconds. The timestamp hint (`power`) and the general decoder (`raw`) were each tested for 22 seconds. Each diagnostic used a single MKV run. Timing instrumentation ran on the three compressed paths. Individual diagnostics cannot establish a general speed difference.

| 1080p H.264 | Drops before, 30 s | Drops after, 30 s | CPU after | Median MB after |
| --- | ---: | ---: | ---: | ---: |
| MKV | 8 of 897 | 0 of 900 | 3.91% | 33.47 |
| MP4 | 7 of 900 | 0 of 900 | 3.68% | 36.64 |

The [two longer checks](sustained/results.csv) used the final test build without per-second diagnostics and muted nonzero audio. [Raw samples](sustained/samples.csv) are included. The release table uses two fresh paired rounds on the affected B-frame files after the change, including fresh baseline launches. The other four files retain both original rounds because they never enter the modified branch. The [startup comparison](startup.csv) was repeated on the final build.

### Why these files

- The two everyday 1080p files carry the same H.264 video with reordered pictures and two distinct tones encoded as stereo AAC. The timestamps in Matroska have a different precision. The tones provide actual audio content while output stays muted. These clips exercise the new B-frame path.
- The 720p WebM combines VP9 profile 0 with Opus. The extra 1080p MP4 has H.264 in presentation order. The 4K files contain matching Main 10 HEVC and AAC payloads. These four comparison clips have silent audio tracks. All six use a moving 30 fps pattern with a running time display. [File checksums](clips.sha256) identify these particular encodes.
- These synthetic clips exercise particular media paths. High-bitrate handheld footage, screen recordings with variable timing, battery use, actual output fidelity and long-term A/V sync need separate measurements. The 21-file compatibility suite uses different short, high-contrast markers and nonzero audio.

## First retrievable frame

Milliseconds from process creation to the first frame obtained from an offscreen renderer. Six fresh launches per clip and version with alternating order and ordinary file caching. All raw readings, including slower launches, are in [startup.csv](startup.csv). This excludes Finder dispatch and time from a decoded frame to display scanout.

| File | Median 0.1.1 | Median 0.1.3 | Range 0.1.3 |
| --- | ---: | ---: | ---: |
| 1080p MP4 H.264 with B-frames | 230.9 | 225.3 | 218.0–248.3 |
| 1080p MKV H.264 with B-frames | 227.9 | 225.8 | 213.9–258.0 |
| 720p WebM VP9 | 235.4 | 236.0 | 225.5–242.6 |
| 4K MP4 HEVC | 223.6 | 228.8 | 218.5–234.7 |

A preliminary verification run on a different 1080p fixture recorded one 1,267 ms launch and a 231 ms median. Launch time varies with system state. The table does not imply that every start is below 300 ms.

## Playback integrity

- Two 1080p H.264 clips and one 720p VP9 clip each delivered 166 distinct pictures in order at half speed with no reversals. All **345 of 345** paused seeks matched independently decoded reference pictures. Each file also passed 12 preview requests, replay and end-of-file checks. [Per-file observations](integrity.csv)
- Two 4K HEVC clips matched **50 of 50** paused targets. A forced fast-path rejection at open on MP4 and at seek on MKV matched another 50 targets after recovery. A separate comparison against FFmpeg CLI output for AAC checked 288,768 stereo frames in MP4 and 289,792 in MKV with zero maximum sample error before rendering.
- The native tests exercised pause, captions in two languages, separate subtitle offsets, language swap, chapter travel, queue repeat, private playback, search previews and resume. Two-hour fixtures with 3,600 cues and 12 chapters passed searches near the end, returning to the original point, reopening, track choice and EOF. These are targeted operations on two-hour files.
- The [format matrix](../formats/README.md) details MPEG-TS, MPEG-PS, Ogg Theora and three AV1 files, including codec warnings. Native PiP started, paused, resumed and stopped. The local AirPlay sheet returned the play position. No remote device was selected.

## Method

The same test-only hook ran in both arm64 size-optimized builds. The 0.1.1 archive had SHA-256 `a76fa61ae04f7fcae5d622fd3c7139b62128edcb8cf56e7d4faede9921854937`. The [patch](benchmark-hook.patch) adds the measurement hook and a way to request a visible window. An initial diagnostic placed windows behind other applications. All three reported occlusion and 12–18 dropped frames over 10 seconds. The paired experiment uses AppKit’s `orderFrontRegardless` in both test bundles so the playback window comes forward without taking keyboard focus. The covered diagnostic is excluded from the visible results. Background behavior needs separate testing.

The harness launches one file at 1× with isolated preferences and muted output. Test mode bypasses Now Playing registration and the display-sleep assertion. A four-second warm-up allows startup and auto-hide to finish. A separate sampler takes five readings per second. Within each set, the second round reverses both build and file order. Both versions use their standard window layout.

There were 1,440 retained readings. Each run’s CPU is the change in cumulative main-process user and kernel time divided by the elapsed interval between the first and last sample, multiplied by 100. A fully utilized core reads 100%. Physical memory uses macOS `ri_phys_footprint` in decimal MB. WindowServer, GPU power, other processes and system media services are outside these readings. A smaller process footprint can reflect work moving to a system service. This experiment does not measure battery life.

The [earlier five-player comparison](../README.md) includes QuickTime, IINA, VLC and FFWD. That experiment used an earlier version of Ember, a different launch method and separately generated clips. Its values belong to that experiment. The [0.1.2 report](../0.1.2/README.md) includes an additional one-minute run and a preview-and-seek scenario.

## Repeating the checks

Use the [build guide](../../README.md) on an Apple silicon Mac. Keep the comparison bundle in its own folder. The 0.1.1 source needs the measurement patch applied before its test build. A visible run brings up a series of muted playback windows. The hardware encoder can produce different bytes on a new run.

```sh
./scripts/verify.sh --full
./tests/bench/clips.sh
./tests/bench/everyday.sh
./tests/verify-order.sh
python3 tests/formats.py
python3 tests/bench/playback.py --visible --runs 2 --seconds 12 \
    --baseline build/previous/EmberTests.app --out build/repeat \
    build/bench-clips/{Everyday.mp4,Everyday.mkv,Bench-VP9.webm,Bench-HD.mp4,Bench-4K.mp4,Bench-4K.mkv}
python3 tests/bench/playback.py --visible --runs 1 --seconds 30 --out build/long-check \
    build/bench-clips/Everyday.{mkv,mp4}
python3 tests/launch.py --runs 6 --baseline build/previous/EmberTests.app \
    build/bench-clips/{Everyday.mp4,Everyday.mkv,Bench-VP9.webm,Bench-4K.mp4}
python3 tests/bench/summarize.py --samples benchmarks/0.1.3/steady/samples.csv
```

To measure only the current version, omit the two `--baseline` arguments and their paths. The last command recomputes the published resource figures from the counters without playing media.
