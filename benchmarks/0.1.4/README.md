# Ember 0.1.4 playback on Apple M2

28 December 2026 · MacBook Air · 8 GB · macOS 27.2.1 · on battery

[Interactive comparison](compare.html) · [Every run](steady/results.csv) · [Raw samples](steady/samples.csv) · [Recalculate the results](audit.py) · [Blood and decoder measurements](kernels/README.md)

The biggest playback gains were in HEVC with B-frames. **4K MP4 used 3.29% of a core and 27.35 MB**, down from 6.47% and 66.55 MB. Both builds delivered all 720 frames across two measured windows. **1080p HEVC MKV used 52% less CPU and 28% less memory.** On common 1080p H.264 with stereo audio, the CPU reduction was 13% in MP4 and 3.6% in MKV. Those smaller changes need longer trials across more machines.

**The app fits under 7 MB on disk.** The signed arm64 bundle contains 6,454,721 bytes, down 458,686 bytes (6.6%) from 6,913,407. That includes a 459,584-byte executable, a 4,848,768-byte shared media library, the sample movie, artwork and notices. The downloadable app ZIP contains 3,643,180 bytes. These are file lengths before filesystem allocation rounding.

**Both playback targets remain open.** The 4K clip still used substantially more than 0.3% of a core and 7 MB of physical footprint here. A separate [plain AppKit window experiment](../0.1.2/window.csv) used 10.4–10.6 MB before adding media or the Blood player. That observation applies to one window configuration on this Mac.

## Playback

Values run from **0.1.3 → 0.1.4** throughout. CPU is the percentage of a single core. MB is decimal physical footprint. Each entry is the median of two windows. The frame and drop columns sum both windows for each build. Renderer frame counts include dropped frames. Percent changes use the values in the CSV files before rounding for display.

| File | CPU % | Change | MB | Change | Frames | Drops |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Everyday.mp4 | 3.54 → 3.08 | -13.0% | 28.07 → 27.49 | -2.0% | 717 → 720 | 1 → 1 |
| Everyday.mkv | 2.81 → 2.71 | -3.6% | 28.77 → 27.46 | -4.6% | 723 → 714 | 1 → 2 |
| Silent.mp4 | 2.12 → 2.17 | +2.2% | 29.85 → 25.46 | -14.7% | 720 → 720 | 0 → 0 |
| Closed10.mkv | 6.27 → 3.01 | -52.0% | 37.11 → 26.65 | -28.2% | 720 → 720 | 0 → 0 |
| Cinema10.mp4 | 6.47 → 3.29 | -49.2% | 66.55 → 27.35 | -58.9% | 720 → 720 | 0 → 0 |
| Bench-VP9.webm | 3.71 → 3.35 | -9.7% | 26.51 → 27.37 | +3.3% | 720 → 720 | 1 → 0 |
| AV1-8.webm | 21.08 → 18.23 | -13.5% | 56.35 → 48.06 | -14.7% | 575 → 578 | 0 → 0 |
| AV1-10.mkv | 28.56 → 18.11 | -36.6% | 77.08 → 68.02 | -11.8% | 576 → 575 | 0 → 0 |

The two builds each reported three drops and zero corrupt frames across 16 windows. Ember 0.1.4 dropped one frame in MP4 and two in MKV on the everyday files. The VP9 footprint rose by 0.86 MB. Video-only playback saved about 4.4 MB, but the CPU difference changed sign between rounds. Software 10-bit AV1 improved in both orders while varying substantially between runs. The older build used 24.36% and 32.76% of one core. The newer build used 13.71% and 22.51%.

- **Everyday.mp4 and Everyday.mkv** carry the same 1080p H.264 High Profile B-frames and 48 kHz stereo AAC tones. Silent.mp4 removes the audio track. Blood reads eligible sequence headers before opening the expensive general probe. It schedules packet refills from the measured runway on both tracks. Compatible AAC goes to the system in groups of up to 24 packets. Video-only playback skips audio renderer setup.
- **Closed10.mkv and Cinema10.mp4** are reordered HEVC Main 10 at 1080p with closed GOPs and 4K with open GOPs. Both include stereo AAC tones. Supported streams can keep compressed video packets through to the macOS renderer. Some of the memory and CPU work can therefore occur in separate system processes.
- **Bench-VP9.webm** uses 720p VP9 with silent Opus. **AV1-8.webm and AV1-10.mkv** use 720p software AV1 at 24 fps with stereo Opus tones. The six other clips in the first table run at 30 fps. The AV1 encodes have different picture content from the timestamped H.264 clips. Compare builds within a row.
- Blood chooses worker counts and uses SIMD to preserve 10-bit 4:2:0 output. The previous software route reduced 10-bit output to 8-bit. At equal 10-bit precision the [packing operation](kernels/README.md) ran 4.27–4.94× as fast as swscale by thread CPU time across three resolutions, with exact agreement on 67,737,600 values. That ratio only applies to packing. Decoding, scaling for the screen, audio and display are separate work.

### Controls kept visible

This separate pair uses a two-hour, 24 fps 4K HEVC timeline with two mono AAC tracks, 3,600 cues and 12 chapters. Its eight-second animation repeats and is relatively easy to decode. The natural transport update rate is much slower on a long timeline. Blood defers progress updates until a visible pixel or time label needs to change while respecting subtitle and loop boundaries.

| File | CPU % | Change | MB | Change | Frames | Drops |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Long.mkv | 4.21 → 3.45 | -18.1% | 28.62 → 28.83 | +0.7% | 574 → 565 | 0 → 0 |

[Per-window results](pinned/results.csv) · [Raw counters](pinned/samples.csv). CPU fell 18.1% with the controls pinned. Footprint rose 0.21 MB. The controls were visible in both snapshots of each window. This pair measures two builds on the same long file. Comparing this directly with Cinema10.mp4 would mix changes in content, picture ordering, frame rate and audio with the cost of controls.

## First frame

The [96 launches](startup.csv) measure time in milliseconds from before process creation to the first retrievable frame. Each build ran six times for each file. Both file and build order reverse each round. Filesystem caches remain in their usual state. Finder, physical screen presentation and the start of audible output are outside the measurement.

| File | Median ms | Change | Slowest ms |
| --- | ---: | ---: | ---: |
| Everyday.mp4 | 266.9 → 261.9 | -1.9% | 2273.0 → 307.2 |
| Everyday.mkv | 275.8 → 254.1 | -7.9% | 1368.6 → 434.9 |
| Silent.mp4 | 305.8 → 278.4 | -8.9% | 664.1 → 384.2 |
| Closed10.mkv | 255.7 → 249.6 | -2.4% | 315.4 → 288.2 |
| Cinema10.mp4 | 370.3 → 323.0 | -12.8% | 390.9 → 414.6 |
| Bench-VP9.webm | 271.6 → 275.4 | +1.4% | 326.7 → 365.9 |
| AV1-8.webm | 288.1 → 260.9 | -9.4% | 355.0 → 340.6 |
| AV1-10.mkv | 269.4 → 262.2 | -2.7% | 286.5 → 455.1 |

The 4K median improved about 47 ms, while its slowest launch took longer. The VP9 median rose by about 4 ms. The first baseline launch of Everyday.mp4 took 2.27 seconds and is included. With only six launches, the maxima are observations rather than estimates of tail latency.

## Timeline previews and Find

The [preview test](previews.csv) ran four alternating pairs per clip in fresh standalone processes. Each reader requested twelve 160 × 90 previews from 0.25 to 5.75 seconds, including reader initialization, decoder startup and cache hits. CPU is process time across all twelve requests. MB is the median of process high-water readings sampled after each request, including the harness. Transient peaks between samples can be missed.

| File | First ms | All 12 ms | CPU ms | Sampled peak MB |
| --- | ---: | ---: | ---: | ---: |
| Everyday.mp4 | 10.1 → 6.1 | 20.0 → 16.4 | 20.2 → 16.6 | 15.3 → 13.5 |
| Everyday.mkv | 10.2 → 6.9 | 20.3 → 16.8 | 20.2 → 16.4 | 15.0 → 13.9 |
| Closed10.mkv | 7.8 → 8.8 | 22.6 → 23.6 | 22.9 → 23.2 | 15.9 → 15.7 |
| Cinema10.mp4 | 22.6 → 113.4 | 100.0 → 126.1 | 99.3 → 15.2 | 166.3 → 11.7 |
| Bench-VP9.webm | 9.9 → 8.8 | 17.3 → 16.0 | 16.7 → 16.3 | 8.5 → 8.4 |

The first 1080p H.264 previews arrived sooner in both containers. **4K has a tradeoff.** Allowing hardware keyframe decoding cut the standalone reader’s sampled peak from about 166 MB to 12 MB and CPU time from 99 to 15 ms. The first thumbnail took 113 ms instead of 23 ms with a fresh hardware session, and the whole burst also took longer. In a different test with the movie already open, the twelve 4K requests took 31.4 ms for MP4 and 37.7 ms for MKV. Those individual timings do not establish an in-app speedup. Every paired read returned the same number of distinct cached images. The largest mean absolute RGB difference on any corresponding thumbnail was 9.074 levels out of 255. Color conversion and scaling differ across paths. The [order log](verification/order.log) also measures previews while a movie reader is open.

The [Find runs](transcripts.csv) use four processes per build. Each process tests MKV followed by MP4. The first timer includes opening the file, starting and pausing playback, switching tracks, setting 1.25×, seeking to 42:18 and getting all 3,612 results. The second measures filtering to a single matching line near the end. Polling roughly every 10 ms limits the precision of the second measurement.

| File | Open through results ms | Filter ms |
| --- | ---: | ---: |
| Long.mkv | 594.0 → 608.0 | 8.1 → 12.0 |
| Long.mp4 | 633.5 → 617.5 | 9.1 → 9.4 |

End-to-end Find setup showed no consistent speedup. Its median rose by 14 ms in MKV and fell by 16 ms in MP4, with much wider variation across processes. Blood processes embedded text in batches and AppKit creates strings for visible rows on demand. The [subtitle parsing tests](kernels/README.md) isolate 3,600-cue text parsing at a different compiler optimization level. The app measurements include file access and UI work. The scripted sequence also checks preview cancellation, resume protection, undo, reopen and end of file.

## Correctness and limits

- [All 21 format combinations](formats.csv) passed the [picture, seek and pre-mute audio tests](../formats/README.md). The [software conversion check](verification/pixel-checks.csv) includes 17,625,600 matching luma and chroma values from 10-bit AV1, of which 6,193,068 had nonzero low bits. Hardware output, HDR appearance, physical speaker output and arbitrary media remain outside those checks.
- [1,610 of 1,610 paused targets](verification/seeks.csv) matched a sequential decode across 14 clips. The separate exact-end tests passed on all 14. Half-speed playback produced 2,323 distinct observed pictures with zero reversals. The [log](verification/order.log) includes 168 timeline preview requests and 7,386 packet comparisons against full stream analysis, including audio that starts before or after video.
- [Fast playback](rates.csv) held the requested clock rates on six files, with matching repeat seeks and zero corrupt frames. The renderer counted **1 drop out of 646 frames at 2×** and **579 out of 1,298 at 4×**. The latter asks for 96 or 120 frames per second, with about 60 retained per second in this setup. Smooth presentation of every source frame at 4× remains unverified.
- [Integration tests](verification/integration.log) include 36 passing Blood tests, the sample movie, dual subtitles, resume, search, AirPlay sheet handoff, forced decoder fallback and audio comparisons. A 7.125-second test with a two-second video hold checked 342,000 stereo sample frames including the partial final AAC packet. All 143 audio availability checks during the hold passed. Forced first-packet rejection during read-ahead produced an exact match across 288,000 stereo sample frames. This exercise does not measure long-term hardware A/V sync.

## How to read the numbers

Each playback window used a fresh development process and fresh preferences. It opened a path directly, muted audio and requested a nonactivating window behind other applications. A foreground attempt encountered an obstructed window and stopped before a comparison. The data above all use the same background configuration. For files with sound, the app keeps audio processing active while muted. The main comparison takes readings every 200 ms during a 12-second window after a four-second warm-up. Each window requires an advancing playhead and a retrievable final picture of the expected size. The visibility column reports macOS occlusion flags at the two endpoints. macOS flagged both endpoints as visible in every standard run, which does not establish continuous foreground visibility.

The separate sampler uses cumulative user and system CPU time reported by macOS for that process, converted from Mach ticks and divided by elapsed time. Memory is the median of the sampled physical footprint. Neither metric covers WindowServer, shared media services, GPU work or total energy. Normal background activity, thermal state and CPU scheduling can move these short runs considerably. Each build ran first and second on each file. Two pairs are insufficient to establish small gains. The [earlier five-player comparison](../README.md) tested 0.1.1 on AC power with a different launch method.

The 0.1.3 test build received only the [pointer isolation and pinning hooks](baseline.patch). The performance campaign used a 0.1.4 test build before the [last AAC error-recovery change](recovery.patch), which preserves a rejected first packet during read-ahead. Normal AAC submission follows the same path. The verification log covers the final source, including a forced first-packet rejection during read-ahead. The [two 30-second H.264 windows](sustained/results.csv) and [16-second 4K window](cinema/results.csv) below used the final test build. These additional runs have no 0.1.3 counterpart.

| File | CPU % | MB | Playhead advance | Frames | Drops |
| --- | ---: | ---: | ---: | ---: | ---: |
| Everyday.mp4 | 2.436 | 27.215 | 30.0499 s | 900 | 0 |
| Everyday.mkv | 3.192 | 29.066 | 30.0 s | 900 | 0 |
| Cinema10.mp4 | 3.705 | 28.395 | 15.944 s | 480 | 0 |

[H.264 counters](sustained/samples.csv) · [4K counters](cinema/samples.csv). All three checks require the full playhead advance, the expected picture size and zero corrupt frames. Renderer drops are reported separately.

## Reproduce

Run `python3 benchmarks/0.1.4/audit.py` from the project root to check archived measurements with the Python standard library. To collect new data, use the project build instructions in the source archive and a full FFmpeg CLI with drawtext, libx264, libx265, libaom, libvpx, libopus and VideoToolbox. The [SHA-256 values](clips.sha256) identify the exact files. Regeneration can vary by encoder build.

```bash
./scripts/verify.sh --full
python3 tests/formats.py
./tests/bench/clips.sh
./tests/bench/everyday.sh
./tests/verify-order.sh --all
./tests/verify-rates.sh
```

For paired tests, build 0.1.3 separately after applying `baseline.patch` with `patch -p1` in that tree. Keep its release bundle in `dist` and its test bundle in `build`. Set `OLD` to the source root of that copy. Use the following commands from the 0.1.4 source root with Bash. These commands keep the final error handler. For the exact earlier timing variant, reverse the recovery patch in a disposable 0.1.4 source copy before building its test app.

```bash
dest=build/recheck
oldapp="$OLD/build/EmberTests.app"
mkdir -p "$dest"
clips=(build/bench-clips/{Everyday.mp4,Everyday.mkv,Bench-VP9.webm,Closed10.mkv,Cinema10.mp4,AV1-8.webm,AV1-10.mkv,Silent.mp4})
python3 tests/bench/playback.py --baseline "$oldapp" --seconds 12 --runs 2 --out "$dest/steady" "${clips[@]}"
python3 tests/bench/playback.py --baseline "$oldapp" --seconds 12 --runs 2 --pinned --out "$dest/pinned" build/fixtures/Long.mkv
python3 tests/bench/playback.py --seconds 30 --runs 1 --out "$dest/sustained" build/bench-clips/Everyday.{mp4,mkv}
python3 tests/bench/playback.py --seconds 16 --runs 1 --out "$dest/cinema" build/bench-clips/Cinema10.mp4
python3 tests/launch.py --baseline "$oldapp" --runs 6 "${clips[@]}"
python3 tests/bench/previews.py --baseline "$OLD" --runs 4 --out "$dest/previews.csv" \
  build/bench-clips/{Everyday.mp4,Everyday.mkv,Closed10.mkv,Cinema10.mp4,Bench-VP9.webm}
python3 tests/bench/transcripts.py --baseline "$oldapp" --runs 4 --out "$dest/transcripts.csv"
```
