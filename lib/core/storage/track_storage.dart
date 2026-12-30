import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Files saved in app storage keep their original filesystem paths. Android
/// documents use their full content URI, including the grant to their tree.
class TrackFolder {
  const TrackFolder._(this.uri, this.label);
  static const internal = TrackFolder._(null, 'В приложении');
  static const _key = 'flowly.downloads.tree.v1';
  static const _channel = MethodChannel('com.frezzdev.flowly/track-storage');

  final String? uri;
  final String label;

  static Future<TrackFolder> current() async {
    final data = (await SharedPreferences.getInstance()).getStringList(_key);
    if (data == null || data.length != 2 || !isDocument(data.first)) {
      return internal;
    }
    return TrackFolder._(data.first, data.last);
  }

  static Future<TrackFolder?> choose() async {
    final result = await _channel.invokeMapMethod<String, String>('choose');
    if (result == null) return null;
    final uri = result['uri'];
    if (uri == null || !isDocument(uri)) throw const FormatException();
    return TrackFolder._(uri, result['label'] ?? 'Выбранная папка');
  }

  Future<void> select() async {
    final prefs = await SharedPreferences.getInstance();
    final ok = uri == null
        ? await prefs.remove(_key)
        : await prefs.setStringList(_key, [uri!, label]);
    if (!ok) throw StateError('Не удалось сохранить папку.');
  }

  static bool isDocument(String path) => path.startsWith('content://');

  static Future<bool> readable(String path) async {
    try {
      if (isDocument(path)) {
        return await _channel.invokeMethod<bool>('readable', {'uri': path}) ??
            false;
      }
      return await File(path).length() > 0;
    } catch (_) {
      return false;
    }
  }

  static Future<void> validateAudio(File staged) async {
    if (!Platform.isAndroid) return;
    final audio = await _channel.invokeMethod<bool>('audio', {
      'source': staged.path,
    });
    if (audio != true) {
      throw const FormatException('Аудиодорожка не найдена.');
    }
  }

  static Future<int?> size(String path) async {
    try {
      if (isDocument(path)) {
        return await _channel.invokeMethod<int>('size', {'uri': path});
      }
      return await File(path).length();
    } catch (_) {
      return null;
    }
  }

  static Future<void> remove(String path) async {
    if (isDocument(path)) {
      await _channel.invokeMethod<void>('remove', {'uri': path});
    } else {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  Future<String> publish(File staged, String title, String extension) async {
    final safe = title.replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|]'), '_').trim();
    final base = String.fromCharCodes(safe.runes.take(60));
    final path = await _channel.invokeMethod<String>('save', {
      'uri': uri,
      'name': '${base.isEmpty ? "FlowLy" : base}.$extension',
      'source': staged.path,
    });
    if (path == null || !isDocument(path)) throw const FileSystemException();
    return path;
  }
}

class TrackFolderException implements Exception {
  const TrackFolderException();
  @override
  String toString() =>
      'Не удалось записать трек. Проверьте папку в настройках «Офлайн».';
}
