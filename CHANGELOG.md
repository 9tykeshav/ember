# Changelog

## 0.4.0

- See the first picture on supported videos while a slow sound device connects. Playback starts when audio is ready.
- Locate distant frames faster during scrubbing, narrow folder searches as you type and mix stereo audio in blocks. See the [performance measurements](benchmarks/0.4.0/performance.md).
- Open a video while Ember sets up its window. Near the end of playback, Ember can prepare one upcoming local file without opening another player or audio device.
- Press **⇧⌘F** to find dialogue across a folder of videos. Choose a result to open the matching video and subtitle track.
- Open **Bookmark Notes** with **⇧⌘B** to name moments, browse thumbnails, search your notes and export them to Markdown.
- Reorder the play queue without interrupting the movie. Save and open local M3U8 playlists, or reopen a folder to resume the last video.
- Turn on **Skip Silence** or **Show Audio Waveform** in Playback. **Auto-Sync Subtitles** estimates a timing correction for the selected audio and text tracks. Undo restores the previous delay.
- Use **Audio Enhancements** to boost dialogue, normalize volume or adjust bass, midrange and treble. All three options start off.
- Step between actual frame timestamps with **,** and **.** or hold **Option** while releasing the timeline to pause on a frame.
- Toggle **Performance HUD** with **⇧⌘I** for the decoder, picture size, frame counters, playback rate and memory use.

## 0.3.0

- Save the last 30 seconds or a marked selection as a MOV on compatible files. Save full-size PNGs, sequential frames or a timestamped contact sheet.
- Jump between subtitle lines, loop a line and copy bilingual dialogue or a timestamped transcript for the whole video or a selection.
- Filter the play queue by filename. Queue nearby files once or automatically without restarting playback.
- Use **⌘K** to find a command and **⌘,** to customize shortcuts, gestures and three jump distances.
- Press **C** to detect and hide embedded black bars for the current video.
- Blood ranks commands without heap allocations, reuses queue matches while you type and formats bilingual transcripts in a single output buffer. See the [M2 timings](benchmarks/0.3.0/README.md).

## 0.2.1

- Portrait videos open in tall windows, including phone recordings that store their rotation separately. Small videos open in compact windows. In Fit mode, resizing the window preserves the picture's proportions.
- Controls fade away when the pointer leaves the window, even while paused. Moving the pointer back reveals them without changing the size or position of the picture. **View → Keep Controls Visible** keeps them on screen.
- Click the video to pause or resume. Double-click for full screen without changing playback, or drag the window to move it.
- Timeline previews stay inside small windows. Releasing a scrub outside the window or switching to another app clears the overlay.

## 0.2.0

- **EmberSound.** Stereo sound at normal speed now goes straight to Core Audio in the largest buffers the device takes. The system audio renderer wakes several threads for every small buffer. `native/EmberSound.m` also supplies the clock that the picture follows. Video stays on Apple's `AVSampleBufferDisplayLayer`.
- Surround, speeds other than 1×, and Bluetooth or AirPlay sound use the system renderer. Switching between the two causes a brief pause in playback. Playback moves to a new output device when the default changes.
- We also built and rejected a path that sent video surfaces directly to the compositor. It cut Ember's own CPU cycles further, but moved load to WindowServer and the GPU. The [report](benchmarks/0.2.0/README.md) has the numbers.
- Subtitle styling, sidecar discovery, per-folder languages, audio timing and optional multichannel PCM.
- The bundled sample film is gone.

## 0.1.4

- Blood reads the H.264 sequence headers of eligible progressive 8-bit High Profile movies, avoiding a software frame decode just to open the file. A bounded queue preserves early packets and recovers missing Matroska decode times. Ambiguous headers still go through full stream analysis.
- The compressed renderer can now play supported 8-bit and 10-bit HEVC with out-of-order pictures, including open groups of pictures. A seek can look behind the nearest sync point. When the container lasts longer than the video, Ember can retry at the last observed frame while preserving the requested time.
- The media reader refills according to the shorter buffered track. Long video holds get bounded audio read-ahead. Eligible stereo AAC-LC goes to the system in groups of up to 24 packets. The player trims the last partial packet of a sample-timed MOV or MP4. A video-only file can start without an audio renderer.
- Blood sets the software decoder worker count for AV1 and VP8. On 10-bit 4:2:0 software material, Blood packs luma and interleaves chroma directly into the two display planes with SIMD. VideoToolbox pictures continue to use their existing surfaces. Large eligible keyframe previews use hardware while smaller reordered clips avoid extra hardware startup.
- Blood also cleans embedded captions, reads batches of up to 64 packets and sends Find results back as a compact UTF-8 table. AppKit creates strings as each row comes into view. Timeline updates wait for the next visible pixel or second and remain independent of subtitle and loop deadlines.
- The [M2 report](benchmarks/0.1.4/README.md) covers whole-player measurements, [isolated performance tests](benchmarks/0.1.4/kernels/README.md), playback rates, and limitations.

## 0.1.3

- Compatible 8-bit H.264 with B-frames now stays compressed until the macOS renderer. Ember tracks decode and presentation timestamps separately and tells macOS the earliest possible time of the next picture after each batch. On supported Macs the player also registers the system VP9 decoder for eligible SDR profile 0 clips up to 1080p. Files outside the fast path keep the general decoder.
- Theora and MPEG video detection are enabled. Transport stream seeking now looks for an earlier usable keyframe. MPEG program streams and Ogg use a bounded read-ahead queue when audio packets are widely spaced.
- FFmpeg includes dav1d 1.6.0 for AV1 on Macs without hardware AV1 support. All 21 generated format combinations passed the [picture, audio and seek checks](benchmarks/formats/README.md). A pass applies to that combination, resolution and test file.
- AppKit uses native glass on macOS 26 and newer. Earlier systems use a rounded solid treatment. Reduce Transparency and Increase Contrast get an opaque fallback. On long movies, the progress bar skips redraws if the thumb stays on the same display pixel.
- Blood controls playback policy, speed steps, dual caption lookup and wake times. The native bridge supplies the system media controls, PiP, AirPlay sheet, pinch and pan handling, framing and the playback engine.
- See the [paired runs and counter logs](benchmarks/0.1.3/README.md) and [public issue review](Player-demand.md). The [five-player comparison](benchmarks/README.md) was made with 0.1.1 under different launch conditions.

## 0.1.2

In two matched 12-second runs per build and container on an Apple M2, the 4K MP4 median fell from 4.83% of a core and 99.0 MB to 2.96% and 27.8 MB. The same HEVC video in MKV went from 6.31% and 98.7 MB to 3.28% and 27.6 MB. These are main-process measurements with the app muted. The renderer reported zero dropped frames in these windows. The installed bundle is 6.77 MB.

- The media queue passes compatible H.264 and HEVC packets to the macOS video renderer during both playback and seeks. This removes a second set of decoder allocations in Ember. A shared clock keeps video and sound together. For eligible streams up to 60 fps the queue refills ten times per second and uses a reusable Core Media pool for compressed packets.
- The path requires supported progressive SDR video in presentation order with AVC or HEVC configuration data. The renderer decodes dependency frames without displaying them. Ember falls back to the general decoder for incompatible packets, renderer failures or seeks requiring more than 120 preroll frames or 8 MiB of preroll data. Other codecs, reordered pictures and HDR keep the general path.
- Audio mixing writes adjacent stereo samples into a single block per batch. Track changes, seeks, timestamp gaps and changes in sample format start fresh blocks. The player still decodes audio when muted.
- Timeline previews use hardware keyframe decoding on eligible files. The cache keeps up to 18 small images per reader. Full-size decoder resources are released after two idle seconds. The player also releases its home artwork while watching a movie.
- The [0.1.2 playback report](benchmarks/0.1.2/README.md) documents how CPU, physical footprint and frame delivery were measured. The earlier [five-player comparison](benchmarks/README.md) used 0.1.1.

## 0.1.1

- When Ember starts with a file path, it opens the video while AppKit creates the window. Video decoding can start while the audio renderer connects. Core Animation draws the shading behind playback controls. The queue and search panel are built on first use.
- For eligible SDR H.264 and HEVC files with frames in presentation order, VideoToolbox can process the frames leading up to a seek without displaying them. The 0.1.1 implementation limited outstanding work to 16 packets. It uses the general decoder for reordered frames, HDR and unsupported stream configurations, and retries a rejected seek there.
- Blood calculates the next subtitle change, replay boundary or loop point. When controls fade, the UI waits for those events or the next resume checkpoint. The media renderers continue on their shared clock. Private playback and the included sample need no resume checkpoint.
- Find prepares a case-normalized index for the selected transcript on demand. It uses Blood SIMD operations on ASCII text, preserves Unicode case conversion and releases the index when Find closes. Adjacent timeline preview requests can reuse the same image when the file position and timestamp identify the same keyframe.
- The icon includes all ten macOS sizes. The 2,000 × 1,200 landscape uses less grain and a higher JPEG compression ratio. The original demo and all five codec libraries remain in the bundle.

### Earlier measurements for 0.1.0 and 0.1.1

These measurements used an 8 GB Apple M2 running macOS 27.2.1. The inputs were generated locally. The earlier bundle, demo and media fixtures were kept for a direct comparison. The results describe these builds on this Mac.

| Measurement | 0.1.0 | 0.1.1 |
| --- | ---: | ---: |
| Download (ZIP) | 4,617,135 bytes | 3,515,419 bytes |
| Installed files, including demo and libraries | 7,842,295 bytes | 6,749,371 bytes |
| Main executable | 401,968 bytes | 387,248 bytes |
| 1080p H.264 MP4 startup | 405.9 ms | 241.8 ms |
| 4K HEVC MKV startup | 394.9 ms | 223.7 ms |
| 4K HEVC MP4 startup | 390.2 ms | 228.1 ms |
| 4K MKV paused seek | 66.1 ms | 51.4 ms |
| 4K MP4 paused seek | 68.2 ms | 49.3 ms |

Startup rows are medians from 60 alternating fresh processes, ten launches of each build per file. The 0.1.1 maxima in that comparison were 287.2, 257.6 and 249.6 ms respectively. In a separate seven-run verification the first 1080p launch took 848.9 ms. Cache state and system load matter. The goal of 300 ms from Finder to a visible picture remains unverified.

Both builds matched all 50 reference frames. The 0.1.1 seek test recorded 95th percentiles of 98.2 ms for MKV and 99.8 ms for MP4. Forced rejection of the native seek path recovered automatically and matched all 25 MKV destinations again. Twelve sequential timeline previews per file produced three distinct images. These checks exclude audible output and long-term synchronization.

The Blood microbenchmark measured eight successive searches of 3,600 multilingual lines. The median fell from 2.580 ms with the prior scan to 0.725 ms with the new index, including its initial preparation. A separate last-line query took 67.6 µs on first use and 29.8 µs with a prepared index. These timings exclude file loading, keyboard input, UI rendering and result delivery.

All 17 Blood tests passed. During a hidden-controls test the UI timer fired twice, once to show a subtitle and once to clear it. That count applies to the UI timer only. It does not measure power draw.
