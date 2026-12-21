# Brief: streams (Kotlin)

Owns: package `streams`, `channel/StreamsApiImpl.kt`, tests in `streams`, `src/androidTest/.../streams`.
Read: study `04` section 10, study `06` section C, `05` rows for streams, `engine/Contracts.kt`, `engine/HttpClients.kt`, `data/Entities.kt` (Segment, StreamKey, StreamPlan), `HANDOFF` quality and merging rows.

1. `StreamInspector`: HLS and DASH through Media3 parsers over our OkHttp client. Options for video, audio and subtitles with size estimates, E-10 for protected media (Widevine, FairPlay, SAMPLE-AES), E-11 for live.
2. `StreamRunner` implements `Runner`: plan saved in Room, pieces downloaded side by side into a private folder, byte ranges, init sections, AES-128 with key and IV rules, resume by finished piece, retry rules of the engine, missing pieces to E-id with `retryMissingPieces` and `mergeWhatWeHave`, link expiry by refreshing the playlist and matching pieces.
3. Merge: Media3 Transformer or muxer to MP4 (H.264, HEVC, AV1, VP9, AAC, Opus). Keep `.ts` when MP4 can't hold the sound, with the `tsFallback` warning. `saveAsTs`, `saveTracksSeparately`. Subtitles to `.srt` or `.vtt` as `st.*` says. Progress is percent of bytes written.
4. Names never come from pieces (`seg000`): title, then page title, then the playlist's path.
Done when: unit tests cover section C rows that need no device (playlists served by MockWebServer or `tool/test-server`), and one instrumented test merges a `.ts` playlist and a split DASH pair into playable MP4 files (check tracks and duration with `MediaExtractor`) on the running emulator.
