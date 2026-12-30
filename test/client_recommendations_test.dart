import 'package:drift/native.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/favorite_artists.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack t(
  String title,
  String artist, {
  int? id,
  int seconds = 180,
  double affinity = 0,
}) => PlayerTrack(
  title: title,
  artist: artist,
  deezerId: id,
  color: Colors.white,
  icon: Icons.music_note_rounded,
  duration: Duration(seconds: seconds),
  recommendationAffinity: affinity,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pine = t('Pine', 'Fawn', id: 1),
      hazel = t('Hazel', 'Bear', id: 2),
      snow = t('Snow', 'Harbor', id: 3);
  test(
    'duration alone does not admit an unrelated candidate after two seeds',
    () {
      List<PlayerTrack> rank(
        List<PlayerTrack> history,
        PlayerTrack candidate,
      ) => MusicRecommendationEngine.recommend(
        history: history,
        favorites: [],
        candidates: [candidate],
      );
      expect(rank([pine], snow), isEmpty);
      expect(rank([pine, hazel], snow), isEmpty);
      expect(rank([pine, hazel], t('Snow', 'Harbor', seconds: 0)), isEmpty);
    },
  );
  test(
    'song already heard stays excluded with identical provider ID and video label',
    () {
      final alternate = t('Pine (Official Video)', 'Fawn', id: 1);
      expect(uniqueTracks([alternate], exclude: [pine]), isEmpty);
      expect(
        MusicRecommendationEngine.recommend(
          history: [pine],
          favorites: [],
          candidates: [alternate],
        ),
        isEmpty,
      );
    },
  );
  test('distinct Japanese songs remain distinct', () {
    final a = t('冬', '大空', id: 4, affinity: 1),
        b = t('春', '川', id: 5, affinity: 1);
    expect(
      MusicRecommendationEngine.recommend(
        history: [pine],
        favorites: [],
        candidates: [a, b],
      ),
      [a, b],
    );
    expect(
      MusicRecommendationEngine.recommend(
        history: [a],
        favorites: [],
        candidates: [b],
      ),
      [b],
    );
    expect(uniqueTracks([a, b]), [a, b]);
  });
  test('prefer the copy with higher affinity in either order', () {
    final cold = t('Snow', 'Harbor', id: 3, seconds: 0);
    final hot = t('Snow', 'Harbor', id: 31, seconds: 0, affinity: 1);
    expect(
      MusicRecommendationEngine.recommend(
        history: [pine],
        favorites: [],
        candidates: [cold, hot],
      ),
      [hot],
    );
    expect(
      MusicRecommendationEngine.recommend(
        history: [pine],
        favorites: [],
        candidates: [hot, cold],
      ),
      [hot],
    );
  });
  test(
    'controller path, synthetic in-memory library and artist catalog',
    () async {
      await http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({});
        final db = LibraryStore(NativeDatabase.memory());
        LibraryStore.injected = db;
        await db.load();
        final p = PlayerController.instance;
        final marked = t('Pine (Remix)', 'Fawn', id: 6);
        final plain = t('Pine Remix', 'Fawn', id: 7);
        PlayerController.catalog = [marked, plain, snow];
        await p.setExcludedTags(['remix']);
        expect(p.recommendations, [snow]);
        expect(
          MusicRecommendationEngine.recommend(
            history: [],
            favorites: [],
            candidates: [plain, snow],
          ),
          isEmpty,
        );
        final names = List.generate(8, (i) => 'Choice$i');
        final loaded = <String>[];
        final last = t('Star', names.last);
        PlayerController.catalog = [last];
        p.debugArtistLoader = (name) async {
          loaded.add(name);
          return ArtistCatalog(
            name: name,
            tracks: [t('Entry $name', name)],
            related: [],
            fetchedAt: DateTime.now(),
          );
        };
        await p.setFavoriteArtists(names);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(p.favoriteArtists.length, 8);
        expect(loaded, names);
        expect(p.recommendations.length, 9);
        expect(p.recommendations, contains(last));
        expect(
          MusicRecommendationEngine.recommend(
            history: [],
            favorites: [],
            favoriteArtistNames: names,
            candidates: [last],
          ),
          [last],
        );
        PlayerController.catalog = [marked, plain, snow];
        final related = t('Apple', 'Pear');
        p.debugArtistLoader = (name) async => ArtistCatalog(
          name: name,
          tracks: [pine],
          related: [related],
          fetchedAt: DateTime.now(),
        );
        await p.setFavoriteArtists(['Fawn']);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(p.recommendations, contains(related));
        expect(
          await p.addTrackToPlaylist(
            PlayerController.favoritesPlaylistId,
            related,
          ),
          true,
        );
        expect(p.isTrackFavorite(related), true);
        expect(p.recommendations, isNot(contains(related)));
        await p.removeTrackFromPlaylist(
          PlayerController.favoritesPlaylistId,
          related,
        );
        expect(p.recommendations, contains(related));
        p.dislikeTrack(related);
        expect(p.recommendations, isNot(contains(related)));
        await p.setExcludedTags(['remix']);
        expect(p.recommendations, isNot(contains(related)));
        await p.addTrackToPlaylist(
          PlayerController.favoritesPlaylistId,
          related,
        );
        await p.removeTrackFromPlaylist(
          PlayerController.favoritesPlaylistId,
          related,
        );
        expect(p.recommendations, contains(related));
        await p.setExcludedTags([]);
        p.debugStartPlayback = (_) async => null;
        p.debugRadioSources = (_) =>
            RadioSources(primary: () async => [marked]);
        await p.playTrack(t('Field', 'Walker'));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        expect(p.queue, contains(marked));
        await p.setExcludedTags(['remix']);
        expect(p.recommendations, isNot(contains(marked)));
        expect(p.queue, isNot(contains(marked)));
        await p.addToQueue(marked);
        await p.setExcludedTags(['remix']);
        expect(p.queue, contains(marked));
        await db.close();
      }, () => MockClient((request) async => http.Response('[]', 200)));
    },
  );
}
