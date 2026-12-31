# Ember 0.4.0 performance pass

On this M2 Mac, Ember now finds 48 scattered frame positions in a two-hour 4K MP4 in about 39 ms. The earlier build took 1.12 seconds. The largest search gain came from typing more letters after the first selective match.

These are individual operations measured against the previous local 0.4.0 build. They cover different amounts of work. Playback speed, total CPU usage and battery life require separate measurements.

| Timed operation | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| Locate 48 frames in a two-hour 4K MP4 | 1,121 ms | 38.67 ms | 29.0× |
| Locate 48 frames in a two-hour 4K MKV | 124.53 ms | 10.05 ms | 12.4× |
| Refine a folder search eight times across 200,000 cues | 6.417 ms | 0.218 ms | 29.4× |
| Run a mixed sequence of 19 folder searches | 12.452 ms | 2.138 ms | 5.8× |
| Mix 512 stereo frames at 85% volume | 1,969 ns | 91 ns | 21.5× |
| Mix 4,096 stereo frames at 85% volume | 5,459 ns | 461 ns | 11.8× |
| Apply three-band EQ to one second of stereo audio | 324 µs | 174 µs | 1.86× |
| Apply EQ, dialogue boost and normalization together | 641 µs | 411 µs | 1.56× |

[Individual runs](operations.csv) were collected in alternating order on Apple M2, macOS 27.2.1, with Blood 0.0.25. The table uses the median on each side. Background tasks and normal filesystem caching were present.

## What changed

- **Frame timing.** The independent reader keeps the MP4 or Matroska index open for a burst of requests. It releases the reader after one second of inactivity. A 32 KiB timestamp window still serves nearby steps. The [test](../../tests/FrameTimesTest.m) starts a fresh reader for each file and times the 48 lookups through callback delivery. It interleaves adjacent steps and times those separately. All six pairs returned the same checksums. A separate unpaired check on the final build took 77 ms for MP4 and 43 ms for MKV, with the same checksums. The first three pairs preceded a guard for empty windows, which these clips never reach. Video decoding and screen presentation are outside these numbers.
- **Folder search.** Blood now uses binary search to locate distant hits. When a query grows, Ember rechecks complete prior results and includes newly added subtitle pages. It rescans when earlier matches were truncated. The [search test](../../tests/bench/folder-dialogue.m) uses 100 synthetic subtitle files with 2,000 lines each. It measures three pairs of 17-sample medians from query submission to the main-thread callback. The eight refinements from “li” to “lighthouse” form part of the 19-query sequence. Index construction and table drawing are excluded.
- **Stereo output.** The [callback test](../../tests/bench/render.m) pulls interleaved samples from the same ring buffer used by Core Audio. It exercises the native renderer in memory, without opening a device. Three pairs of 21-sample medians cover 2,048 callbacks per sample. A separate byte comparison checks 10,752 combinations of fade, wraparound, underrun and closed-output behavior.
- **Effects.** The Blood stereo filter now handles left and right channels together. The [effects benchmark](../../tests/bench/enhance.c) processes one second of 48 kHz audio in packets of up to 1,024 frames. The table uses eight pairs of 31-sample medians. Output and filter state matched the prior implementation byte for byte.

## Slow audio initialization

On a new video, Ember can show the first decodable sync picture while macOS connects the audio device. This path becomes eligible after 150 ms. It skips resume positions and preserves the original packets for synchronized playback. A [regression test](../../tests/EngineTest.m) blocks audio setup until the renderer returns a picture and verifies that playback advances when the block is released. This improves visual feedback during a delay. Sound still waits for the device.

## Fresh process launches

The [60 launches](performance-launch.csv) used ten rounds per file and build, alternating both orders. The [timing harness](../../tests/launch.py) measures process creation through the first retrievable picture in the offscreen renderer. This includes application initialization and excludes Finder, physical display and audible output. A displayed first picture can precede synchronized playback. Cold launches can take much longer.

| Clip | Build 10 median | Build 11 median | Build 10 worst | Build 11 worst |
| --- | ---: | ---: | ---: | ---: |
| 1080p AVC MP4 | 237.8 ms | 232.7 ms | 333.0 ms | 414.9 ms |
| 4K HEVC MKV | 237.2 ms | 236.5 ms | 366.7 ms | 391.1 ms |
| 4K HEVC MP4 | 239.0 ms | 232.1 ms | 332.1 ms | 327.5 ms |

The medians moved by less than 7 ms, and two worst cases increased. This sample gives little evidence of faster typical launches. An earlier integration run also timed out before the playback clock advanced. Its immediate retry and a complete rerun passed with the original limits.

## Reproduce the current build

Use the [test dependencies](../../README.md#build-and-test) and run from the repository root. The full suite creates the fixtures and includes the stereo output and folder search benchmarks.

```sh
./scripts/verify.sh --full
./tests/bench/frame-times.sh
clang -O2 -Ibuild -Wl,-dead_strip tests/bench/enhance.c build/libember.a -o build/bench-enhance
build/bench-enhance
```

For the launch comparison, retain the earlier test app at `build/previous/EmberTests.app` and run the following command.

```sh
python3 tests/launch.py --baseline build/previous/EmberTests.app --runs 10 \
    build/fixtures/FullHD.mp4 build/fixtures/paired.mkv build/fixtures/paired.mp4
```
