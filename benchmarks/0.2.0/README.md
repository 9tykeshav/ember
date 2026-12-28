# Ember 0.2.0 against five other builds

28 December 2026 · MacBook Air M2, 8 GB · macOS 27.2.1 · on battery · [Every run](raw.csv) · [Runner](../../tests/bench/players.py)

**Against QuickTime, Ember used about 79% less CPU energy on 1080p and 74% less on 4K, with under half the player memory. QuickTime used less CPU time.** macOS ran 89–96% of QuickTime's work on performance cores and nearly all of Ember's on efficiency cores, where the same work takes longer and costs less.

**Against 0.1.4, CPU time fell 21–27% on all four files. CPU energy did not measurably improve.** It was level on three files and higher on 4K MP4 (10.2 against 6.2 mW). Ember 0.2.0 ran as the active app with Now Playing, like a normal launch. The 0.1.4 test build cannot do that, so its figures leave out some real costs.

The app is 5,975,728 bytes, down 7.4%. The ZIP is 3,133,086 bytes, down 14%.

## Method

- One fresh process per run, except QuickTime, which stayed open between files. Launch Services started every player except VLC. Five or six second windows began at least four seconds after launch. Order was reversed between rounds. Cells show the median, then the range.
- Ember and QuickTime have three rounds on the MP4 files. Everything else has two, or fewer after a failure. This is a small sample on a Mac that was also running other apps.
- IINA, VLC and FFWD were measured about 25 minutes earlier with the same runner, not interleaved with the final Ember runs.
- QuickTime and IINA playheads and VLC's displayed frame counter were checked in every run. FFWD exposes neither, so its playback was not confirmed. Its first round also cost far more than its second.
- QuickTime rejects MKV and WebM. Clips are generated 30 fps SDR test patterns with silent audio.
- Energy comes from macOS per-process CPU counters. It leaves out the GPU, display, WindowServer and coreaudiod. It is not a battery life test.
- WindowServer and coreaudiod serve every app on the Mac and are noisy here.
- Ember reported zero dropped frames in all ten runs.

## The faster-looking path we rejected

A second design decoded video in bursts and queued surfaces directly with the compositor. In a separate harness on the 1080p clip, medians of four runs:

| Output | Player cycles, M/s | Wakeups/s | Player + decoder, mW | WindowServer, % | GPU, mW |
| --- | ---: | ---: | ---: | ---: | ---: |
| Apple audio and video | 43.6 | 64 | 7.4 | 32.2 | 503 |
| Ember audio, Apple video (shipped) | 29.2 | 65 | 5.7 | 30.6 | 519 |
| Ember audio and video (rejected) | 15.9 | 5 | 5.8 | 38.3 | 539 |

It made Ember's own process look best, saved no energy over the shipped design, and raised WindowServer and GPU load.

## Results

### CPU energy, player plus decoder service, mW

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 7.2 (5.7-9.4) | 10.2 (8.9-12.0) | 6.0 (5.3-6.7) | 5.2 (4.5-5.8) |
| Ember 0.1.4 | 6.5 (5.0-7.7) | 6.2 (5.8-6.6) | 5.9 (5.8-6.1) | 5.4 (4.8-6.1) |
| QuickTime | 34.1 (33.3-35.3) | 38.8 (36.9-43.4) | - | - |
| FFWD | 73.8 (17.5-130.1) | 85.1 (10.8-159.4) | 10.3 (9.4-11.2) | 11.1 (10.5-11.8) |
| IINA | 28.5 (22.7-34.4) | 58.1 (28.9-87.4) | 49.0 (27.7-70.3) | 22.9 (17.7-28.2) |
| VLC | 31.7 (22.4-41.0) | 56.8 (31.0-82.6) | 48.5 (33.3-63.6) | 68.8 (63.3-74.3) |

### CPU energy, player only, mW

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 3.6 (2.9-5.1) | 6.0 (4.4-6.2) | 2.8 (2.4-3.2) | 2.8 (2.4-3.2) |
| Ember 0.1.4 | 3.8 (2.8-4.7) | 3.3 (3.0-3.5) | 3.0 (2.9-3.0) | 3.2 (2.9-3.6) |
| QuickTime | 19.3 (18.9-20.1) | 22.1 (20.4-24.0) | - | - |
| FFWD | 68.6 (14.2-123.0) | 77.4 (7.8-147.1) | 7.1 (6.5-7.7) | 8.7 (8.1-9.3) |
| IINA | 22.4 (17.8-27.0) | 50.3 (24.0-76.6) | 42.5 (22.9-62.2) | 18.1 (13.5-22.6) |
| VLC | 23.0 (16.5-29.4) | 46.4 (25.3-67.4) | 39.9 (27.1-52.6) | 68.8 (63.3-74.3) |

### Share of player work on performance cores, %

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 1 (0-5) | 4 (3-11) | 2 (0-5) | 0 (0-0) |
| Ember 0.1.4 | 0 (0-2) | 0 (0-0) | 2 (2-2) | 0 (0-0) |
| QuickTime | 96 (96-96) | 89 (78-96) | - | - |
| FFWD | 44 (17-72) | 38 (1-74) | 1 (1-1) | 0 (0-1) |
| IINA | 11 (2-20) | 14 (4-24) | 13 (3-23) | 14 (1-27) |
| VLC | 18 (9-26) | 38 (26-50) | 36 (21-50) | 22 (18-26) |

### WindowServer CPU, all apps, %

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 18.2 (12.7-30.7) | 19.7 (18.9-37.3) | 19.0 (18.5-19.5) | 16.2 (13.5-18.9) |
| Ember 0.1.4 | 14.1 (12.6-40.2) | 14.5 (11.6-17.4) | 16.6 (14.4-18.9) | 15.9 (15.1-16.6) |
| QuickTime | 22.8 (12.7-31.8) | 26.5 (13.7-35.2) | - | - |
| FFWD | 30.2 (26.7-33.8) | 34.6 (29.4-39.9) | 31.9 (29.5-34.2) | 37.9 (36.5-39.2) |
| IINA | 22.9 (17.8-28.0) | 32.9 (31.6-34.2) | 36.2 (35.7-36.7) | 28.8 (28.2-29.3) |
| VLC | 20.1 (16.7-23.6) | 22.4 (19.2-25.7) | 23.2 (17.0-29.5) | 20.9 (20.7-21.2) |

### coreaudiod CPU, all apps, %

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 10.8 (8.9-11.6) | 9.3 (9.3-10.4) | 12.8 (12.7-12.9) | 11.7 (10.4-12.9) |
| Ember 0.1.4 | 15.1 (12.6-15.1) | 15.1 (14.7-15.4) | 15.9 (15.2-16.6) | 15.6 (14.9-16.2) |
| QuickTime | 11.6 (8.5-12.1) | 9.7 (9.2-12.2) | - | - |
| FFWD | 14.5 (13.4-15.6) | 15.3 (13.2-17.5) | 17.1 (17.0-17.1) | 17.0 (16.2-17.8) |
| IINA | 14.9 (14.8-14.9) | 14.7 (13.2-16.1) | 15.7 (15.0-16.3) | 17.0 (16.4-17.6) |
| VLC | 14.9 (14.6-15.3) | 15.7 (14.8-16.5) | 15.9 (14.9-16.8) | 16.1 (16.0-16.3) |

### Player CPU, % of one core

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 2.34 (2.09-2.37) | 2.46 (2.08-2.70) | 2.56 (2.29-2.84) | 2.42 (2.13-2.71) |
| Ember 0.1.4 | 3.22 (3.21-3.28) | 3.32 (3.20-3.44) | 3.25 (3.01-3.49) | 3.32 (3.22-3.42) |
| QuickTime | 0.95 (0.95-1.02) | 1.51 (1.03-1.68) | - | - |
| FFWD | 9.46 (8.04-10.88) | 10.66 (9.39-11.92) | 8.53 (8.22-8.84) | 10.52 (10.07-10.97) |
| IINA | 13.01 (10.77-15.26) | 21.07 (19.93-22.22) | 22.12 (22.08-22.17) | 15.95 (14.53-17.38) |
| VLC | 9.31 (8.44-10.18) | 11.84 (9.18-14.51) | 14.54 (12.40-16.68) | 32.28 (31.62-32.95) |

### Player plus decoder service CPU, % of one core

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 4.29 (3.90-4.54) | 4.82 (4.20-4.91) | 5.33 (4.57-6.09) | 4.31 (3.72-4.90) |
| Ember 0.1.4 | 5.40 (5.29-5.57) | 6.29 (6.10-6.47) | 6.07 (5.43-6.70) | 5.27 (5.02-5.51) |
| QuickTime | 1.60 (1.60-1.72) | 2.64 (1.79-2.95) | - | - |
| FFWD | 11.91 (10.96-12.87) | 13.57 (13.23-13.91) | 12.38 (12.10-12.66) | 13.59 (12.92-14.27) |
| IINA | 17.80 (15.35-20.25) | 25.79 (23.62-27.97) | 27.71 (26.98-28.44) | 21.78 (20.18-23.39) |
| VLC | 13.84 (12.54-15.13) | 15.65 (11.71-19.58) | 19.03 (15.99-22.07) | 32.28 (31.62-32.95) |

### Player instructions, millions per second

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 32.6 (32.0-33.8) | 37.2 (35.9-43.3) | 32.0 (31.5-32.5) | 34.0 (33.3-34.8) |
| Ember 0.1.4 | 40.8 (35.1-41.4) | 35.1 (34.9-35.4) | 35.0 (34.3-35.6) | 38.4 (38.3-38.5) |
| QuickTime | 40.9 (40.8-41.5) | 46.7 (43.9-48.7) | - | - |
| FFWD | 230.4 (95.2-365.7) | 236.1 (87.5-384.6) | 75.5 (73.5-77.4) | 101.3 (101.3-101.4) |
| IINA | 164.8 (159.5-170.1) | 329.0 (295.3-362.7) | 337.4 (290.0-384.7) | 152.6 (143.6-161.5) |
| VLC | 169.3 (168.5-170.2) | 276.4 (270.7-282.2) | 297.8 (296.6-298.9) | 713.5 (711.4-715.7) |

### Player plus decoder service instructions, millions per second

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 64.6 (61.8-65.1) | 73.5 (71.3-77.7) | 66.8 (66.2-67.3) | 59.8 (59.4-60.3) |
| Ember 0.1.4 | 72.0 (64.7-72.8) | 70.4 (68.6-72.2) | 69.5 (69.0-70.1) | 63.5 (63.2-63.9) |
| QuickTime | 70.4 (70.2-71.3) | 82.1 (78.3-87.3) | - | - |
| FFWD | 262.8 (127.4-398.1) | 271.5 (122.8-420.2) | 111.0 (108.5-113.4) | 128.4 (128.2-128.6) |
| IINA | 216.8 (211.4-222.2) | 380.3 (346.2-414.4) | 388.5 (341.1-435.8) | 199.1 (190.1-208.0) |
| VLC | 222.4 (221.5-223.4) | 324.0 (318.2-329.8) | 346.9 (346.8-346.9) | 713.5 (711.4-715.7) |

### Player memory, MB

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 35.2 (35.0-36.0) | 30.3 (30.0-32.3) | 30.4 (30.2-30.6) | 30.6 (30.1-31.0) |
| Ember 0.1.4 | 35.1 (35.0-35.2) | 29.6 (29.2-30.0) | 29.9 (29.6-30.1) | 30.5 (30.5-30.5) |
| QuickTime | 75.9 (75.8-76.2) | 75.8 (73.5-76.5) | - | - |
| FFWD | 57.9 (53.9-61.9) | 61.8 (57.4-66.3) | 48.1 (48.0-48.2) | 47.2 (46.9-47.5) |
| IINA | 431.9 (323.0-540.9) | 764.0 (762.1-766.0) | 735.6 (722.2-749.0) | 235.8 (187.5-284.2) |
| VLC | 97.3 (97.3-97.4) | 100.8 (100.6-101.0) | 98.2 (97.4-98.9) | 123.1 (122.9-123.3) |

### Decoder service memory, MB

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 49 (49-52) | 219 (219-219) | 227 (219-236) | 29 (28-29) |
| Ember 0.1.4 | 49 (49-52) | 227 (219-236) | 227 (219-235) | 28 (27-29) |
| QuickTime | 90 (54-93) | 267 (261-270) | - | - |
| FFWD | 27 (27-27) | 140 (140-140) | 137 (137-137) | 18 (18-18) |
| IINA | 43 (41-44) | 304 (304-304) | 304 (304-304) | 34 (33-35) |
| VLC | 73 (73-73) | 793 (760-826) | 781 (760-802) | 0 (0-0) |

### Player wakeups per second

| Player | Bench-HD.mp4 | Bench-4K.mp4 | Bench-4K.mkv | Bench-VP9.webm |
| --- | ---: | ---: | ---: | ---: |
| Ember | 63 (63-64) | 65 (63-72) | 65 (64-65) | 65 (64-66) |
| Ember 0.1.4 | 66 (63-66) | 66 (64-67) | 66 (64-68) | 65 (64-66) |
| QuickTime | 66 (66-67) | 74 (74-74) | - | - |
| FFWD | 110 (101-118) | 122 (97-147) | 101 (99-103) | 101 (99-102) |
| IINA | 119 (106-131) | 120 (107-133) | 107 (104-110) | 115 (101-129) |
| VLC | 70 (69-70) | 69 (69-69) | 128 (127-130) | 132 (131-132) |

One Ember 0.1.4 run on Bench-4K.mp4 failed because the disk was full, so that cell has two runs.
