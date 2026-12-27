import 'package:flowly/features/settings/artist_grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('artist picker preserves choices, ranks searches and deduplicates', () {
    final rows = suggestedArtists(
      chosen: [{'name': 'A'}],
      trending: [{'name': 'a'}, {'name': 'B'}],
      searches: [
        {'name': 'C', 'opens': 1},
        {'name': 'D', 'opens': 4},
        {'name': 'From player', 'opens': 0},
      ],
      popular: [{'name': ' b '}, {'name': 'E'}],
      history: const [],
    );
    expect(rows.map((row) => row['name']), ['A', 'B', 'D', 'C', 'E']);
  });
}
