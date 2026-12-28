# A Mac player you would make the default

Product research and proposed first release · 27 December 2026

**Build a player for people who open video files in Finder.** Give them a reason to use it twice. The first time, it plays the movie QuickTime struggled with. The next time, they choose it for an ordinary MP4 because they can find a scene, replay a line and get back to where they were in seconds.

## Why people switch

On the Mac checked for this brief, QuickTime Player 10.5 handles MOV, MP4 and AVI by default. IINA 1.5.0 handles MKV, WMV, M2TS and FLV. WebM opens in Chrome. Those associations describe how macOS routes files. They tell us neither which file prompted the install nor which tracks would play. I checked app metadata and associations only. No personal videos, recent items or playback history were examined.

MOV, MP4 and MKV are containers. Two MP4 files can contain differently encoded pictures and sound. A player can understand the container yet fail on one track. The file could also be damaged. [Apple's playback guide](https://support.apple.com/en-us/102644) and [explanation of containers and decoders](https://developer.apple.com/documentation/mediaextension/supporting-custom-media-formats-and-decoders) explain the distinction.

| Evidence | Product consequence |
| --- | --- |
| In a [Mac user discussion](https://www.reddit.com/r/mac/comments/1wrpkpp/what_video_player_do_you_use_and_why_or_none_at/), some keep QuickTime until a file fails. VLC wins trust for compatibility. IINA wins people over with Mac controls, external subtitles and a quieter interface. | Earn the first open through compatibility. Earn the default through everyday interaction. |
| [One former IINA user](https://www.reddit.com/r/macapps/comments/1j7umiq/i_switched_back_to_quicktime_previously_used_iina/) converted movies and embedded subtitles just to keep QuickTime's perceived responsiveness and picture quality. [IINA's team](https://iina.io/blog/150-release/) also identifies rendering performance and HDR color as priorities. | Test fast jumps and accurate color as carefully as file support. Different-looking pictures need a reference test. |
| [A language learner](https://forums.macrumors.com/threads/quicktime-scrubbing-is-broken.2481442/) struggled to replay short passages without pausing. [An Infuse viewer](https://community.firecore.com/t/simplify-external-subtitle-loading-workflow-on-macos/52653) described dropping a subtitle file and then hunting through menus to activate it. | Make replay a single action. Show dropped subtitles immediately and let the viewer undo the change. |
| In an [AP–NORC survey of 1,182 US adults](https://apnorc.org/projects/closed-captioning-on-its-a-generational-thing/), a third used captions often or always. Viewers cited unclear dialogue, accents, noisy surroundings and other languages. | Design captions for anyone who misses a word. Make them useful even when normally switched off. |

The forum posts describe individual experiences with particular versions. The poll covers general viewing in the US. Neither establishes Mac market share or proves which player is fastest.

## What existing players get right

| Product | What to learn |
| --- | --- |
| [QuickTime Player](https://support.apple.com/guide/quicktime-player/open-and-play-a-file-qtp6cee0761b/mac) | Simple playback, AirPlay, Picture in Picture, variable speed, [frame stepping](https://support.apple.com/guide/quicktime-player/keyboard-shortcuts-and-gestures-qtpa4808515d/mac) and [embedded captions](https://support.apple.com/guide/quicktime-player/show-subtitles-or-captions-qtped9fbc349/mac) set a high baseline. |
| [VLC](https://docs.videolan.me/vlc-user/en/lore/vlc/about.html) | Broad support for files, network streams and discs. Recover from misaligned sound and subtitles without leaving the player. |
| [IINA](https://iina.io/) | Mac gestures, media keys, Live Text, Picture in Picture, [timeline thumbnails](https://www.iina.io/release-note/0.0.12.html), [secondary subtitles and online lookup](https://iina.io/release-note/1.4.0.html) and custom controls. The main benchmark for whether a Mac user feels at home. |
| [mpv](https://mpv.io/) | High-quality scaling, color management, frame timing and extensive control for people who tune playback. |
| [FFWD](https://github.com/Mstormer/FFWD#readme) | The closest direct speed rival. Precise seeking, smooth speed changes, audio and subtitle timing remembered per file, and support for MKV, WebM and legacy formats. |
| [Movist Pro](https://movistprime.com/en/) and [Optimus](https://www.optimusplayer.com/) | Match subtitle choices to the spoken language. Use empty space around the picture for captions. Support dual languages, VoiceOver, color fidelity and synchronized audio. |
| [Infuse](https://firecore.com/infuse) | A strong choice for people who want artwork, a media server, watch history across Apple devices and home theater features. This audience would need a much larger first product. |
| [SubSeeker](https://subseeker.app/) and [Lexpad](https://lexpad.app/features/video-player) | Search subtitle text, jump by sentence and study dialogue. [QuickLook Video](https://apps.apple.com/us/app/quicklook-video/id6759566961?mt=12) even brings subtitle and chapter discovery to Spotlight. |
| [Khua](https://github.com/nake13/khuaplayer#readme) and [CinePlay](https://www.digitalrebellion.com/cineplay/) | Khua highlights recoverable portions of incomplete media. CinePlay specializes in professional review with timecode and exportable markers. Both suggest useful later directions. |

These are advertised capabilities. Each of the obvious headline features already has precedents. Our bet is that people will value moving seamlessly between watching, searching and returning, even on the files that usually force a change of app.

## The experience to prototype

**Imagine watching an episode at 42:18.** You remember someone mentioning a blue suitcase. Press **⌘F**, type *suitcase*, and see three matching lines with times, small previews and chapter names. Preview each from a second before the line. **Return** keeps watching there. **Esc** restores 42:18 and the original play or pause state. Looking at a result never overwrites your saved position.

That same behavior should work in three situations.

1. **You missed a word.** Press Replay Line. Hear the previous complete line with temporary captions, then keep watching with your original caption setting. Without timed text, replay a short interval. Apple already offers [automatic captions on skip-back](https://support.apple.com/en-ie/guide/mac-help/mchlc1cb8d54/27/mac/27) in supported apps.
2. **You remember the picture.** Move two fingers along the timeline for live pictures. Move farther above it for finer control. Keep a visible marker at the starting point. A single action returns you there even after a mistaken jump. On a silent clip, search chapters, bookmarks or a timestamp and use a visual filmstrip.
3. **You forget which episode it was.** In a later release, extend search to just the files or folder the user opened. Show episode and time together. Preview a neighboring episode without changing either file's resume point. No library import or permanent disk scan.

The normal view is the video. On interaction, show a slim timeline, play, elapsed and remaining time, sound, a language selector and full screen. Keep controls clear of subtitles. One optional side panel contains Find, Chapters and Queue. Put every action in a discoverable Mac menu with a shortcut. Support VoiceOver, reduced motion, high contrast and keyboard-only use from the first design.

## Release priorities

**First proof.** On an 8 GB M2 MacBook Air, open a long 4K HEVC MKV with two audio tracks, chapters and embedded text subtitles. Switch language, search for a line, preview and cancel, jump to the end, then reopen. Repeat with the same picture and sound packaged as MP4 when compatible. If the MKV experience falls apart, fix that before expanding the feature list.

**First public release.** Make the following everyday jobs dependable.

| Job | What should ship |
| --- | --- |
| Open | Double-click, drop a file, or open several files in one ordered queue. Start playback before building thumbnails. No account, ads, compulsory library or extra codec download for supported files. |
| Watch | Smooth full screen and Picture in Picture, media keys, trackpad, flexible speed with natural voices, frame stepping, short jumps, chapter navigation, adjustable A–B loops, screenshots and a temporary speed boost. |
| Understand | Select original audio or a preferred language. Distinguish full captions, forced translations and commentary. Load matching subtitle files, activate a dropped file immediately, adjust size and timing, and remember choices by series when requested. |
| Find | Search available text subtitles, chapters, bookmarks and timestamps in the open video. Replay one line. Preview a result and return safely. For image-only subtitles, explain that text search is unavailable. |
| Continue | Offer resume or restart. Remember the right track, speed and delay. Suggest the next episode when the user has opened a series folder. Include a private session that saves no app history. |
| Recover | If the picture works but one audio track fails, name the problem and offer a working track. If a drive disconnects, keep the window responsive and offer reconnect. Preserve the original file. |

**Compatibility priorities.** Test concrete combinations. An extension alone earns no check mark.

| Priority | Representative files and expectations |
| --- | --- |
| Launch | MP4 and MOV with H.264 or HEVC and AAC, including rotated phone footage and variable frame rates. Include ProRes MOV with PCM sound. |
| Launch | MKV with H.264 or 10-bit HEVC, multiple tracks including AAC, AC-3, E-AC-3 or Opus, chapters, embedded text, external SRT and WebVTT, and styled ASS with fonts. Check HDR10 on an HDR display and conversion to SDR on the Air. |
| Launch | WebM with VP9 and Opus. Test fast seek and sound returning together. |
| Expand after measurement | AV1 across chip generations, AVI, WMV, FLV, M2TS, DTS, image-based PGS subtitles, dual subtitles, Finder Quick Look and recovery of partial files. Reorder if real rejected files show a more common need. |

**Defer** full library management, media servers, online video extraction, casting, plug-ins, editing and bundled AI models. Keep ordinary playback offline. Consider on-device transcription only after text search proves useful and its download, battery and privacy costs are visible.

## How small and fast would be impressive?

The most useful comparison is another small, full-featured Apple silicon player. Shipping for one processor also saves space, as the two VLC downloads show. All sizes below use decimal MB, calculated from published release bytes. GitHub rounds its displayed values differently.

| Disk image | Mac support | Bytes | Download |
| --- | --- | ---: | ---: |
| [FFWD 0.6.11](https://github.com/Mstormer/FFWD/releases/expanded_assets/v0.6.11) | Apple silicon | 13,110,546 | 13.1 MB |
| [VLC 3.0.24](https://get.videolan.org/vlc/3.0.24/macosx/) | Apple silicon | 56,960,605 | 57.0 MB |
| [VLC 3.0.24](https://get.videolan.org/vlc/3.0.24/macosx/) | Intel and Apple silicon | 99,312,422 | 99.3 MB |
| [IINA 1.5.2](https://github.com/iina/iina/releases/expanded_assets/v1.5.2) | Intel and Apple silicon | 112,444,318 | 112.4 MB |

[FFWD release metadata](https://api.github.com/repos/Mstormer/FFWD/releases/tags/v0.6.11) and [IINA release metadata](https://api.github.com/repos/iina/iina/releases/tags/v1.5.2) give exact byte counts. For a separate reference, [Vista Player](https://apps.apple.com/us/app/vista-player-4k-video-player/id6780533258?mt=12) lists 7.9 MB in the Mac App Store and advertises MKV, dual subtitles and timeline thumbnails. Store sizes and disk images are different measures. The installed copy of IINA 1.5.0 here occupies about 196 MiB on disk. QuickTime relies on components shipped with macOS, so its app folder is a poor standalone size benchmark.

**FFWD sets a serious bar.** Its [December 22 benchmark](https://amplifyinteractions.com/ffwd/) reports median times of 29–42 ms from a click to a changed picture. The developer tested FFWD 0.6.0 on an M5 Max with three silent 8-bit 4K MP4s. The power figures cover CPU and GPU and exclude the display and video decoder. The test leaves open how quickly the correct frame, sound and subtitles return on a long MKV, and how much energy the whole laptop uses.

### Proposed targets for the M2 Air

These are goals to test. No playback measurements have been made.

| Measure | Initial goal | What counts |
| --- | --- | --- |
| Size | Under **10 MB** signed Apple silicon download and **25 MB** installed. Aim for **5 MB** for the main executable. | Count all components required for the launch files. Report the executable, installed app, optional downloads and cache separately. A smaller number never justifies dropping a required audio track. |
| Cold open | Median under **300 ms**, 95% under **600 ms** | Finder open to first real video frame on a local 1080p H.264 file, with the app closed. Time first sound too. Report 4K and warm opens separately. |
| Seeking | Median under **50 ms** for visible feedback. 95% under **250 ms** to settle | On the reference 4K files, time the first new picture separately from the correct destination with sound and active captions in sync. Check the requested frame against a reference. |
| Container overhead | Within **10%** of the MP4 median for settled seeks | Use the same H.264 or HEVC picture and AAC sound in both MKV and MP4, on the same Mac and at the same timestamps. Also test harder files separately. |
| Finding a line | Results within **50 ms** for 95% of keystrokes | Use two hours of available text subtitles. Report time until search is ready after opening, so slow preparation stays visible. |
| Battery | Within **10%** of QuickTime's whole-device energy on shared files | Repeat hour-long playback at fixed screen brightness, audio, resolution and battery conditions. Compare MKV with IINA, VLC and FFWD directly. |
| Quality and memory | No sustained drift, unbounded memory growth or repeated stalls | Record dropped frames, color accuracy, peak and steady memory including helper processes, and memory after closing. Repeat seeks, switches and wake from sleep. |

Run the same files and actions in alternating player order. Publish versions, Mac model, display, battery settings, median, slowest 5% threshold and failures by file. Include a slow external drive, Bluetooth routing, a missing soundtrack, dense subtitles and a disconnected volume. [FFWD's latest fixes](https://github.com/Mstormer/FFWD/releases/tag/v0.6.11) illustrate why these cases matter. Never count an unsupported file as a timed loss, or claim a speed win for skipping frames.

## What Blood contributes

[Blood](https://github.com/anomalyco/blood#readme) targets Apple silicon on macOS 15+, compiles to native programs and offers a GPU-based UI library. The project describes itself as early pre-alpha, with breaking changes and gaps in its ownership checks. [Bloodshot](https://github.com/anomalyco/bloodshot#readme) is a useful sign of ambition in media. Its roughly 5 MB figure describes a film compiled into a program. It says little about a player that must understand many other people's files.

The [25–27% size result](https://github.com/anomalyco/blood/blob/dev/bench/wasm/README.md) is for a compressed WebAssembly module with six workloads. The [benchmark suite](https://github.com/anomalyco/blood-benchmarks#readme) flags its exploratory environment. An [independent experiment](https://news.sulat.com/2026/12/23/blood-compiler/) found that redesign accounted for much of the speedup in two rewrites of a data structure. None of these tests measures Mac video playback.

**Write the app in Blood.** Let it own the controls, queue, search, timeline, track choices and resume behavior. Use macOS media hardware where available and disclose every additional media library shipped for compatibility. The [M2](https://support.apple.com/en-us/111867) accelerates H.264, HEVC and ProRes. [M3 added AV1 decoding](https://www.apple.com/newsroom/2023/10/apple-unveils-m3-m3-pro-and-m3-max-the-most-advanced-chips-for-a-personal-computer/). A change of language cannot give the M2 that hardware. Validate untrusted files and crash recovery before broad distribution while the language matures.

## The decision after the first demo

Give five people who use QuickTime plus a backup player the same tasks in their usual player and the prototype. Open a difficult video, choose the right language, find a spoken phrase, return to the original point, and reopen the following day. Time each task, record mistakes and ask which app they would choose for an ordinary MP4. A useful early signal would be four of five completing the search and return unaided and choosing the new player again. Treat that as a usability check.

If the 10 MB goal conflicts with dependable playback, keep the audio and captions and publish the real size. The strongest launch demonstration would show a long subtitled MKV matching its MP4 counterpart on an ordinary Air, with the download, battery use and failed cases visible alongside the result.
