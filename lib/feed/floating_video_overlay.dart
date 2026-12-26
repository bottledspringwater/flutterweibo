/// In-app floating video player, system PiP and background playback control.
///
/// Implementation lives in `floating/`; this library keeps the public surface
/// stable for existing importers.
library;

export 'floating/floating_video_host.dart' show FloatingVideoHost;
export 'floating/floating_video_manager.dart' show FloatingVideoManager;
export 'floating/floating_video_session.dart'
    show FloatingVideoSession, syncVideoAudioMix;
