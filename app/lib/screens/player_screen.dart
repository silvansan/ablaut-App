import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
// Narrowed on purpose: livekit_client exports ConnectionState, which collides
// with the one from material.dart.
import 'package:livekit_client/livekit_client.dart'
    show RemoteVideoTrack, VideoTrackRenderer, VideoViewFit;

import '../models/listener_link.dart';
import '../models/public_channel.dart';
import '../services/android_power_service.dart';
import '../services/favorites_service.dart';
import '../services/livekit_playback_controller.dart';
import '../services/livekit_service.dart';
import '../services/stream_connection_service.dart';
import '../services/ablaut_audio_service.dart';
import '../services/listener_session_coordinator.dart';
import '../services/ablaut_api_client.dart';
import '../widgets/share_channel_qr_sheet.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.link,
    required this.channelContext,
    this.listenerSessionToken,
    this.eventListenerSessionToken,
  });

  final ListenerLink link;
  final PublicChannelContext channelContext;
  final String? listenerSessionToken;
  final String? eventListenerSessionToken;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver {
  final _powerService = const AndroidPowerService();
  final _favoritesService = const FavoritesService();
  final _sessionCoordinator = const ListenerSessionCoordinator();
  late String? _listenerSessionToken;
  late final LiveKitPlaybackController _webRtcController;

  StreamSubscription<LiveKitPlaybackSnapshot>? _webrtcSnapshots;
  StreamSubscription<RemoteVideoTrack?>? _videoTracks;

  late LiveKitPlaybackSnapshot _webrtcSnap;

  RemoteVideoTrack? _videoTrack;

  bool _webrtcBusy = false;
  bool _batteryOptimizationIgnored = true;
  bool _savingFavorite = false;
  bool _favoriteSaved = false;
  bool _allowPop = false;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenerSessionToken = widget.listenerSessionToken;
    _webRtcController = AblautAudioService.instance.webRtcController;

    _webrtcSnapshots = _webRtcController.snapshots.listen((snapshot) {
      if (!mounted) {
        return;
      }
      setState(() => _webrtcSnap = snapshot);
    });
    _webrtcSnap = _webRtcController.snapshot;

    _videoTracks = _webRtcController.videoTracks.listen((track) {
      if (!mounted) {
        return;
      }
      setState(() => _videoTrack = track);
    });
    _videoTrack = _webRtcController.videoTrack;

    _checkBatteryOptimization(showPrompt: true);
    _loadFavoriteState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _webrtcSnapshots?.cancel();
    _videoTracks?.cancel();
    unawaited(_webRtcController.disconnect());
    super.dispose();
  }

  /// Keeps the stage camera off whenever nobody can see it.
  ///
  /// Audio carries on regardless — that is the point of the app. Only `resumed`
  /// counts as visible, and `inactive` is deliberately ignored: it fires for
  /// transient things like the notification shade or an incoming call, and
  /// re-subscribing a camera on each of those would cost more than it saves.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(_webRtcController.setVideoWanted(true));
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(_webRtcController.setVideoWanted(false));
      case AppLifecycleState.inactive:
        break;
    }
  }

  Future<void> _loadFavoriteState() async {
    final saved = await _favoritesService.isSavedUrl(_listenerUrl);
    if (mounted) {
      setState(() => _favoriteSaved = saved);
    }
  }

  Future<void> _saveFavorite() async {
    if (_favoriteSaved || _savingFavorite) {
      return;
    }
    setState(() => _savingFavorite = true);
    try {
      await _favoritesService.addFavorite(
        name:
            '${widget.channelContext.event.name} - ${widget.channelContext.channel.name}',
        url: _listenerUrl,
        listenerPasswordRequired:
            widget.channelContext.access.listenerPasswordRequired,
        listenerSessionToken: _listenerSessionToken,
      );
      if (!mounted) {
        return;
      }
      setState(() => _favoriteSaved = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved to favorites')),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save favorite: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _savingFavorite = false);
      }
    }
  }

  Future<bool> _confirmLeaveChannel() async {
    final now = DateTime.now();
    final lastPressed = _lastBackPressedAt;
    if (lastPressed != null &&
        now.difference(lastPressed) < const Duration(seconds: 2)) {
      return true;
    }

    _lastBackPressedAt = now;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Press back again to leave this channel')),
    );
    return false;
  }

  Future<void> _handleAppBarBack() async {
    if (await _confirmLeaveChannel()) {
      _leaveChannel();
    }
  }

  void _leaveChannel() {
    if (!mounted) {
      return;
    }
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        Navigator.of(context).pop();
      }
    });
  }

  Future<void> _toggleWebRtcPlayback() async {
    if (_webrtcBusy) {
      return;
    }
    if (_webrtcSnap.connected) {
      setState(() => _webrtcBusy = true);
      try {
        await _webRtcController.disconnect(keepSession: true);
      } finally {
        if (mounted) {
          setState(() => _webrtcBusy = false);
        }
      }
      return;
    }

    setState(() => _webrtcBusy = true);
    try {
      await _powerService.requestPostNotificationsPermission();
      await _connectWebRtc();
    } on ApiException catch (e) {
      if (e.statusCode == 403 &&
          widget.channelContext.access.listenerPasswordRequired) {
        try {
          await _favoritesService.clearListenerSession(_listenerUrl);
          if (!context.mounted) {
            return;
          }
          final refreshed = await _sessionCoordinator.resolveSessionToken(
            context: context,
            link: widget.link,
            channelContext: widget.channelContext,
            persistForFavorite: true,
          );
          if (!context.mounted) {
            return;
          }
          setState(() => _listenerSessionToken = refreshed);
          _webRtcController.updateListenerSessionToken(refreshed);
          await _connectWebRtc();
          return;
        } on ListenerAccessException catch (accessError) {
          if (!context.mounted) {
            return;
          }
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(accessError.message)),
          );
          return;
        }
      }
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (error, stackTrace) {
      developer.log(
        'WebRTC did not start.',
        name: 'ablaut.UI',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (mounted) {
        setState(() => _webrtcBusy = false);
      }
    }
  }

  Future<void> _connectWebRtc() {
    return _webRtcController.connect(
      link: widget.link,
      channelContext: widget.channelContext,
      listenerSessionToken: _listenerSessionToken,
      eventListenerSessionToken: widget.eventListenerSessionToken,
    );
  }

  Future<void> _toggleWebRtcMute() async {
    await _webRtcController.toggleMuted();
  }

  Future<void> _checkBatteryOptimization({required bool showPrompt}) async {
    final ignored = await _powerService.isBatteryOptimizationIgnored();
    if (!mounted) {
      return;
    }
    setState(() => _batteryOptimizationIgnored = ignored);
    if (!ignored && showPrompt) {
      await _showBatteryOptimizationDialog();
    }
  }

  Future<void> _showBatteryOptimizationDialog() async {
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Keep audio playing'),
          content: const Text(
            'To keep audio playing while your screen is off, please allow ablaut to ignore battery optimizations.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await _powerService.requestIgnoreBatteryOptimizations();
                if (mounted) {
                  await _checkBatteryOptimization(showPrompt: false);
                }
              },
              child: const Text('Allow'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openBatterySettings() async {
    await _powerService.openBatterySettings();
    if (mounted) {
      await _checkBatteryOptimization(showPrompt: false);
    }
  }

  String get _primaryStatusLine {
    return _webrtcSnap.message ?? _webrtcSnap.lastErrorDetail ?? 'Ready to listen.';
  }

  bool get _playDisabled {
    return _webrtcBusy ||
        _webrtcSnap.phase == StreamConnectionPhase.connecting ||
        _webrtcSnap.phase == StreamConnectionPhase.reconnecting;
  }

  bool get _webrtcPlayIconOn {
    return _webrtcSnap.connected;
  }

  String get _listenerUrl => widget.link.listenUrl;

  @override
  Widget build(BuildContext context) {
    final event = widget.channelContext.event;
    final channel = widget.channelContext.channel;

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          return;
        }
        if (await _confirmLeaveChannel()) {
          _leaveChannel();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () {
              unawaited(_handleAppBarBack());
            },
          ),
          title: const Text('Listen'),
          actions: [
            IconButton(
              tooltip: 'Share listener QR',
              onPressed: () {
                unawaited(
                  showShareChannelQrSheet(
                    context: context,
                    link: widget.link,
                    eventName: event.name,
                    channelName: channel.name,
                  ),
                );
              },
              icon: const Icon(Icons.qr_code_2_rounded),
            ),
            IconButton(
              onPressed: (_favoriteSaved || _savingFavorite)
                  ? null
                  : () {
                      unawaited(_saveFavorite());
                    },
              tooltip: _favoriteSaved ? 'Saved' : 'Save favorite',
              icon: _savingFavorite
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _favoriteSaved
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                    ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(event.name, style: Theme.of(context).textTheme.headlineSmall),
            if (event.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(event.description),
            ],
            const SizedBox(height: 16),
            if (_videoTrack != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ColoredBox(
                    color: Colors.black,
                    child: VideoTrackRenderer(
                      _videoTrack!,
                      fit: VideoViewFit.contain,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Video stops while the screen is off, so only the audio keeps '
                'using data.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 18),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      channel.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(_primaryStatusLine),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: (_favoriteSaved || _savingFavorite)
                          ? null
                          : () {
                              unawaited(_saveFavorite());
                            },
                      icon: Icon(
                        _favoriteSaved
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                      label: Text(_favoriteSaved ? 'Saved' : 'Save favorite'),
                    ),
                    if (_webrtcSnap.phase == StreamConnectionPhase.failed &&
                        (_webrtcSnap.lastErrorDetail ?? '').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _webrtcSnap.lastErrorDetail!,
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (!_batteryOptimizationIgnored) ...[
                      const SizedBox(height: 12),
                      Material(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Battery optimization is still enabled. Audio may stop when the screen turns off.',
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onErrorContainer,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.tonalIcon(
                                    onPressed: _showBatteryOptimizationDialog,
                                    icon: const Icon(Icons.battery_saver),
                                    label:
                                        const Text('Allow optimization bypass'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _openBatterySettings,
                                    icon: const Icon(Icons.settings),
                                    label: const Text('Open Battery Settings'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _phaseLabel(_webrtcSnap.phase),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: _playDisabled ? null : _toggleWebRtcPlayback,
                            icon: Icon(
                              _webrtcPlayIconOn
                                  ? Icons.pause
                                  : Icons.play_arrow,
                            ),
                            label: Text(
                                _webrtcPlayIconOn ? 'Pause' : 'Play'),
                          ),
                          if (_webrtcSnap.livekitRoomConnected) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _webrtcBusy ? null : _toggleWebRtcMute,
                              icon: Icon(
                                _webrtcSnap.muted
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                              ),
                              label:
                                  Text(_webrtcSnap.muted ? 'Unmute' : 'Mute'),
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _webrtcBusy
                          ? null
                          : () async {
                              await _webRtcController.disconnect(
                                keepSession: true,
                              );
                              await _toggleWebRtcPlayback();
                            },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reconnect'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _listenerUrl,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  String _phaseLabel(StreamConnectionPhase phase) {
    return switch (phase) {
      StreamConnectionPhase.idle => 'Idle',
      StreamConnectionPhase.connecting => 'Connecting',
      StreamConnectionPhase.connected => 'Connected',
      StreamConnectionPhase.reconnecting => 'Reconnecting',
      StreamConnectionPhase.failed => 'Failed',
    };
  }
}
