# Local stream remux dependency and licensing

The app pins [`ffmpeg_kit_flutter_new_min` 4.0.0](https://pub.dev/packages/ffmpeg_kit_flutter_new_min/versions/4.0.0) in pubspec and lockfile. Its minimal package contains core FFmpeg, without the GPL codec packages, TLS extras or full variants. The adapter copies compressed video/audio (`-c copy`); H.264/HEVC and AAC do not require bundling x264/x265 encoders. It never requests re-encoding.

The plugin requires Flutter 3.41+, Android API 24+ and iOS 15+. This project already uses higher/equal native deployment floors. The Dart platform interface resolved to 0.2.1. Android's package build.gradle resolves `com.antonkarpenko:ffmpeg-kit-min:2.3.0`; its actual archive notice identifies native FFmpeg/FFmpegKit 8.1.3 (the Maven artifact version is a separate version). iOS Swift Package Manager uses the plugin's checksum-pinned `8.1.3-min` XCFramework archives, with device and arm64/x86_64 simulator slices. The historical flat iOS framework archive has only device arm64 and simulator x86_64; it supplies the complete release notice set, while native builds use XCFrameworks.

The Android AAR is SHA-256 `7db17049af0eaf957ef44c71b70596599f9707efb9c18ae2fd85aea8983f9755`. The iOS release zip is SHA-256 `ecfd1da3219765df8830f7fff363a0a3fc9bfd7c16a15f6f8edcf66146b11b29`, matching the publisher's GitHub release asset digest. The wrapper XCFramework is checksum `c87ffc5e2faeaeab5dd857ddb1590e103eda1f7267edfd6b03b2dce534e80ae6`, pinned in the plugin's Package.swift.

The exact native release LICENSES trees, Flutter plugin license, platform interface license and iOS wrapper SOURCE file are retained as app assets under `assets/licenses/ffmpeg/`. Filenames flatten original subdirectories with `__`, prefixed by platform; no license text is edited. Startup calls `registerStreamMuxerLicenses()` so Flutter's license page includes these notices before any download. `2026-11-30-stream-native-licenses.sha256.json` records asset hashes. `2026-11-30-stream-native-spm-license-audit.json` records all 16 iOS native device/simulator library LICENSE files and confirms their bytes match the retained LGPL text.

FFmpeg and FFmpegKit binaries in these minimal mobile releases are shared libraries under LGPL-3.0-or-later. The GPLv3 text is included because LGPLv3 incorporates it; that text does not indicate GPL codec components in this minimal build. Android also embeds cpu_features 0.11.0 under Apache-2.0. The iOS release notice identifies no compiled third-party libraries. The preserved notices name operating-system libraries separately from bundled code.

Corresponding source and build provenance are identified by the publisher:

- [FFmpeg n8.1.3 source](https://github.com/arthenica/FFmpeg/tree/n8.1.3).
- [FFmpegKit Android/Apple build branch](https://github.com/sk3llo/ffmpeg-kit/tree/android-apple-8.1.3), Android commit `54e7d5839259` and Apple commit `80c902bd0ed2` as recorded by the exact release notices.
- [Published minimal release artifacts](https://github.com/sk3llo/ffmpeg_kit_flutter/releases/tag/8.1.3-min) and the preserved wrapper SOURCE file.

Native distribution must retain the applicable license and corresponding-source/relinking terms. This change retains notices and source references; it does not publish an app or alter distribution agreements.

## Execution boundary and checks

All HTTP downloads, redirects, headers, byte limits and account ownership remain in Dart. The native adapter receives only an application-generated local playlist/file list and a new absolute output path. It passes argument arrays to FFmpegKit and permits only `file,crypto` input protocols (`file` for FFprobe), so a remote reference inside even a local playlist cannot open HTTP/TCP. HLS extension checks allow generated segment filenames, while the Dart downloader controls all playlist contents.

The output `-t` is the presentation duration from the validated plan, so a final DASH fragment that extends past the presentation is clipped during stream copy. FFmpeg cuts in decode order; a B-frame tail may remain after this boundary. Positive video-duration tolerance is bounded by `(has_b_frames + 1) / avg_frame_rate` and capped at 500 ms; the MP4 container may extend to this maximum. Required audio and negative duration underruns retain the normal strict tolerance. No packet-dropping bitstream filter or re-encoding is used.

The adapter waits for each asynchronous native session's completion callback, checks its return code, probes the output with a second scoped session, and validates file size, MP4 container, required tracks and duration. Unknown muxed HLS audio is mapped optionally so silent videos succeed while present audio is retained. Explicit audio tracks are mandatory. Cancellation targets only the current session ID, waits for native completion, and removes an unverified temporary output. Output limits use FFmpeg `-fs` with 256 KiB packet/header overhead allowance inside the reserved output budget, plus final file-size verification.

Tests cover local-only argument boundaries, explicit split track maps, silent/optional audio, cancellation during mux and probe, native/probe failures, invalid/missing/short output, an existing output file and caller output cap. Synthetic real binary fixtures cover TS, split fMP4 init/media, silent video, unknown audio metadata and ordinary AES-128 with implicit IVs; no account or user-media requests are needed. Host FFmpeg tools stay outside the project app assets. Simulator runs and full native build results belong to the overall stream-save evidence, not to host-only validation.
