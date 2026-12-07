import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ablaut_app/models/event_directory.dart';
import 'package:ablaut_app/models/public_channel.dart';

void main() {
  test('parses shared public listener channel fixture', () async {
    final fixture = await _readFixture('public_listen_channel.fixture.json');
    final context = PublicChannelContext.fromJson(fixture);

    expect(context.event.slug, 'contract-event');
    expect(context.channel.slug, 'en');
    expect(context.channel.webrtcEnabled, isTrue);
    expect(context.livekit.tokenEndpoint, '/api/livekit/listener-token');
    expect(context.access.verifyPasswordEndpoint, '/api/listener/verify-password');
  });

  test('parses event directory fixture fields used by the app', () async {
    final fixture = await _readFixture('public_listen_event_directory.fixture.json');
    final directory = EventDirectoryContext.fromJson(fixture);

    expect(directory.eventSlug, 'contract-event');
    expect(directory.channels, isNotEmpty);
    expect(directory.access.verifyPasswordEndpoint, '/api/listener/verify-password');
  });

  test('parses shared public speaker channel fixture', () async {
    final fixture = await _readFixture('public_speak_channel.fixture.json');
    final context = PublicChannelContext.fromJson(fixture);

    expect(context.event.slug, 'contract-event');
    expect(context.channel.slug, 'en');
    expect(context.livekit.tokenEndpoint, '/api/livekit/speaker-token');
    expect(context.speakerPageAvailable, isTrue);
    expect(context.speakerPasswordRequired, isFalse);
  });
}

Future<Map<String, dynamic>> _readFixture(String name) async {
  final file = File('test/fixtures/$name');
  final raw = await file.readAsString();
  return jsonDecode(raw) as Map<String, dynamic>;
}
