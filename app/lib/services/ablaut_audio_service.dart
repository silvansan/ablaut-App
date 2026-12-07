import 'dart:async';
import 'dart:developer' as developer;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'android_power_service.dart';
import 'livekit_playback_controller.dart';
import 'livekit_service.dart';
import 'stream_connection_service.dart';

/// Lock-screen and notification controls for WebRTC listening.
///
/// The app exists because WebRTC keeps playing with the screen off, which the
/// browser cannot do. This handler is what makes that true on Android and iOS:
/// it owns the audio session, the media notification and the wake lock, while
/// [LiveKitPlaybackController] owns the actual audio.
///
/// There is no local player here. Audio arrives over WebRTC, so the handler
/// never decodes or buffers anything itself; it mirrors the controller's state
/// into the notification and routes the notification's buttons back.
class AblautAudioService {
  AblautAudioService._();

  static final AblautAudioService instance = AblautAudioService._();

  AblautAudioHandler? _handler;
  final LiveKitPlaybackController webRtcController =
      LiveKitPlaybackController();

  AblautAudioHandler get handler {
    final handler = _handler;
    if (handler == null) {
      throw StateError('ablaut audio service has not been initialized.');
    }
    return handler;
  }

  Future<void> initialize() async {
    if (_handler != null) {
      return;
    }

    _handler = await AudioService.init<AblautAudioHandler>(
      builder: () => AblautAudioHandler(
        webRtcController: webRtcController,
      ),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.ablaut.mobile.playback',
        androidNotificationChannelName: 'ablaut playback',
        androidNotificationIcon: 'mipmap/ic_launcher',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  }
}

class AblautAudioHandler extends BaseAudioHandler {
  AblautAudioHandler({
    required LiveKitPlaybackController webRtcController,
    AndroidPowerService powerService = const AndroidPowerService(),
  })  : _webRtcController = webRtcController,
        _powerService = powerService {
    _configure();
  }

  static const _customActionMute = 'webrtc_mute';
  static const _customActionUnmute = 'webrtc_unmute';

  final LiveKitPlaybackController _webRtcController;
  final AndroidPowerService _powerService;

  StreamSubscription<LiveKitPlaybackSnapshot>? _webRtcSnapshotSubscription;
  StreamSubscription<void>? _becomingNoisySubscription;

  /// True once a session has put us in the notification shade, so that
  /// disconnecting can clear it again.
  bool _notificationActive = false;

  @override
  Future<void> play() async {
    if (!_webRtcController.hasActiveSession) {
      return;
    }

    await _powerService.requestPostNotificationsPermission();
    await _setKeepAlive(true);
    await _webRtcController.reconnectActiveSession();
  }

  @override
  Future<void> pause() async {
    await _webRtcController.disconnect(keepSession: true);
    await _setKeepAlive(false);
    _publishWebRtcNotification(_webRtcController.snapshot);
  }

  @override
  Future<void> stop() async {
    await _webRtcController.disconnect();
    await _setKeepAlive(false);
    _notificationActive = false;
    _publishIdleNotificationState();
    return super.stop();
  }

  /// The notification's mute button.
  @override
  Future<void> skipToPrevious() async {
    await _webRtcController.toggleMuted();
  }

  /// The notification's stop button.
  @override
  Future<void> skipToNext() async {
    await _webRtcController.disconnect();
    await _setKeepAlive(false);
    _notificationActive = false;
    _publishIdleNotificationState();
  }

  Future<void> dispose() async {
    await _webRtcSnapshotSubscription?.cancel();
    await _becomingNoisySubscription?.cancel();
  }

  Future<void> _configure() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _becomingNoisySubscription = session.becomingNoisyEventStream.listen(
      (_) {
        unawaited(_handleAudioBecomingNoisy());
      },
    );

    _webRtcSnapshotSubscription = _webRtcController.snapshots.listen(
      _publishWebRtcNotification,
    );
  }

  Future<void> _handleAudioBecomingNoisy() async {
    if (!_webRtcController.hasActiveSession) {
      return;
    }

    developer.log(
      'Audio output disconnected; pausing playback.',
      name: 'ablaut.Audio',
    );

    await _webRtcController.pauseForRouteChange();
    _publishWebRtcNotification(_webRtcController.snapshot);
  }

  Future<void> _setKeepAlive(bool enabled) async {
    try {
      if (enabled) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (error, stackTrace) {
      developer.log(
        'Wakelock update failed.',
        name: 'ablaut.Audio',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await _powerService.setWifiLockEnabled(enabled);
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case _customActionMute:
        await _webRtcController.setMuted(true);
        return null;
      case _customActionUnmute:
        await _webRtcController.setMuted(false);
        return null;
    }
    return super.customAction(name, extras);
  }

  void _publishWebRtcNotification(LiveKitPlaybackSnapshot snapshot) {
    final context = _webRtcController.activeChannelContext;
    final link = _webRtcController.activeLink;
    if (context == null || link == null) {
      if (_notificationActive) {
        _notificationActive = false;
        _publishIdleNotificationState();
      }
      return;
    }

    if (snapshot.phase == StreamConnectionPhase.idle && !_notificationActive) {
      return;
    }

    _notificationActive = true;

    unawaited(_powerService.requestPostNotificationsPermission());

    mediaItem.add(
      MediaItem(
        id: link.originalUrl.toString(),
        title: 'ablaut',
        album: context.event.name,
        artist: '${context.event.name} - ${context.channel.name}',
        extras: {
          'transport': 'webrtc',
          'server': link.serverUrl.toString(),
        },
      ),
    );

    playbackState.add(_webRtcPlaybackState(snapshot));
  }

  PlaybackState _webRtcPlaybackState(LiveKitPlaybackSnapshot snapshot) {
    final live = snapshot.connected ||
        snapshot.phase == StreamConnectionPhase.connecting ||
        snapshot.phase == StreamConnectionPhase.reconnecting;

    final controls = <MediaControl>[
      if (live) MediaControl.pause else MediaControl.play,
      _nativeMuteControl(snapshot.muted),
      const MediaControl(
        androidIcon: 'drawable/audio_service_stop',
        label: 'Stop',
        action: MediaAction.skipToNext,
      ),
    ];

    return PlaybackState(
      controls: controls,
      androidCompactActionIndices: const [0, 1],
      processingState: switch (snapshot.phase) {
        StreamConnectionPhase.connecting => AudioProcessingState.loading,
        StreamConnectionPhase.reconnecting => AudioProcessingState.buffering,
        StreamConnectionPhase.connected => AudioProcessingState.ready,
        StreamConnectionPhase.failed => AudioProcessingState.error,
        StreamConnectionPhase.idle => AudioProcessingState.ready,
      },
      playing: live,
    );
  }

  MediaControl _nativeMuteControl(bool muted) {
    return MediaControl(
      androidIcon: muted
          ? 'drawable/ic_notification_volume_up'
          : 'drawable/ic_notification_volume_off',
      label: muted ? 'Unmute' : 'Mute',
      action: MediaAction.skipToPrevious,
    );
  }

  void _publishIdleNotificationState() {
    playbackState.add(
      PlaybackState(
        controls: const [],
        processingState: AudioProcessingState.idle,
        playing: false,
      ),
    );
  }
}
