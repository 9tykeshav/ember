# Everyday video compatibility

Apple M2 · 8 GB · macOS 27.2.1 · 28 December 2026

**All 21 combinations passed in [0.1.3](results.csv) and again in [0.1.4](../0.1.4/formats.csv).** The [0.1.4 report](../0.1.4/README.md) adds 10-bit precision and reference seek checks. The library sizes below describe 0.1.3.

The [individual results](results.csv) record local playback checks using the native Ember media engine and FFmpeg 8.1.4 libraries built with MPEG video stream detection, Theora and dav1d 1.6.0 enabled. These tests cover specific files, with an independent process and a muted offscreen window per clip. They exclude the file chooser, UI, audible output, color accuracy, frame-perfect seeking, sustained performance and drift.

| Source | Video | Audio |
| --- | --- | --- |
| 1080p MP4, MOV, MKV and TS | H.264 with reordered pictures | AAC, AC-3, six-channel E-AC-3 or FLAC |
| 720p M4V and portrait MP4 | H.264 and HEVC | AAC at 44.1 or 48 kHz |
| 720p and 360p WebM | VP9 and VP8 | Opus and Vorbis |
| 180p WebM, 360p MKV, 720p MP4 | 8-bit AV1 in WebM and MP4, 10-bit AV1 in MKV | Opus or AAC |
| 480p AVI, 360p MOV | MPEG-4 Part 2, Motion JPEG or ProRes Proxy | MP3, 16-bit or 24-bit PCM |
| 576p MPEG program stream | MPEG-2 | MP2 |
| WMV, FLV, 3GP and Ogg | WMV2, Sorenson Spark, H.263 and Theora | WMA2, MP3, AAC and Vorbis |

The AV1 WebM clip failed to open in the earlier build on this M2. The bundled dav1d decoder now handles all three AV1 clips in software here. A separate diagnostic forced an AV1 hardware attempt on the WebM file. VideoToolbox rejected the first packet and the player retried it with dav1d. The playback checks passed after the retry. This machine cannot verify successful hardware AV1 playback.

The five signed media libraries grew from 5,249,808 to 5,308,720 bytes (+58,912 bytes) after statically including dav1d in libavcodec and building the libraries with `-Oz`. These totals count each library once and exclude the app executable, licenses and assets.

The transport-stream parser emitted H.264 parameter-set warnings during the test, and the program-stream audio decoder reported missing MP2 headers. The Motion JPEG conversion also warned about its full-range pixel format. The marker and sample checks below passed on these fixtures. They cannot rule out a brief glitch, late audio or a color-range problem.

## What a pass means

Each generated clip has a moving pattern, a timed brightness marker and a quiet test tone. The 1080p picture stream is shared across six cases and includes 57 B-frames among 80 frames. The test reads displayed pixels from the renderer, converts them to a small linear buffer and measures a point inside the marker. It requires all of the following.

1. The opening picture contains the black marker.
2. At normal speed the playhead passes 1.04 s and the marker changes to middle gray.
3. A paused forward seek to 2.44 s produces white. A paused backward seek to 0.36 s produces dark gray. The player reports each target within 80 ms and the marker occupies a small time range around it.
4. After resuming, the picture advances to middle gray again. The test must observe finite, nonzero stereo output from the decoder before muting, both during the initial segment and after seeking back. The second audio check runs as the playback clock crosses 0.73 s, about 370 ms after the backward seek. It does not check continuous delivery, speaker output or individual surround channels.

In the CSV the four Y columns are measured luma values. Both PCM columns are boolean. A failure names the stage that stopped the test. A missing picture is recorded as -1. The reorder depth comes from ffprobe's `has_b_frames` stream field and is distinct from the count of B-frames in a file.

## Repeat locally

Build Ember first to prepare the media libraries. Run from the source root with Python 3, Xcode command line tools, ffprobe and a full FFmpeg installation. The generator here used FFmpeg 8.0.1 with VideoToolbox, libx264, libvpx, libopus, libvorbis, libmp3lame, libtheora and libaom.

```sh
python3 tests/formats.py
```

The script writes `build/formats/results.csv` and per-file diagnostics. Pass `--keep` to retain generated files for inspection. The script exits with an error if any case fails.
