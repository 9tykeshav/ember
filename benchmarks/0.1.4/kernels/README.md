# Ember 0.1.4 component measurements

Apple M2 · 8 GB · macOS 27.2.1 · Blood 0.0.25 · FFmpeg 8.1.4 · dav1d 1.6.0

These tests isolate three operations. Playback also includes input, decoding, audio, scheduling and presentation. The ratios below apply only to the stated operation.

## Packing 10-bit pictures

Median thread CPU time in microseconds per picture. Both paths converted planar 10-bit 4:2:0 to P010 at the original resolution. Ember 0.1.3 reduced these software frames to 8-bit, so this compares two implementations of the **new** output format.

| Decoded input | swscale | Blood | Speedup |
| --- | ---: | ---: | ---: |
| AV1 · 1280 × 720 | 466.93 | 94.44 | 4.94× |
| HEVC · 1920 × 1080 | 1,083.98 | 252.11 | 4.30× |
| HEVC · 3840 × 2160 | 4,174.89 | 978.60 | 4.27× |

The [timed run](p010.csv) used the release Blood build with `--opt z`. Each method had one warm-up round and 16 measured rounds in alternating order. A round packed four previously decoded pictures 12 times each into reusable buffers. This excludes decoding, allocation and display. HEVC used software decoding to supply larger test frames. Hardware-decoded frames already have a display surface and bypass this operation.

A [separate check](verify-p010.csv) filled each destination with an invalid pattern before packing. Both methods matched all **67,737,600** source samples in the 12 pictures, including 46,061,348 with nonzero low two bits. The check compares every visible luma and chroma word against the source value shifted left six bits. It does not test color management on the display.

## Subtitle parsing

Median milliseconds per synthetic two-hour file, with 3,600 cues checked each iteration. The [before](captions-before.txt) and [after](captions-after.txt) logs show nanoseconds, p95 and benchmark-process peak RSS. Blood bench used `-O3` and generated input outside the timed loop. The app uses size optimization, and loading embedded tracks also requires demuxing.

| Format | 0.1.3 parser | 0.1.4 parser | Speedup |
| --- | ---: | ---: | ---: |
| SRT | 2.263 | 0.465 | 4.86× |
| WebVTT | 1.924 | 0.443 | 4.34× |
| ASS | 1.473 | 0.456 | 3.23× |
| Styled ASS | 3.621 | 0.675 | 5.37× |

## AV1 decoder settings

[Six alternating pairs](cpu-dav.csv) per clip used one worker and 456 pictures per fresh process. Only dav1d changed from `-Oz` to `-O2 -mcpu=apple-m1`. The table gives the median of each process’s mean CPU milliseconds per picture, recorded as `frame_cpu`. The timed loop includes packet reads, decoding, a sparse luma checksum and footprint sampling. Opening is timed separately. No audio or display ran. The checksums matched within each clip.

| 720p input | Size build · normal | Tuned build · variant | CPU time saved |
| --- | ---: | ---: | ---: |
| AV1 · 8-bit | 1.6415 | 1.5920 | 3.02% |
| AV1 · 10-bit | 2.0185 | 1.9415 | 3.81% |

## Reproduce from the 0.1.4 source tree

Run from the project root with the app build and test prerequisites. The pixel script creates the synthetic clips, builds the media library and compiles the Blood core. The [input checksums](inputs.sha256) identify the original encodes. Local FFmpeg versions can generate different files. The decoder script builds a temporary second copy of the media library.

```sh
./tests/bench/pixels.sh
./benchmarks/0.1.4/kernels/check-p010.sh
./benchmarks/0.1.4/kernels/parser.sh
./benchmarks/0.1.4/kernels/decoder.sh
```

The parser script uses the [earlier parser](parser-0.1.3.blood.txt) alongside the current benchmark inputs in temporary directories. The [precision patch](verify-p010.patch) applies to a temporary copy of the timing harness. The [decoder harness](decoder.c) reports CPU and elapsed times in milliseconds, with peak sampled physical footprint in decimal MB.
