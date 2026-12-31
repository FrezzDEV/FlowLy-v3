part of 'player_controller.dart';

class _InterruptedAudio extends HttpException {
  _InterruptedAudio(int received, int? total)
    : super(
        'Загрузка аудио завершилась не полностью ($received из ${total ?? 0} байт).',
      );
}

class _RangeMismatch extends FormatException {
  const _RangeMismatch() : super('Источник изменил загружаемый файл.');
}

/// A checkpoint contains only representation metadata. The signed stream URL
/// is always resolved again, including after the process has restarted.
class _DownloadResume {
  _DownloadResume(this.offset, this.total, this.validator, this.overlap);
  final int offset;
  final int total;
  final String? validator;
  final List<int> overlap;
  int get start => offset - overlap.length;

  static File metadata(File file) => File('${file.path}.json');

  static Future<bool> fresh(File file) async =>
      await file.exists() &&
      await metadata(file).exists() &&
      DateTime.now().difference(await file.lastModified()) <
          const Duration(days: 1);

  static Future<void> discard(File file) async {
    for (final item in [metadata(file), file]) {
      if (await item.exists()) await item.delete();
    }
  }

  static String? _validator(Map<String, String> headers) {
    final tag = headers['etag'];
    if (tag != null && RegExp(r'^"[!#-~]{1,200}"$').hasMatch(tag)) return tag;
    final date = headers['last-modified'];
    if (date != null) {
      try {
        return HttpDate.format(HttpDate.parse(date));
      } on HttpException {
        return null;
      }
    }
    return null;
  }

  // The same upload can have several encodings of the same container.
  static String _variant(ResolvedAudioStream stream) {
    final query = Uri.parse(stream.url).queryParameters;
    return [
      stream.extension,
      for (final k in ['itag', 'lmt', 'clen'])
        if (RegExp(r'^\d{1,24}$').hasMatch(query[k] ?? '')) '$k=${query[k]}',
    ].join('/');
  }

  static Future<void> begin(
    File file,
    String candidate,
    ResolvedAudioStream stream,
    http.StreamedResponse response,
  ) async {
    await discard(file);
    if (response.contentLength == null ||
        response.contentLength! <= 16 ||
        response.headers['accept-ranges'] == 'none' ||
        (response.headers['content-encoding'] ?? 'identity') != 'identity') {
      return;
    }
    await metadata(file).writeAsString(
      jsonEncode({
        'candidate': candidate,
        'variant': _variant(stream),
        'total': response.contentLength,
        'validator': _validator(response.headers),
      }),
      flush: true,
    );
  }

  static Future<_DownloadResume?> read(
    File file,
    String candidate,
    ResolvedAudioStream stream,
  ) async {
    if (!await fresh(file)) return null;
    final offset = await file.length();
    if (offset < 16) return null;
    try {
      final data = jsonDecode(await metadata(file).readAsString());
      if (data is! Map ||
          data['candidate'] != candidate ||
          data['variant'] != _variant(stream)) {
        return null;
      }
      final total = data['total'];
      final validator = data['validator'];
      if (total is! int ||
          total <= offset ||
          (validator != null &&
              (validator is! String ||
                  _validator({'etag': validator, 'last-modified': validator}) !=
                      validator))) {
        return null;
      }
      final prefix = await file.openRead(0, 16).first;
      if (!_audioHeader(prefix, stream.extension)) return null;
      // Without a validator, verify the last 4 KiB before appending.
      if (validator == null && offset <= 4096) return null;
      final overlap = validator == null
          ? await file
                .openRead(offset - 4096, offset)
                .expand((chunk) => chunk)
                .toList()
          : const <int>[];
      return _DownloadResume(offset, total, validator, overlap);
    } on FormatException {
      return null;
    }
  }

  bool accepts(http.StreamedResponse response) {
    if (response.statusCode != 206) return false;
    final headers = response.headers;
    if ((headers['content-encoding'] ?? 'identity') != 'identity') return false;
    final tag = _validator(headers);
    if (validator != null && tag != null && tag != validator) return false;
    return headers['content-range'] == 'bytes $start-${total - 1}/$total' &&
        (response.contentLength == null ||
            response.contentLength == total - start);
  }
}
