import 'models.dart';
import 'radio_queue.dart';

bool sameRecording(PlayerTrack a, PlayerTrack b) {
  if (a.deezerId != null && b.deezerId != null) return a.deezerId == b.deezerId;
  if (a.videoId != null && b.videoId != null) return a.videoId == b.videoId;
  return a.title == b.title && a.artist == b.artist;
}

/// Queue edits never modify the list already exposed to the media session.
class QueueController {
  bool shuffled = false;
  List<PlayerTrack> _original = [];

  List<PlayerTrack> arrange(List<PlayerTrack> items, int current) {
    final prefix = items.take(current + 1);
    final tail = items.skip(current + 1).toList();
    if (shuffled) {
      _original = tail;
      return [...prefix, ...List.of(tail)..shuffle()];
    }
    final restored = _original
        .where((old) => tail.any((e) => sameRecording(e, old)))
        .toList();
    return [
      ...prefix,
      ...restored,
      ...tail.where((e) => !restored.any((old) => sameRecording(e, old))),
    ];
  }

  List<PlayerTrack> insert(
    List<PlayerTrack> items,
    PlayerTrack current,
    PlayerTrack next, {
    required bool first,
    required Set<String> manual,
  }) {
    final result = items.where((e) => !sameRecording(e, next)).toList();
    var index = result.indexWhere((e) => sameRecording(e, current));
    if (index < 0) {
      result.insert(0, current);
      index = 0;
    }
    index++;
    while (!first &&
        index < result.length &&
        manual.contains(trackTextKey(result[index]))) {
      index++;
    }
    result.insert(index, next);
    return result;
  }

  List<PlayerTrack>? move(
    List<PlayerTrack> items,
    int current,
    int from,
    int to,
  ) {
    if (from <= current || from >= items.length) return null;
    final index = (to > from ? to - 1 : to).clamp(
      current + 1,
      items.length - 1,
    );
    if (index == from) return null;
    final result = List.of(items);
    result.insert(index, result.removeAt(from));
    return result;
  }
}
