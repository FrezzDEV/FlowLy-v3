import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

typedef TrackRow = ({String group, String id, int position, String payload});
typedef _RowKey = (String, String);

/// Version 1 entries remain readable until the first successful atomic rewrite.
class LibraryStore extends GeneratedDatabase {
  LibraryStore(super.executor);

  static Future<LibraryStore>? _ready;
  static LibraryStore? injected;
  static Future<LibraryStore> getInstance() async {
    if (injected != null) return injected!;
    try {
      return await (_ready ??= _open());
    } catch (_) {
      _ready = null;
      rethrow;
    }
  }

  static Future<LibraryStore> _open() async {
    final root = await getApplicationSupportDirectory();
    final store = LibraryStore(
      NativeDatabase.createInBackground(File('${root.path}/library-v3.sqlite')),
    );
    await store.load();
    return store;
  }

  @override
  int get schemaVersion => 2;
  Future<void> _createTracks() => customStatement(
    'CREATE TABLE library_tracks (name TEXT NOT NULL, bucket TEXT NOT NULL, '
    'track_id TEXT NOT NULL, position INTEGER NOT NULL, payload TEXT NOT NULL, '
    'PRIMARY KEY(name,bucket,track_id))',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (_, from, to) async {
      if (from < 2) await _createTracks();
    },
    onCreate: (_) async {
      await _createTracks();
      await customStatement(
        'CREATE TABLE collections (name TEXT PRIMARY KEY, is_list INTEGER NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE entries (name TEXT NOT NULL, position INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(name,position))',
      );
    },
  );

  final _tracks = <String, Map<_RowKey, TrackRow>>{};
  final _committed = <String, Map<_RowKey, TrackRow>>{};
  final _values = <String, String>{};
  Future<void> _writes = Future.value();

  Future<void> load() async {
    final records = await customSelect(
      'SELECT * FROM library_tracks ORDER BY name,position',
    ).get();
    for (final r in records) {
      final row = (
        group: r.read<String>('bucket'),
        id: r.read<String>('track_id'),
        position: r.read<int>('position'),
        payload: r.read<String>('payload'),
      );
      (_tracks[r.read<String>('name')] ??= {})[(row.group, row.id)] = row;
    }
    _committed.addAll(_tracks);
    final rows = await customSelect(
      'SELECT c.name,c.is_list,e.payload FROM collections c LEFT JOIN entries e ON e.name=c.name ORDER BY c.name,e.position',
    ).get();
    final lists = <String, List<Object?>>{};
    for (final row in rows) {
      final key = row.read<String>('name');
      if (row.read<int>('is_list') == 2) {
        _committed[key] = _tracks[key] ??= {};
        continue;
      }
      final value = row.readNullable<String>('payload');
      if (row.read<int>('is_list') == 1) {
        final list = lists.putIfAbsent(key, () => []);
        if (value != null) list.add(jsonDecode(value));
      } else if (value != null) {
        _values[key] = value;
      }
    }
    lists.forEach((key, value) => _values[key] = jsonEncode(value));
  }

  String? getString(String key) {
    final rows = _tracks[key];
    if (rows == null) return _values[key];
    final groups = <String, List<String>>{};
    final headers = <TrackRow>[];
    for (final row in rows.values) {
      if (row.group.isEmpty) {
        headers.add(row);
      } else {
        (groups[row.group] ??= []).add(row.payload);
      }
    }
    if (headers.isEmpty) return '[${(groups['history'] ?? []).join(',')}]';
    return '[${headers.map((h) => '${h.payload.substring(0, h.payload.length - 1)},"tracks":[${(groups[h.id] ?? []).join(',')}]}').join(',')}]';
  }

  Future<void> saveTracks(String key, Iterable<TrackRow> records) {
    final next = <_RowKey, TrackRow>{
      for (final row in records) (row.group, row.id): row,
    };
    _tracks[key] = next;
    _values.remove(key);
    final op = _writes.then((_) async {
      final before = _committed[key];
      final deleted =
          before?.keys.where((k) => !next.containsKey(k)).toList() ?? [];
      final modified = next.keys.where((k) => before?[k] != next[k]).toList();
      if (before != null && deleted.isEmpty && modified.isEmpty) return;
      await transaction(() async {
        if (before == null) {
          await customStatement(
            'INSERT OR REPLACE INTO collections VALUES (?,2)',
            [key],
          );
          await customStatement('DELETE FROM entries WHERE name=?', [key]);
        }
        await batch((b) {
          for (final k in deleted) {
            b.customStatement(
              'DELETE FROM library_tracks WHERE name=? AND bucket=? AND track_id=?',
              [key, k.$1, k.$2],
            );
          }
          for (final k in modified) {
            final row = next[k]!;
            if (before?[k]?.payload == row.payload) {
              b.customStatement(
                'UPDATE library_tracks SET position=? WHERE name=? AND bucket=? AND track_id=?',
                [row.position, key, k.$1, k.$2],
              );
            } else {
              b.customStatement(
                'INSERT OR REPLACE INTO library_tracks VALUES (?,?,?,?,?)',
                [key, k.$1, k.$2, row.position, row.payload],
              );
            }
          }
        });
      });
      _committed[key] = next;
    });
    _writes = op.catchError((Object _) {});
    return op;
  }

  List<String>? getStringList(String key) => _values[key] == null
      ? null
      : (jsonDecode(_values[key]!) as List).cast<String>();

  Future<void> setStringList(String key, List<String> values) =>
      setString(key, jsonEncode(values));

  Future<void> setString(String key, String value) {
    _tracks.remove(key);
    _values[key] = value;
    final op = _writes
        .then(
          (_) => transaction(() async {
            if (_committed.containsKey(key)) {
              await customStatement('DELETE FROM library_tracks WHERE name=?', [
                key,
              ]);
            }
            Object? decoded;
            if (value.startsWith('[')) {
              try {
                decoded = jsonDecode(value);
              } on FormatException {
                /* recovery copy */
              }
            }
            final items = decoded is List ? decoded.map(jsonEncode) : [value];
            await customStatement(
              'INSERT OR REPLACE INTO collections VALUES (?,?)',
              [key, decoded is List ? 1 : 0],
            );
            await customStatement('DELETE FROM entries WHERE name=?', [key]);
            await batch((b) {
              var position = 0;
              for (final item in items) {
                b.customStatement('INSERT INTO entries VALUES (?,?,?)', [
                  key,
                  position++,
                  item,
                ]);
              }
            });
          }),
        )
        .then<void>((_) {
          _committed.remove(key);
        });
    _writes = op.catchError((Object _) {});
    return op;
  }
}
