import 'public_listener_access.dart';

class PublicEvent {
  const PublicEvent({
    required this.id,
    required this.slug,
    required this.name,
    required this.description,
    this.speakerPasswordEnabled = false,
  });

  final String id;
  final String slug;
  final String name;
  final String description;
  final bool speakerPasswordEnabled;

  bool get speakerPasswordRequired => speakerPasswordEnabled;

  factory PublicEvent.fromJson(Map<String, dynamic> json) {
    return PublicEvent(
      id: (json['id'] ?? json['slug'] ?? '').toString(),
      slug: (json['slug'] ?? json['id'] ?? '').toString(),
      name: (json['title'] ?? json['name'] ?? 'ablaut').toString(),
      description: (json['description'] ??
              json['publicDescription'] ??
              json['location'] ??
              '')
          .toString(),
      speakerPasswordEnabled: json['speakerPasswordEnabled'] == true,
    );
  }
}

class PublicChannel {
  const PublicChannel({
    required this.id,
    required this.name,
    required this.slug,
    required this.languageCode,
    required this.languageLabel,
    required this.webrtcEnabled,
    required this.icecastFallbackUrl,
    required this.listenerTokenMode,
    this.speakerPageEnabled = true,
    this.speakerPasswordEnabled = false,
    this.transportStatus,
  });

  final String id;
  final String name;
  final String slug;
  final String languageCode;
  final String languageLabel;
  final bool webrtcEnabled;
  final String icecastFallbackUrl;
  final String listenerTokenMode;
  final bool speakerPageEnabled;
  final bool speakerPasswordEnabled;
  final String? transportStatus;

  bool get speakerPasswordRequired => speakerPasswordEnabled;
  bool get speakerPageAvailable => speakerPageEnabled;

  factory PublicChannel.fromJson(Map<String, dynamic> json) {
    return PublicChannel(
      id: (json['id'] ?? json['slug'] ?? '').toString(),
      name: (json['name'] ?? json['languageLabel'] ?? 'Audio').toString(),
      slug: (json['slug'] ?? json['id'] ?? '').toString(),
      languageCode: json['languageCode']?.toString() ?? '',
      languageLabel: json['languageLabel']?.toString() ?? '',
      webrtcEnabled: json['webrtcEnabled'] != false,
      icecastFallbackUrl: json['icecastFallbackUrl']?.toString() ?? '',
      listenerTokenMode: json['listenerTokenMode']?.toString() ?? '',
      speakerPageEnabled: json['speakerPageEnabled'] != false,
      speakerPasswordEnabled: json['speakerPasswordEnabled'] == true,
      transportStatus: json['transportStatus']?.toString(),
    );
  }
}

class PublicLiveKitContext {
  const PublicLiveKitContext({
    required this.roomName,
    required this.tokenEndpoint,
    required this.url,
  });

  final String roomName;
  final String tokenEndpoint;
  final String url;

  factory PublicLiveKitContext.fromJson(Map<String, dynamic> json) {
    return PublicLiveKitContext(
      roomName: json['roomName']?.toString() ?? '',
      tokenEndpoint: json['tokenEndpoint']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
    );
  }
}

class PublicChannelContext {
  const PublicChannelContext({
    required this.event,
    required this.channel,
    required this.livekit,
    required this.logoUrl,
    required this.access,
  });

  final PublicEvent event;
  final PublicChannel channel;
  final PublicLiveKitContext livekit;
  final String logoUrl;
  final PublicListenerAccess access;

  bool get speakerPasswordRequired =>
      event.speakerPasswordRequired || channel.speakerPasswordRequired;

  bool get speakerPageAvailable => channel.speakerPageAvailable;

  factory PublicChannelContext.fromJson(Map<String, dynamic> json) {
    return PublicChannelContext(
      event: PublicEvent.fromJson(_asStringKeyedMap(json['event'])),
      channel: PublicChannel.fromJson(_asStringKeyedMap(json['channel'])),
      livekit: PublicLiveKitContext.fromJson(_asStringKeyedMap(json['livekit'])),
      logoUrl: json['logoUrl']?.toString() ?? '',
      access: PublicListenerAccess.fromJson(
        json['access'] is Map ? _asStringKeyedMap(json['access']) : null,
      ),
    );
  }
}

Map<String, dynamic> _asStringKeyedMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }
  return const {};
}
