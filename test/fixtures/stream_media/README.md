# Synthetic complete-stream fixtures

These tiny media bytes were generated locally from FFmpeg lavfi `color=c=blue:s=64x64:r=10:d=1` and `sine=frequency=440:sample_rate=44100:duration=1`. There is no user media, account data or downloaded copyrighted media. The generated fixture content is dedicated to the public domain under CC0-1.0.

- `ts.m3u8` and two `.ts` segments contain 1 second of H.264 video and AAC audio.
- `video.m3u8`, `video-init.mp4` and two `.m4s` segments contain video only.
- `audio.m3u8`, `audio-init.mp4` and three `.m4s` segments contain AAC audio only (the last tiny segment is encoder padding).
- `aes.m3u8`, `key.key` and two encrypted TS segments exercise ordinary AES-128-CBC with implicit IVs derived from media sequence 42 and 43. The fixed fixture key is bytes `00` through `0f`; OpenSSL applies standard PKCS#7 padding.
- `boundary.mpd`, `boundary-init.mp4` and two `boundary-*.m4s` fragments contain four seconds of synthetic H.264 with two B-frames at 10 fps. The MPD presents three seconds, exercising a valid overlong final fragment. Copy remux clips this to three seconds plus the 200 ms reordered tail, rather than accepting the entire four seconds.
- The split fMP4 pair exercises DASH-style init + media staging and HLS `EXT-X-MAP`.

`../stream_media_fixture.dart` embeds the exact binary files for simulator integration tests without adding any app assets. `writeStreamMediaFixture(Directory)` writes the files to a test-owned temporary directory. The silent input reuses the video-only playlist.

Generation used an independently downloaded host-only FFmpeg 8.0 binary from [OSXExperts](https://www.osxexperts.net/). Its GPL-enabled encoder is a development tool only; no host executable or GPL codec is bundled in the app. The app uses the separately pinned LGPL minimal FFmpegKit plugin and only copies compressed streams.

The generation commands are retained in `/Users/yu/Documents/Codex/weibo-stream-evidence/fixture-generation.log`. Host tool binary SHA-256 values matched the publisher's page:

- ffmpeg: `df3f1e3facdc1ae0ad0bd898cdfb072fbc9641bf47b11f172844525a05db8d11`
- ffprobe: `5228e651e2bd67bb55819b27f6138351587b16d2b87446007bf35b7cf930d891`

For reproducible host validation, set `STREAM_TEST_FFMPEG` and `STREAM_TEST_FFPROBE` to local FFmpeg 8+ executables, then run `flutter test test/stream_muxer_test.dart test/stream_muxer_fixture_test.dart`. These optional host fixture tests skip when those variables are absent; simulator integration tests use the actual plugin instead.
