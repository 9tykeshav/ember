# What Mac video watchers ask for

**Ember product review · 28 December 2026**

**Keep the picture and dialogue clear, make ordinary files dependable, and give people a way back after every adjustment.** The clearest evidence for the reference design is a recurring complaint about controls covering subtitles. The strongest single request in the sample is casting to a television. These call for different product decisions.

## Two ways to read the demand

I reviewed all **349 distinct [open IINA feature requests](https://github.com/iina/iina/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22type%3A%20feature%20request%22)** returned on the review date. Of those, **78** were [opened since January 2025](https://github.com/iina/iina/issues?q=is%3Aissue%20is%3Aopen%20label%3A%22type%3A%20feature%20request%22%20created%3A%3E%3D2025-01-01). The following counts use the maintainers’ topic labels. One request can carry several labels or none.

| Topic | All open | Opened since 2025 |
| --- | ---: | ---: |
| Interface and interaction | 50 | 26 |
| Subtitles | 45 | 17 |
| Playback | 31 | 9 |
| On-screen controls | 21 | 6 |
| Playlist | 17 | 7 |

Individual requests tell a different story. The five highest thumbs-up counts were [AirPlay](https://github.com/iina/iina/issues/63) **530**, [Chromecast](https://github.com/iina/iina/issues/126) **307**, [UPnP/DLNA](https://github.com/iina/iina/issues/2173) **110**, [script automation](https://github.com/iina/iina/issues/316) **69** and [persistent bookmarks](https://github.com/iina/iina/issues/681) **51**. All five date to 2017–2019. A newer request has had far less time to gather reactions.

In 0.1.3, Find includes saved bookmarks and the AirPlay sheet hands eligible local MP4, M4V and MOV files to the system player on request. Its return path was tested locally. A receiver, video track compatibility and subtitle behavior at the destination still need hardware testing. MKV handoff, Chromecast, DLNA and script automation remain open.

## Priorities for a local player

These recommendations informed the 0.1.3 build. The [build guide](README.md) covers the controls that shipped and their limitations. The [format checks](benchmarks/formats/README.md) exercise the media engine on generated local files. Counts of public issues show demand among contributors. They cannot estimate market share or willingness to pay.

| Priority | What the watcher should be able to do | Evidence |
| --- | --- | --- |
| 1 | Open ordinary phone MOVs, H.264 MP4, mixed-audio MKV and WebM. Scrub a portrait clip without a sideways flash. If a track fails, name it and offer a working track. Check real external storage separately. | FFWD reports describe [missing MKV sound](https://github.com/Mstormer/FFWD/issues/6), [phone rotation while seeking](https://github.com/Mstormer/FFWD/issues/22) and [external-drive stutter](https://github.com/Mstormer/FFWD/issues/27). Use these as regression scenarios. Their frequency is unknown. |
| 2 | Read captions while revealing controls. Use a compact transport, a clear file title and a single optional panel. Allow free resizing. Keep an opaque high-contrast treatment available when transparency is reduced. | [IINA #1340](https://github.com/iina/iina/issues/1340) and [#6199](https://github.com/iina/iina/issues/6199) report overlap years apart. [IINA 1.5](https://blog.iina.io/blog/150-release/) shipped dockable controls, flexible layouts and optional Liquid Glass. [FFWD #26](https://github.com/Mstormer/FFWD/issues/26) asks for a translucent controller. |
| 3 | Choose audio and captions together. Prefer a matching sidecar when requested. Reset timing easily. For bilingual playback, keep tracks apart, allow independent adjustment and make the searchable language explicit. | [External subtitle priority](https://github.com/iina/iina/issues/816) received 17 thumbs-up. [IINA overlap](https://github.com/iina/iina/issues/4752) and [mpv language learners](https://github.com/mpv-player/mpv/issues/14989) explain why independent controls matter. IINA merged [secondary-track feedback](https://github.com/iina/iina/pull/5030) and [scaling](https://github.com/iina/iina/pull/6631). VLC documents [external tracks](https://docs.videolan.me/vlc-user/desktop/3.0/en/basic/subtitles.html) and [sync adjustments](https://docs.videolan.me/vlc-user/desktop/3.0/en/basic/settings/adjustmentsandeffects.html). |
| 4 | Change speed in small steps, return to 1× in one action and undo an accidental seek. Keep the hold-to-speed gesture temporary. | [Smaller steps](https://github.com/iina/iina/issues/2361) received 18 thumbs-up. [Reset remained hard to find](https://github.com/iina/iina/issues/5921) after a [merged speed redesign](https://github.com/iina/iina/pull/5175). [mpv’s controls](https://mpv.io/manual/stable/#keyboard-control) include incremental rate changes, reset and seek undo. |
| 5 | Choose when to stop, play the next item, repeat one file or repeat a queue. Show the current mode. Keep a single-file open predictable. | IINA separates [folder discovery and auto-advance](https://github.com/iina/iina/discussions/3935) and merged [repeat-file controls](https://github.com/iina/iina/pull/4350). |
| 6 | Fit the whole picture by default. Make filling or zooming reversible. Offer larger hover previews and precise elapsed time for reviewing footage. | [Zoom](https://github.com/iina/iina/issues/3208) received 23 thumbs-up and [larger previews](https://github.com/iina/iina/issues/885) received 16. [Frame numbers](https://github.com/iina/iina/issues/1041) and [embedded MOV timecode](https://github.com/iina/iina/issues/1003) are distinct requests. An estimated frame rate cannot supply source timecode. |

## What deserves a separate project

- **Mac integration.** [IINA advertises native Picture in Picture](https://iina.io/) and merged [PiP support](https://github.com/iina/iina/pull/165). Ember now offers system PiP and a separate floating window. The latter preserves the app’s bilingual caption overlay. [Quick Look](https://github.com/iina/iina/issues/146) received 41 thumbs-up. Evaluate a Finder extension separately.
- **Fidelity.** The [Apple silicon HDR request](https://github.com/iina/iina/issues/3526) earned 74 thumbs-up and led to [merged HDR support](https://github.com/iina/iina/pull/3701). Verify color, highlights and SDR fallback on suitable displays. Successful decoding alone cannot establish color accuracy.
- **Review and study.** [Clip trimming](https://github.com/iina/iina/issues/1989) received 30 thumbs-up and [mpv silence skipping](https://github.com/mpv-player/mpv/issues/6797) received 40. Test demand for exporting a marked interval and skipping pauses separately. Preserve normal timing by default.

## Confidence and limits

I used GitHub’s public issue and PR metadata, product descriptions, user discussions and release notes. The counts come from four pages of [GitHub issue data](https://api.github.com/search/issues?q=repo%3Aiina%2Fiina+is%3Aissue+is%3Aopen+label%3A%22type%3A+feature+request%22&sort=created&order=asc&per_page=100), sorted by creation date and counted by distinct issue number. Reaction counts use thumbs-up on each opening post. Rows also cite relevant closed or differently labeled reports outside the open-request sample.

[MacBook owners](https://www.reddit.com/r/macbookair/comments/1ikrfcy/) discuss battery life and caption sizing. [Mac users comparing players](https://www.reddit.com/r/mac/comments/1y9w71d/iina_vs_vlc_which_is_better_for_m2_macbook_pro/) describe preferring native interaction while keeping a fallback for difficult files. These anecdotes and tracker counts show real needs among self-selected users. They cannot establish market share, battery savings or willingness to switch. Validate those with matched energy tests and observed playback tasks on users’ own files.
