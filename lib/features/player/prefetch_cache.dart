import 'dart:io';

/// A completed file stays valid independently of the signed source URL.
/// Only the staged track and the file currently being played are retained.
class PrefetchCache {
  String? _key;
  File? _next;
  File? _playing;

  Future<void> clean(Directory root) async {
    final dir = Directory('${root.path}/flowly-prefetch');
    if (!await dir.exists()) return;
    await for (final file in dir.list(followLinks: false)) {
      if (file is File &&
          file.path != _next?.path &&
          file.path != _playing?.path) {
        await _remove(file);
      }
    }
  }

  Future<void> _remove(File? file) async {
    try {
      await file?.delete();
    } on FileSystemException {
      // An OS cache eviction is harmless.
    }
  }

  Future<bool> has(String key) async =>
      _key == key && _next != null && await _next!.exists();

  Future<void> put(String key, File file) async {
    final replaced = _next;
    _next = file;
    _key = key;
    if (replaced?.path != file.path) await _remove(replaced);
  }

  String? pathFor(String key) => key == _key ? _next?.path : null;

  String? take(String key) {
    if (_key != key) return null;
    _key = null;
    final path = _next?.path;
    _next = null;
    return path;
  }

  Future<void> playing(String? path) async {
    final previous = _playing;
    _playing = path == null ? null : File(path);
    if (previous?.path != path) await _remove(previous);
  }
}
