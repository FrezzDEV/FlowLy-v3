import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/providers/catalog_streams.dart';
import '../../core/version.dart';
import 'models.dart';

/// Only catalog metadata and typed error fields cross the network boundary.
/// A signed URL, exception message or stack trace can contain credentials.
class PlaybackDiagnostics {
  static const _channel = MethodChannel('flowly/playback_diagnostics');
  final _recent = <(String, String, String, String, String, int?), DateTime>{};
  static final _sensitive = RegExp(
    r'[a-z][a-z0-9+.\-]*://|www\.|\b(?:bearer|oauth)\s+|(?:token|signature|api_key)\s*=|[A-Za-z0-9_-]{40,}|[\x00-\x1f\x7f-\x9f\u2028\u2029]',
    caseSensitive: false,
  );

  static String _label(String value) {
    if (_sensitive.hasMatch(value)) return '[redacted]';
    final text = value.trim();
    return text.isEmpty
        ? '[unknown]'
        : String.fromCharCodes(text.runes.take(160));
  }

  static String source(String candidate) =>
      Catalog.fromCandidate(candidate)?.name ??
      (candidate.startsWith('audius:') ? 'audius' : 'youtube_music');

  Future<Map<String, dynamic>> _nativeError() async {
    try {
      return await _channel
              .invokeMapMethod<String, dynamic>('takeError')
              .timeout(const Duration(milliseconds: 500)) ??
          {};
    } on Object {
      return {};
    }
  }

  Future<void> report(
    PlayerTrack track,
    String provider,
    String stage,
    Object error, {
    String? reason,
  }) async {
    if (error is PlayerInterruptedException) return;
    final now = DateTime.now().toUtc();
    try {
      final native = error is PlayerException
          ? await _nativeError()
          : const <String, dynamic>{};
      final status = switch (error) {
        FlowLyApiException() => error.statusCode,
        CatalogUnavailable() => error.statusCode,
        _ => native['http_status'] as int?,
      };
      final hasStatus = status != null && status >= 400 && status <= 599;
      final detail =
          reason ??
          (hasStatus
              ? 'http'
              : switch (error) {
                  PlayerException() => switch (native['reason']) {
                    'tls' => 'tls',
                    'dns' => 'dns',
                    'timeout' => 'timeout',
                    _ => 'player',
                  },
                  TimeoutException() => 'timeout',
                  HandshakeException() => 'tls',
                  SocketException() || http.ClientException() => 'network',
                  CatalogUnavailable() => 'unavailable',
                  PlatformException(code: 'NEWPIPE_TIMEOUT') => 'timeout',
                  PlatformException() => 'resolver',
                  _ => 'unknown',
                });
      final artist = _label(track.artist);
      final title = _label(track.title);
      final key = (artist, title, provider, stage, detail, status);
      _recent.removeWhere((_, time) => now.difference(time).inSeconds >= 60);
      if (_recent.containsKey(key) || _recent.length >= 12) return;
      _recent[key] = now;

      final uri = Uri.parse(
        '${FlowLyApiService.communityBase}/playback/errors',
      );
      if (uri.scheme != 'https' || uri.userInfo.isNotEmpty) return;
      final exoName = native['exo_name'];
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(
          jsonEncode({
            'occurred_at': now.toIso8601String(),
            'version': flowLyVersion,
            'artist': artist,
            'title': title,
            'provider': provider,
            'stage': stage,
            'reason': detail,
            if (hasStatus) 'http_status': status,
            if (error is PlayerException) 'player_code': error.code,
            if (native['exo_code'] is int) 'exo_code': native['exo_code'],
            if (exoName is String &&
                RegExp(r'^ERROR_CODE_[A-Z0-9_]{1,79}$').hasMatch(exoName))
              'exo_name': exoName,
          }),
        );
      final client = http.Client();
      try {
        final response = await client
            .send(request)
            .timeout(const Duration(seconds: 45));
        await response.stream.drain<void>().timeout(const Duration(seconds: 5));
      } finally {
        client.close();
      }
    } on Object {
      // Diagnostics must never interrupt playback or recursively report errors.
    }
  }
}
