import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

/// Ordered collections are replaced atomically. No reads from pre-v3 storage.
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
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement(
        'CREATE TABLE collections (name TEXT PRIMARY KEY, is_list INTEGER NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE entries (name TEXT NOT NULL, position INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(name,position))',
      );
    },
  );

  final _values = <String, String>{};
  Future<void> _writes = Future.value();

  Future<void> load() async {
    final rows = await customSelect(
      'SELECT c.name,c.is_list,e.payload FROM collections c LEFT JOIN entries e ON e.name=c.name ORDER BY c.name,e.position',
    ).get();
    final lists = <String, List<Object?>>{};
    for (final row in rows) {
      final key = row.read<String>('name');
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

  String? getString(String key) => _values[key];
  List<String>? getStringList(String key) => _values[key] == null
      ? null
      : (jsonDecode(_values[key]!) as List).cast<String>();

  Future<void> setStringList(String key, List<String> values) =>
      setString(key, jsonEncode(values));

  Future<void> setString(String key, String value) {
    _values[key] = value;
    final op = _writes.then(
      (_) => transaction(() async {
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
    );
    _writes = op.catchError((Object _) {});
    return op;
  }
}
