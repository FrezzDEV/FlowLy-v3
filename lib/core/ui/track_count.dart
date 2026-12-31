String trackCountLabel(int count) {
  final lastTwo = count % 100;
  final noun = lastTwo >= 11 && lastTwo <= 14
      ? 'треков'
      : switch (count % 10) {
          1 => 'трек',
          2 || 3 || 4 => 'трека',
          _ => 'треков',
        };
  return '$count $noun';
}
