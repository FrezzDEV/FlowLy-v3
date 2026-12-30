// Run with --dart-define=FLOWLY_API_BASE_URL=https://mock.invalid
import 'dart:async';
import 'package:drift/native.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flowly/core/firebase/flowly_firebase.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/core/data/api/flowly_api_service.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/favorite_artists.dart';
import 'package:flowly/features/settings/settings_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Guest extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => null;
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  Stream<User?> userChanges() => const Stream.empty();
}

void main() {
  testWidgets('a stale v2 response cannot remove follows or local exclusions', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    FlowLyFirebase.testAuth = Guest();
    final db = LibraryStore(NativeDatabase.memory());
    LibraryStore.injected = db;
    addTearDown(db.close);
    final p = PlayerController.instance;
    p.debugArtistLoader = (name) async => ArtistCatalog(
      name: name,
      tracks: [],
      related: [],
      fetchedAt: DateTime.now(),
    );
    await db.load();
    await p.setFavoriteArtists(['Older', 'New']);
    await p.setExcludedTags(['remix']);
    var fetched = false;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump();
        expect(fetched, FlowLyApiService.instance.isConfigured);
        expect(p.favoriteArtists, ['Older', 'New']);
        expect(p.excludedTags, {'remix'});
        final changes = libraryChanges(
          {
            'artists': ['Older', 'New'],
          },
          {'artists': p.favoriteArtists, 'favorites': {}, 'recent': {}},
        );
        expect(changes, isEmpty);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
      () => MockClient((req) async {
        if (req.url.path.endsWith('/anonymous')) {
          return http.Response('{"access_token":"test"}', 200);
        }
        if (req.url.path.endsWith('/discovery-preferences')) {
          fetched = true;
          return http.Response(
            '{"preferred_artists":["Older"],"excluded_tags":[]}',
            200,
          );
        }
        return http.Response('', 404);
      }),
    );
  });
}
