part of 'player_controller.dart';

class _DownloadHttpError extends HttpException {
  _DownloadHttpError(this.status)
    : super('Источник аудио вернул HTTP $status.');
  final int status;
}

/// One transfer may be watched by several playlists. Its progress survives
/// removal from the active map until every watcher has advanced its counter.
class _Transfer {
  _Transfer(this.playlistId, this.key, this.previous);

  final String key;
  final Future<void>? previous;
  File? staged;
  bool canResume = false;

  final String playlistId;
  final client = http.Client();
  final _cancel = Completer<void>();
  final finished = Completer<void>();
  late final Future<String> result;
  StreamIterator<List<int>>? body;
  double? progress;
  bool unknownLength = false;
  String stage = 'Поиск источника';

  bool get cancelled => _cancel.isCompleted;

  void stop() {
    if (cancelled) return;
    _cancel.complete();
    unawaited(body?.cancel());
    client.close();
  }

  void check() {
    if (cancelled) throw const DownloadCancelled();
  }

  // Shared source lookups may continue for playback. Release this consumer
  // immediately, without aborting another listener's lookup.
  Future<T> untilStopped<T>(Future<T> work) => Future.any([
    work,
    _cancel.future.then<T>((_) => throw const DownloadCancelled()),
  ]);
}

class _DownloadBatch {
  _DownloadBatch(this.total);
  final int total;
  int done = 0;
  _Transfer? current;
  bool cancelled = false;
  late final Future<List<String>> result;

  double? get fraction {
    final transfer = current;
    if (transfer?.unknownLength == true) return null;
    return (done + (transfer?.progress ?? 0)) / total;
  }
}

class _OfflineJob {
  _Transfer? current;
}

/// A successful HTTP response can still be an HTML error or an empty body.
/// Match the container promised by the resolver before publishing the file.
bool _audioHeader(List<int> prefix, String extension) {
  bool magic(int offset, String word) =>
      prefix.length >= offset + word.length &&
      String.fromCharCodes(prefix, offset, offset + word.length) == word;
  if (prefix.length < 16) return false;
  switch (extension) {
    case 'm4a':
      return magic(4, 'ftyp') || magic(4, 'styp');
    case 'webm':
      return prefix[0] == 0x1a &&
          prefix[1] == 0x45 &&
          prefix[2] == 0xdf &&
          prefix[3] == 0xa3;
    case 'mp3':
      return magic(0, 'ID3') || (prefix[0] == 0xff && prefix[1] & 0xe0 == 0xe0);
    case 'ogg':
      return magic(0, 'OggS');
    default:
      return false;
  }
}

Future<void> _writeAudio(
  http.StreamedResponse response,
  File staged,
  String extension, {
  _Transfer? transfer,
  _DownloadResume? resume,
  int? maxBytes,
  required Duration idleTimeout,
  required void Function(int received, int? total) onProgress,
}) async {
  final mime = response.headers['content-type']
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  if (mime != null &&
      !mime.startsWith('audio/') &&
      !const {
        'application/octet-stream',
        'binary/octet-stream',
        'application/ogg',
        'application/mp4',
        'video/mp4',
        'video/webm',
      }.contains(mime)) {
    await response.stream.listen(null).cancel();
    throw const FormatException('Источник вернул неподходящий тип файла.');
  }
  final total = resume?.total ?? response.contentLength;
  final prefix = resume == null ? <int>[] : await staged.openRead(0, 16).first;
  final overlap = resume?.overlap ?? const <int>[];
  var verified = 0;
  var received = resume?.offset ?? 0;
  final file = await staged.open(
    mode: resume == null ? FileMode.write : FileMode.append,
  );
  final body = StreamIterator<List<int>>(response.stream.timeout(idleTimeout));
  transfer?.body = body;
  try {
    transfer?.check();
    while (await body.moveNext()) {
      transfer?.check();
      var chunk = body.current;
      var skip = 0;
      while (verified < overlap.length && skip < chunk.length) {
        if (chunk[skip++] != overlap[verified++]) throw const _RangeMismatch();
      }
      if (skip > 0) chunk = chunk.sublist(skip);
      if (chunk.isEmpty) continue;
      received += chunk.length;
      if ((maxBytes != null && received > maxBytes) ||
          (total != null && received > total)) {
        throw const HttpException('Размер загрузки превышает лимит.');
      }
      if (prefix.length < 16) {
        prefix.addAll(chunk.take(16 - prefix.length));
        if (prefix.length == 16 && !_audioHeader(prefix, extension)) {
          throw const FormatException(
            'Источник вернул повреждённый аудиофайл.',
          );
        }
      }
      await file.writeFrom(chunk);
      transfer?.check();
      onProgress(received, total);
    }
    transfer?.check();
    if (received == 0 || (total != null && received != total)) {
      throw _InterruptedAudio(received, total);
    }
    if (!_audioHeader(prefix, extension)) {
      throw const FormatException('Неполный заголовок аудиофайла.');
    }
    await file.flush();
  } finally {
    transfer?.body = null;
    try {
      await body.cancel();
    } finally {
      await file.close();
    }
  }
  transfer?.check();
  if (transfer != null) await TrackFolder.validateAudio(staged);
}
