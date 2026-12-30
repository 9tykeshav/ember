# Ember 0.3.0 interaction timings

Measured on an Apple M2 running macOS 27.2.1 with Blood 0.0.25. These timings cover specific operations in Ember. Playback, display latency and other players are outside their scope.

## Commands and dialogue

We alternated a local 0.3.0 prototype and the optimized implementation three times on the same Mac. Each cell lists three run medians, in order. The speedup uses the middle value on each side. The prototype predates the optimization pass and was never released.

| Operation | Prototype | 0.3.0 | Speedup |
|---|---|---|---|
| 14 warm searches across 81 command titles, µs | 762.088, 776.658, 764.616 | 84.965, 73.052, 72.284 | 10.5× |
| Look up one shortcut, ns | 960.6, 976.6, 977.3 | 460.2, 412.6, 400.3 | 2.4× |
| Format 3,600 bilingual subtitle pairs, µs | 259.751, 259.555, 257.546 | 106.369, 104.506, 104.785 | 2.5× |

The [command benchmark](../../tests/bench/commands.m) uses the release optimization level (`-Oz`). Each run has 17 samples of 80 search sequences and 10,000 shortcut lookups. Searches include matching, ranking and building the result array. The palette is already open. The harness excludes window creation and drawing. The ordered titles matched across both implementations for all 14 queries in both the command list and the shortcut editor.

The [transcript benchmark](../../modules/ember/dialogue.blood) merges two hours of synthetic cues with a 120 ms offset on the second track. It includes timestamps and building the output string. Parsing subtitles and writing to the clipboard happen outside the timed section.

## Queue search

The [Blood benchmark](../../modules/ember/queue_search.blood) took **0.260 ms** for a full sequence of 12 queries on 4,000 synthetic filenames, including building the index. Scanning every name afresh on each query took **4.030 ms**. A test checks that both methods return identical row IDs in the same order.

The [app integration test](../../tests/ReviewTest.inc) separately measured **0.722 ms median per query** and **1.088 ms worst** across 12 queries in a 4,000-file queue. It times the worker event through the AppKit table reload. Actual display refresh and filesystem enumeration are excluded.

## Repeat the release measurements

From the repository root on an Apple silicon Mac, run the following commands. The first builds the pinned Blood library. The Blood benchmarks use `-O3` and 15 samples.

```sh
./tests/bench/commands.sh
.tools/blood/blood bench -k dialogue_transcript --samples 15 --warmup-ms 50 --min-ms 100
.tools/blood/blood bench -k queue --samples 15 --warmup-ms 50 --min-ms 100
```

Run `./scripts/verify.sh` for the app integration timing. The [test requirements](../../README.md#build-and-test) include a separate FFmpeg installation for fixture generation.
