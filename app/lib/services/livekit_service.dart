import 'dart:async';
import 'dart:developer' as developer;

import 'package:audio_session/audio_session.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';

import '../models/listener_link.dart';
import '../models/public_channel.dart';
import 'stream_connection_service.dart';
import 'ablaut_api_client.dart';

class LiveKitPlaybackSnapshot {
  const LiveKitPlaybackSnapshot({
    required this.phase,
    required this.connected,
    this.message,
    this.lastErrorDetail,
    this.livekitRoomConnected = false,
    this.muted = false,
  });

  final StreamConnectionPhase phase;
  final bool connected;
  final String? message;
  final String? lastErrorDetail;
  final bool livekitRoomConnected;
  final bool muted;

  LiveKitPlaybackSnapshot copyWith({
    StreamConnectionPhase? phase,
    bool? connected,
    String? message,
    String? lastErrorDetail,
    bool clearErrorDetail = false,
    bool clearMessage = false,
    bool? livekitRoomConnected,
    bool? muted,
  }) {
    return LiveKitPlaybackSnapshot(
      phase: phase ?? this.phase,
      connected: connected ?? this.connected,
      message: clearMessage ? null : (message ?? this.message),
      lastErrorDetail:
          clearErrorDetail ? null : (lastErrorDetail ?? this.lastErrorDetail),
      livekitRoomConnected: livekitRoomConnected ?? this.livekitRoomConnected,
      muted: muted ?? this.muted,
    );
  }
}

/// Lowest-latency LiveKit subscriber session for ablaut channels.
///
/// Background audio: LiveKit follows WebRTC's audio pipeline. Platforms may
/// suspend or mute WebRTC when backgrounded unless a foreground service
/// manages the session, which is what [AblautAudioHandler] is for. Behavior
/// here is **best-effort only**.
class LiveKitService {
  LiveKitService({AblautApiClient api = const AblautApiClient()})
      : _api = api;

  final AblautApiClient _api;

  StreamController<LiveKitPlaybackSnapshot>? _snapshotController;

  LiveKitPlaybackSnapshot _snapshot = const LiveKitPlaybackSnapshot(
    phase: StreamConnectionPhase.idle,
    connected: false,
    message: 'Tap play to join with WebRTC.',
  );

  Room? _room;
  CancelListenFunc? _cancelListen;
  bool _intentToDisconnect = false;
  bool _muted = false;
  Completer<void>? _connectCompleter;

  StreamController<RemoteVideoTrack?>? _videoController;
  RemoteVideoTrack? _videoTrack;

  /// Whether the stage camera is worth paying for right now.
  ///
  /// Only the screen can answer that, so [PlayerScreen] drives it from the app
  /// lifecycle. It starts true because a listener who has just tapped play is
  /// looking at the screen.
  bool _videoWanted = true;

  Stream<LiveKitPlaybackSnapshot> get snapshots {
    final c = _snapshotController ??=
        StreamController<LiveKitPlaybackSnapshot>.broadcast();
    return c.stream;
  }

  /// The stage camera track, or null when there is none or it is not wanted.
  Stream<RemoteVideoTrack?> get videoTracks {
    final c = _videoController ??=
        StreamController<RemoteVideoTrack?>.broadcast();
    return c.stream;
  }

  LiveKitPlaybackSnapshot get snapshot => _snapshot;

  RemoteVideoTrack? get videoTrack => _videoTrack;

  Future<void> connect({
    required ListenerLink link,
    required PublicChannelContext channelContext,
    String? listenerSessionToken,
    String? eventListenerSessionToken,
    String? roomNameOverride,
    String? participantIdentityOverride,
  }) async {
    if (_connectCompleter != null) {
      await _connectCompleter!.future;
    }

    await disconnect();

    final completer = Completer<void>();
    _connectCompleter = completer;

    try {
      _emit(
        _snapshot.copyWith(
          phase: StreamConnectionPhase.connecting,
          message: 'Connecting (WebRTC)...',
          connected: false,
          clearErrorDetail: true,
          livekitRoomConnected: false,
        ),
      );

      await _ensureAudioSession();
      _muted = false;
      final cred = await _api.fetchListenerToken(
        link: link,
        identity: participantIdentityOverride,
        listenerSessionToken: listenerSessionToken,
        eventListenerSessionToken: eventListenerSessionToken,
      );
      await _openRoom(link, channelContext, cred.url, cred.token);
    } on ApiException catch (e) {
      _emitFailed(e.message);
      rethrow;
    } catch (e, stack) {
      developer.log(
        'LiveKit connection failed.',
        name: 'ablaut.WebRTC',
        error: e,
        stackTrace: stack,
      );
      _emitFailed(_humanizeLiveKitError(e));
      rethrow;
    } finally {
      if (!completer.isCompleted) {
        completer.complete();
      }
      _connectCompleter = null;
    }
  }

  Future<void> disconnect({String? message}) async {
    _intentToDisconnect = true;
    try {
      await _shutdownRoomOnly();
      _snapshot = LiveKitPlaybackSnapshot(
        phase: StreamConnectionPhase.idle,
        connected: false,
        message: message ?? 'Tap play to join with WebRTC.',
        muted: _muted,
      );
      _broadcast();
    } catch (error, stack) {
      developer.log(
        'LiveKit teardown failed.',
        name: 'ablaut.WebRTC',
        error: error,
        stackTrace: stack,
      );
    } finally {
      _intentToDisconnect = false;
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _snapshotController?.close();
    _snapshotController = null;
    await _videoController?.close();
    _videoController = null;
  }

  /// Turns the stage camera subscription on or off.
  ///
  /// Audio is deliberately untouched: the whole point of the app is that the
  /// stream keeps playing with the screen off, and video is the only part worth
  /// dropping when nobody can see it. Unsubscribing is what stops the bytes —
  /// leaving the track subscribed and simply not drawing it would still cost
  /// the listener a gigabyte an hour on mobile data.
  Future<void> setVideoWanted(bool wanted) async {
    if (_videoWanted == wanted) {
      return;
    }

    _videoWanted = wanted;
    developer.log(
      wanted ? 'Stage video wanted.' : 'Stage video dropped.',
      name: 'ablaut.WebRTC',
    );

    await _applyVideoSubscription();
  }

  Future<void> setMuted(bool muted) async {
    if (_muted == muted) {
      return;
    }
    _muted = muted;
    await _applyMuteState();
    _emit(
      _snapshot.copyWith(
        muted: muted,
        message: muted ? 'Muted (WebRTC)' : 'Listening (WebRTC)',
      ),
    );
  }

  Future<void> toggleMuted() => setMuted(!_muted);

  Future<void> _openRoom(
    ListenerLink link,
    PublicChannelContext ctx,
    String url,
    String token,
  ) async {
    final room = Room();
    _room = room;
    await room.prepareConnection(url, token);

    final listener = room.createListener();
    _cancelListen = listener.listen(_handleLiveKitRoomEvent);

    await room.connect(
      url,
      token,
      connectOptions: const ConnectOptions(autoSubscribe: true),
      fastConnectOptions: FastConnectOptions(
        microphone: const TrackOption(enabled: false),
        camera: const TrackOption(enabled: false),
      ),
    );

    await _preferBluetoothOrSpeakerOutput();
    await _primeExisting(room);
    await _applyMuteState();

    final hasReceiver = remoteAudioPresent(room);

    final roomLabel = '${ctx.event.name} · ${ctx.channel.name}';
    final hostSuffix =
        link.serverUrl.hasAuthority ? ' · ${link.serverUrl.host}' : '';

    _emit(
      LiveKitPlaybackSnapshot(
        phase: StreamConnectionPhase.connected,
        connected: true,
        message: hasReceiver
            ? 'Listening (WebRTC) — $roomLabel$hostSuffix'
            : 'Connected via WebRTC — waiting for speaker — $roomLabel$hostSuffix',
        lastErrorDetail: null,
        livekitRoomConnected: true,
        muted: _muted,
      ),
    );
  }

  bool remoteAudioPresent(Room room) {
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        final t = pub.track;
        if (t is RemoteAudioTrack && t.kind == TrackType.AUDIO && t.isActive) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _ensureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  }

  Future<void> _preferBluetoothOrSpeakerOutput() async {
    try {
      await rtc.Helper.setSpeakerphoneOnButPreferBluetooth();
      developer.log(
        'Requested WebRTC audio route preference: Bluetooth, then speaker.',
        name: 'ablaut.WebRTC',
      );
    } catch (error, stackTrace) {
      developer.log(
        'Failed to set WebRTC audio route preference.',
        name: 'ablaut.WebRTC',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _tearDownListeners() async {
    await _cancelListen?.call();
    _cancelListen = null;
  }

  Future<void> _handleLiveKitRoomEvent(LiveKitEvent event) async {
    if (_room == null || _intentToDisconnect) {
      return;
    }
    final room = _room!;

    if (event is RoomReconnectingEvent) {
      _emit(
        _snapshot.copyWith(
          phase: StreamConnectionPhase.reconnecting,
          connected: false,
          message: 'Reconnecting (WebRTC)...',
        ),
      );
      return;
    }

    if (event is RoomReconnectedEvent) {
      final listening = remoteAudioPresent(room);
      _emit(
        _snapshot.copyWith(
          phase: StreamConnectionPhase.connected,
          connected: true,
          message: listening
              ? 'Listening (WebRTC)'
              : 'Connected via WebRTC — waiting for speaker',
        ),
      );
      return;
    }

    if (event is RoomDisconnectedEvent) {
      final reasonDetail = event.reason?.toString();
      if (!_intentToDisconnect) {
        final human = reasonDetail == null || reasonDetail.isEmpty
            ? 'WebRTC disconnected unexpectedly.'
            : 'WebRTC disconnected: $reasonDetail.';
        developer.log(human, name: 'ablaut.WebRTC');

        await _shutdownRoomOnly();
        _emitFailed(human);
      } else {
        await _shutdownRoomOnly();
      }

      return;
    }

    if (event is TrackUnsubscribedEvent) {
      if (event.publication.kind == TrackType.VIDEO) {
        _setVideoTrack(null);
      }

      return;
    }

    if (event is TrackSubscribedEvent) {
      developer.log(
        'Track subscribed: ${event.participant.identity} (${event.track.kind}).',
        name: 'ablaut.WebRTC',
      );

      final track = event.track;

      if (track is RemoteVideoTrack) {
        // Either show it or hand it straight back, depending on whether
        // anybody is looking at the screen.
        await _applyVideoSubscription();
        return;
      }

      await _bootstrapAudioTrack(track);

      if (_snapshot.livekitRoomConnected) {
        final hasAudio = remoteAudioPresent(room);
        _emit(
          _snapshot.copyWith(
            phase: StreamConnectionPhase.connected,
            connected: true,
            message: hasAudio
                ? 'Listening (WebRTC)'
                : 'Connected via WebRTC — waiting for speaker',
            muted: _muted,
          ),
        );
      }

      return;
    }

    if (event is TrackSubscriptionExceptionEvent) {
      final id = event.participant?.identity ?? 'unknown participant';
      final human = 'WebRTC subscribe failed ($id): ${event.reason}.';
      developer.log(human, name: 'ablaut.WebRTC');

      await _shutdownRoomOnly();
      _emitFailed(human);
    }
  }

  Future<void> _bootstrapAudioTrack(Track track) async {
    if (track is! RemoteAudioTrack) {
      return;
    }
    try {
      await _applyTrackMuteState(track);
    } catch (error, stackTrace) {
      developer.log(
        'Failed to update RemoteAudioTrack mute state.',
        name: 'ablaut.WebRTC',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _applyMuteState() async {
    final room = _room;
    if (room == null) {
      return;
    }
    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.audioTrackPublications) {
        final track = publication.track;
        if (track is RemoteAudioTrack) {
          await _applyTrackMuteState(track);
        }
      }
    }
  }

  Future<void> _applyTrackMuteState(RemoteAudioTrack track) async {
    if (!track.isActive) {
      await track.start();
    }
    if (_muted) {
      await track.disable();
    } else {
      await track.enable();
    }
  }

  Future<void> _primeExisting(Room room) async {
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        final t = pub.track;
        if (t is RemoteAudioTrack) {
          await _bootstrapAudioTrack(t);
        }
      }
    }

    await _applyVideoSubscription();
  }

  /// Brings every stage camera publication in line with [_videoWanted].
  ///
  /// The room connects with autoSubscribe, so the camera arrives whether or not
  /// it is wanted and the server keeps sending until it is told to stop.
  Future<void> _applyVideoSubscription() async {
    final room = _room;

    if (room == null) {
      return;
    }

    RemoteVideoTrack? found;

    for (final participant in room.remoteParticipants.values) {
      for (final publication in participant.videoTrackPublications) {
        try {
          if (_videoWanted) {
            if (!publication.subscribed) {
              await publication.subscribe();
            }

            final track = publication.track;

            if (track is RemoteVideoTrack) {
              found ??= track;
            }
          } else if (publication.subscribed) {
            await publication.unsubscribe();
          }
        } catch (error, stackTrace) {
          developer.log(
            'Failed to change stage video subscription.',
            name: 'ablaut.WebRTC',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }

    _setVideoTrack(_videoWanted ? found : null);
  }

  void _setVideoTrack(RemoteVideoTrack? track) {
    if (_videoTrack == track) {
      return;
    }

    _videoTrack = track;
    _videoController?.add(track);
  }

  String _humanizeLiveKitError(Object error) {
    if (error is ApiException) {
      return error.message;
    }
    if (error is LiveKitException) {
      return error.message;
    }
    return error.toString();
  }

  void _emitFailed(String detail) {
    _snapshot = LiveKitPlaybackSnapshot(
      phase: StreamConnectionPhase.failed,
      connected: false,
      livekitRoomConnected: false,
      message: 'WebRTC connection failed.',
      lastErrorDetail: detail,
      muted: _muted,
    );
    _broadcast();
  }

  void _broadcast() {
    _snapshotController?.add(_snapshot);
  }

  void _emit(LiveKitPlaybackSnapshot next) {
    _snapshot = next;
    _broadcast();
  }

  Future<void> _shutdownRoomOnly() async {
    await _tearDownListeners();
    _setVideoTrack(null);
    final room = _room;
    if (room == null) {
      return;
    }
    try {
      await room.disconnect();
      await room.dispose();
    } catch (_) {
      //
    }
    _room = null;
  }
}
