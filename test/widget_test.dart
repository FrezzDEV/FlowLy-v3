import 'package:flowly/core/ui/track_count.dart';
import 'package:flowly/navigation/main_bar.dart';
import 'package:flowly/core/settings/playback_settings.dart';
import 'package:flowly/features/player/track_backdrop.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:drift/native.dart';
import 'package:flowly/design_system/style.dart' as ui;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowly/app.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/draggable_player.dart';
import 'package:flowly/features/library/playlist_detail_screen.dart';
import 'package:flowly/features/library/catalog_collection_screen.dart';
import 'package:flowly/features/library/library_screen.dart';
import 'package:flowly/features/settings/settings_screen.dart';
import 'package:flowly/examples/circle_reveal_demo_page.dart';
import 'package:flowly/examples/playlist_page.dart';

Future<void> pumpPlayerUi(WidgetTester tester) async {
  // The expanded player deliberately owns a continuously ticking playback clock,
  // so pumpAndSettle would wait forever while a track is playing. Pump explicit
  // frames so controller animations advance deterministically without settling.
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> pumpUi(WidgetTester tester) async {
  // Artwork shimmer intentionally repeats, so pump finite transition frames
  // instead of waiting for the entire widget tree to become idle.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

// Widget tests advance a fake frame clock. SQL round trips use real async
// scheduling and are exercised separately in v3_test.dart.
class _FrameStore extends LibraryStore {
  _FrameStore() : super(NativeDatabase.memory());

  final values = <String, String>{};
  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  String? getString(String key) => values[key];
  @override
  Future<void> saveTracks(String key, Iterable<TrackRow> records) async {}
}

void main() {
  SharedPreferences.setMockInitialValues({});
  final database = _FrameStore();
  tearDownAll(database.close);
  setUpAll(() {
    LibraryStore.injected = database;
    PlayerController.catalog = [
      const PlayerTrack(
        title: 'Midnight Flow',
        artist: 'Unknown Artist',
        album: 'Midnight Flow — Single',
        color: Color(0xFF51416D),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 3, seconds: 45),
      ),
      const PlayerTrack(
        title: 'Afterlife',
        artist: 'Ed Sheeran',
        album: 'Afterlife — Single',
        color: Color(0xFF1C6788),
        icon: Icons.water_rounded,
        duration: Duration(minutes: 3, seconds: 45),
      ),
      const PlayerTrack(
        title: 'Someone You Loved',
        artist: 'Lewis Capaldi',
        album: 'Divinely Uninspired to a Hellish Extent',
        color: Color(0xFFB52F17),
        icon: Icons.person_rounded,
        duration: Duration(minutes: 3, seconds: 2),
      ),
      const PlayerTrack(
        title: 'Night Drive',
        artist: 'Kavinsky',
        album: 'OutRun',
        color: Color(0xFF112A45),
        icon: Icons.directions_car_rounded,
        duration: Duration(minutes: 4, seconds: 12),
      ),
      const PlayerTrack(
        title: 'The Night We Met',
        artist: 'Lord Huron',
        album: 'Strange Trails',
        color: Color(0xFF393943),
        icon: Icons.nightlight_round,
        duration: Duration(minutes: 3, seconds: 28),
      ),
      const PlayerTrack(
        title: 'Chill Bill',
        artist: 'Rob Stone',
        album: 'Chill Bill — Single',
        color: Color(0xFF4C171D),
        icon: Icons.person_rounded,
        duration: Duration(minutes: 3, seconds: 17),
      ),
      const PlayerTrack(
        title: 'As It Was',
        artist: 'Harry Styles',
        album: 'Harry’s House',
        color: Color(0xFF332947),
        icon: Icons.door_front_door_rounded,
        duration: Duration(minutes: 2, seconds: 47),
      ),
      const PlayerTrack(
        title: 'Sweater Weather',
        artist: 'The Neighbourhood',
        album: 'I Love You.',
        color: Color(0xFF34423A),
        icon: Icons.forest_rounded,
        duration: Duration(minutes: 4),
      ),
    ];
  });
  test(
    'local recommendations rank listened artists and exclude heard tracks',
    () {
      const seed = PlayerTrack(
        title: 'Cadillac',
        artist: 'Morgenshtern',
        album: 'Legendary',
        color: Color(0xFF343943),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 3),
        deezerId: 101,
      );
      const duplicateWithoutProviderId = PlayerTrack(
        title: 'Cadillac',
        artist: 'Morgenshtern',
        album: 'Legendary',
        color: Color(0xFF343943),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 3),
      );
      const sameArtist = PlayerTrack(
        title: 'El Problema',
        artist: 'Morgenshtern',
        album: 'Legendary',
        color: Color(0xFF343943),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 2, seconds: 50),
        deezerId: 102,
      );
      const similarArtist = PlayerTrack(
        title: 'Similar Sound',
        artist: 'Similar Artist',
        album: 'Debut',
        color: Color(0xFF343943),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 3, seconds: 5),
        deezerId: 103,
        recommendationAffinity: .85,
      );
      const unrelated = PlayerTrack(
        title: 'Classical Piano',
        artist: 'Piano Artist',
        album: 'Nocturnes',
        color: Color(0xFF343943),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 5),
        deezerId: 104,
      );

      final results = MusicRecommendationEngine.recommend(
        history: const [seed],
        favorites: const [],
        candidates: const [
          unrelated,
          similarArtist,
          duplicateWithoutProviderId,
          sameArtist,
          seed,
        ],
        limit: 10,
      );

      expect(results, hasLength(2));
      expect(results.first.deezerId, 102);
      expect(results.map((track) => track.deezerId), contains(103));
      expect(results.map((track) => track.deezerId), isNot(contains(101)));
      expect(results.map((track) => track.title), isNot(contains('Cadillac')));
      expect(results.map((track) => track.deezerId), isNot(contains(104)));
    },
  );

  test('cold start recommendations use the local catalog', () {
    const first = PlayerTrack(
      title: 'Track One',
      artist: 'Artist One',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 201,
    );
    const second = PlayerTrack(
      title: 'Track Two',
      artist: 'Artist Two',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 4),
      deezerId: 202,
    );

    final results = MusicRecommendationEngine.recommend(
      history: const [],
      favorites: const [],
      candidates: const [first, second],
      limit: 1,
    );

    expect(results, isEmpty);
  });

  test(
    'favorite lookup uses the same identity as playlist mutations',
    () async {
      final player = PlayerController.instance;
      final track = PlayerController.catalog.first;

      await player.addTrackToPlaylist(
        PlayerController.favoritesPlaylistId,
        track,
      );
      expect(player.isTrackFavorite(track), isTrue);

      await player.removeTrackFromPlaylist(
        PlayerController.favoritesPlaylistId,
        track,
      );
      expect(player.isTrackFavorite(track), isFalse);
    },
  );

  testWidgets('FlowLy opens on home and navigation changes tabs', (
    tester,
  ) async {
    await tester.pumpWidget(const FlowLyApp());

    expect(find.text('Flow'), findsOneWidget);
    expect(find.text('Ly'), findsOneWidget);
    // Popular is intentionally empty on a fresh install: it is ranked
    // from actual FlowLy play events, not the external Deezer chart.
    expect(find.text('Недавние'), findsOneWidget);
    expect(find.text('Популярное'), findsNothing);
    expect(find.byIcon(Icons.skip_next_rounded), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.search_rounded),
      ),
    );
    await pumpUi(tester);
    expect(find.text('Популярные жанры'), findsNothing);
    expect(find.text('Введи название трека или исполнителя'), findsOneWidget);
  });
  testWidgets('settings tab replaces the profile tab', (tester) async {
    await tester.pumpWidget(const FlowLyApp());

    final settingsDestination = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.settings_rounded),
    );
    expect(settingsDestination, findsOneWidget);
    expect(
      tester.widget<Icon>(settingsDestination).color,
      const Color(0xFF8E8E8E),
    );

    await tester.tap(settingsDestination);
    await pumpUi(tester);
    expect(tester.widget<Icon>(settingsDestination).color, Colors.white);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-list')),
        matching: find.text('Настройки'),
      ),
      findsOneWidget,
    );
    // The category chips stay visible offline, so this row is further down.
    await tester.scrollUntilVisible(
      find.text('Внешний вид'),
      240,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Внешний вид'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Язык'),
      240,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpUi(tester);
    expect(find.text('Язык'), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('settings-list')),
            matching: find.text('Настройки'),
          )
          .hitTestable(),
      findsNothing,
    );
    expect(find.text('Карандаш'), findsNothing);
    expect(find.text('Поделиться профилем'), findsNothing);
    expect(find.text('Редактировать'), findsNothing);
  });

  testWidgets('settings rows are grouped and open their own pages', (
    tester,
  ) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.settings_rounded),
      ),
    );
    await pumpUi(tester);

    expect(find.text('Аккаунт FlowLy'), findsNothing);
    expect(
      find.text('О приложении').hitTestable(),
      findsNothing,
    ); // Only at the bottom.

    await tester.tap(find.text('Не рекомендовать'));
    await tester.pump();
    expect(find.text('Phonk'), findsOneWidget);
    final route = ModalRoute.of(tester.element(find.text('Phonk')))!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
  });

  testWidgets('home favorites quick tile opens the playlist screen', (
    tester,
  ) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.ensureVisible(find.text('Избранное').first);
    await tester.pump();
    await tester.tap(find.text('Избранное').first);
    await pumpUi(tester);

    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    expect(find.text('Твои любимые треки'), findsOneWidget);
  });

  testWidgets('system back closes the opened screen, not the app', (
    tester,
  ) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.ensureVisible(find.text('Избранное').first);
    await tester.pump();
    await tester.tap(find.text('Избранное').first);
    await pumpUi(tester);
    expect(find.byType(PlaylistDetailScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await pumpUi(tester);
    expect(find.byType(PlaylistDetailScreen), findsNothing);
  });

  testWidgets('track without a Deezer preview does not fake playback', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final track = PlayerController.catalog.first;
    await player.playTrack(track);

    expect(player.currentTrack.title, track.title);
    expect(player.isPlaying, isFalse);
    expect(player.playbackError, contains('полный аудиопоток'));
  });

  testWidgets('profile accent defaults to edition color', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    expect(
      Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.primary,
      ui.brand,
    );
  });

  testWidgets('playback does not advance without an audio preview', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final track = PlayerController.catalog.first;
    await player.playTrack(track);

    expect(player.isPlaying, isFalse);
    expect(player.progress, 0);
    expect(player.playbackError, contains('полный аудиопоток'));

    await tester.pump(const Duration(seconds: 2));
    expect(player.progress, 0);
    expect(player.isPlaying, isFalse);
  });

  testWidgets('playlists can be created and tracks added and removed', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Тестовый плейлист FlowLy',
      initialTrack: PlayerController.catalog.first,
    );

    expect(playlist.name, 'Тестовый плейлист FlowLy');
    expect(playlist.tracks, hasLength(1));
    expect(playlist.tracks.single.title, PlayerController.catalog.first.title);

    final added = await player.addTrackToPlaylist(
      playlist.id,
      PlayerController.catalog[1],
    );
    expect(added, isTrue);
    expect(player.playlistById(playlist.id)!.tracks, hasLength(2));

    await player.removeTrackFromPlaylist(
      playlist.id,
      PlayerController.catalog.first,
    );
    expect(player.playlistById(playlist.id)!.tracks, hasLength(1));
  });

  testWidgets('custom playlists support editing and track reordering', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Плейлист для изменения и порядка',
      initialTrack: PlayerController.catalog[0],
    );
    await player.addTracksToPlaylist(playlist.id, [
      PlayerController.catalog[1],
      PlayerController.catalog[2],
    ]);

    await player.reorderPlaylistTracks(playlist.id, 0, 3);
    expect(
      player.playlistById(playlist.id)!.tracks.map((track) => track.title),
      [
        PlayerController.catalog[1].title,
        PlayerController.catalog[2].title,
        PlayerController.catalog[0].title,
      ],
    );

    final updated = await player.updatePlaylistDetails(
      playlist.id,
      name: 'Новое имя плейлиста',
      coverPath: '/test/playlist-cover.png',
    );
    expect(updated, isTrue);
    expect(player.playlistById(playlist.id)!.name, 'Новое имя плейлиста');
    expect(
      player.playlistById(playlist.id)!.coverPath,
      '/test/playlist-cover.png',
    );
  });

  testWidgets('playlist detail screen offers a real bulk download action', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Тест загрузки всех треков',
      initialTrack: PlayerController.catalog.first,
    );
    await player.addTrackToPlaylist(playlist.id, PlayerController.catalog[1]);

    await tester.pumpWidget(
      MaterialApp(home: PlaylistDetailScreen(playlistId: playlist.id)),
    );
    await pumpUi(tester);

    expect(find.text('Тест загрузки всех треков'), findsOneWidget);
    expect(find.byTooltip('Скачать плейлист'), findsOneWidget);
    expect(find.text('Midnight Flow'), findsOneWidget);
    expect(find.text('Afterlife'), findsOneWidget);
    final button = tester.widget<IconButton>(
      find
          .ancestor(
            of: find.byTooltip('Скачать плейлист'),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect(button.onPressed, isNotNull);
    expect((button.icon as Icon).icon, Icons.download_rounded);
    expect(find.text('Скачано'), findsNothing);
  });

  testWidgets('downloaded playlist hides redundant downloaded action label', (
    tester,
  ) async {
    final player = PlayerController.instance;
    await player.addTracksToPlaylist(PlayerController.downloadsPlaylistId, [
      PlayerController.catalog.first.copyWith(
        localAudioPath: '/offline/track.mp3',
      ),
      PlayerController.catalog[1].copyWith(
        localAudioPath: '/offline/track-2.mp3',
      ),
    ]);

    await tester.pumpWidget(
      const MaterialApp(
        home: PlaylistDetailScreen(
          playlistId: PlayerController.downloadsPlaylistId,
        ),
      ),
    );
    await pumpUi(tester);

    expect(find.text('Скачанные'), findsOneWidget);
    expect(find.text('Скачано'), findsNothing);
    expect(find.text('Скачать все'), findsNothing);
  });

  test('Russian track counts use the correct noun including teens', () {
    for (final entry in {
      0: 'треков',
      1: 'трек',
      2: 'трека',
      4: 'трека',
      5: 'треков',
      11: 'треков',
      12: 'треков',
      14: 'треков',
      21: 'трек',
      22: 'трека',
      111: 'треков',
      114: 'треков',
    }.entries) {
      expect(trackCountLabel(entry.key), '${entry.key} ${entry.value}');
    }
  });

  testWidgets(
    'album menu respects the saved state and library shows one copy',
    (tester) async {
      final player = PlayerController.instance;
      const track = PlayerTrack(
        title: 'Огни',
        artist: 'Пример',
        album: 'Город',
        deezerAlbumId: 42,
        color: Colors.blue,
        icon: Icons.music_note,
        duration: Duration(minutes: 3),
      );
      final original = PlayerController.catalog;
      addTearDown(() => PlayerController.catalog = original);
      PlayerController.catalog = [track];
      await tester.pumpWidget(
        const MaterialApp(
          home: CatalogCollectionScreen(
            title: 'Город',
            tracks: [track],
            albumId: 42,
          ),
        ),
      );
      expect(find.byTooltip('Трансляция'), findsNothing);
      await tester.tap(find.byTooltip('Дополнительно'));
      await pumpUi(tester);
      await tester.tap(find.text('Сохранить альбом'));
      await pumpUi(tester);
      expect(player.isAlbumSaved(42), isTrue);
      await tester.tap(find.byTooltip('Дополнительно'));
      await pumpUi(tester);
      expect(find.text('Сохранить альбом'), findsNothing);
      expect(find.text('Убрать из библиотеки'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await pumpUi(tester);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: LibraryScreen())),
      );
      await tester.tap(find.text('Альбомы'));
      await pumpUi(tester);
      expect(find.text('Город'), findsOneWidget);
      expect(find.text('1 трек · сохранено'), findsOneWidget);
      await player.toggleSavedAlbum(
        albumId: 42,
        title: 'Город',
        tracks: [track],
      );
      await pumpUi(tester);
      expect(find.text('Город'), findsOneWidget);
      expect(find.text('1 трек · сохранено'), findsNothing);
    },
  );

  testWidgets('personal playlist banner opens name and cover editor', (
    tester,
  ) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist('Вечерние треки');
    await tester.pumpWidget(
      MaterialApp(home: PlaylistDetailScreen(playlistId: playlist.id)),
    );
    await tester.tap(find.text('Изменить'));
    await pumpUi(tester);
    expect(find.text('Выбрать обложку'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Утренние треки');
    await tester.tap(find.text('Сохранить'));
    await pumpUi(tester);
    expect(find.text('Утренние треки'), findsOneWidget);
    expect(player.playlistById(playlist.id)!.name, 'Утренние треки');
    await tester.pumpWidget(
      const MaterialApp(
        home: PlaylistDetailScreen(
          playlistId: PlayerController.favoritesPlaylistId,
        ),
      ),
    );
    expect(find.text('Изменить'), findsNothing);
  });

  testWidgets(
    'personal playlist removal requires confirmation from the bookmark',
    (tester) async {
      final player = PlayerController.instance;
      final playlist = await player.createPlaylist('Проверка закладки');
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => PlaylistDetailScreen(playlistId: playlist.id),
            ),
          );
      await pumpUi(tester);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      final bookmark = find.byTooltip('Убрать из библиотеки');
      await tester.tap(bookmark);
      await pumpUi(tester);
      expect(find.text('Удалить плейлист?'), findsOneWidget);
      await tester.tap(find.text('Отмена'));
      await pumpUi(tester);
      expect(player.playlistById(playlist.id), isNotNull);
      await tester.tap(bookmark);
      await pumpUi(tester);
      await tester.tap(find.text('Удалить'));
      await pumpUi(tester);
      expect(player.playlistById(playlist.id), isNull);
      expect(find.byType(PlaylistDetailScreen), findsNothing);
    },
  );

  testWidgets('library categories open artists and albums', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byType(LibraryNavIcon),
      ),
    );
    await pumpUi(tester);

    await tester.tap(find.text('Исполнители'));
    await pumpUi(tester);
    expect(find.text('Ed Sheeran'), findsWidgets);
    await tester.tap(find.text('Ed Sheeran').first);
    await pumpUi(tester);
    expect(find.byType(CatalogCollectionScreen), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Afterlife'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(CatalogCollectionScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Afterlife'), findsWidgets);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await pumpUi(tester);
    await tester.tap(find.text('Альбомы'));
    await pumpUi(tester);
    await tester.scrollUntilVisible(
      find.text('OutRun'),
      220,
      scrollable: find
          .descendant(
            of: find.byType(LibraryScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpUi(tester);
    expect(find.text('OutRun'), findsOneWidget);
  });

  testWidgets('creating a playlist from the full player menu saves the track', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());

    if (player.currentTrack.title != PlayerController.catalog.first.title) {
      player.playTrack(PlayerController.catalog.first);
    }
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);
    unawaited(draggablePlayerKey.currentState?.open());
    await pumpPlayerUi(tester);
    expect(find.byTooltip('Источник воспроизведения'), findsNothing);
    expect(find.byTooltip('Пожаловаться'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('player_save_track_to_playlist')),
    );
    await pumpPlayerUi(tester);

    expect(find.text('Источник воспроизведения'), findsNothing);
    expect(find.text('Создать новый плейлист'), findsOneWidget);
    await tester.tap(find.text('Создать новый плейлист'));
    await pumpPlayerUi(tester);

    await tester.enterText(find.byType(TextField).last, 'Создан из плеера');
    await tester.tap(find.text('Создать').last);
    await pumpPlayerUi(tester);

    // Creation from the large player should keep the picker open and reveal
    // the new playlist row after scrolling to the bottom of the list.
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(find.text('Создан из плеера'), findsOneWidget);

    final playlist = player.playlists.firstWhere(
      (item) => item.name == 'Создан из плеера',
    );
    expect(playlist.tracks, contains(player.currentTrack));
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets(
    'playlist screen keeps bottom navigation and mini player visible',
    (tester) async {
      await tester.pumpWidget(const FlowLyApp());
      await tester.ensureVisible(find.text('Избранное').first);
      await tester.pump();
      await tester.tap(find.text('Избранное').first);
      await pumpUi(tester);

      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(DraggableView), findsOneWidget);
      expect(draggablePlayerKey.currentState?.isOpen, isFalse);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    },
  );

  testWidgets('playlist picker stays open and toggles track membership', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);
    await player.removeTrackFromPlaylist(
      PlayerController.favoritesPlaylistId,
      player.currentTrack,
    );
    unawaited(draggablePlayerKey.currentState?.open());
    await pumpPlayerUi(tester);
    await tester.tap(
      find.byKey(const ValueKey('player_save_track_to_playlist')),
    );
    await pumpPlayerUi(tester);

    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    // Downloads remains available in the library, but not as a save target.
    expect(
      find.descendant(
        of: find.byType(DraggableScrollableSheet).first,
        matching: find.widgetWithText(ListTile, 'Скачанные'),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Избранное').last);
    await pumpPlayerUi(tester);
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(
      player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
      contains(player.currentTrack),
    );

    await tester.tap(find.text('Избранное').last);
    await pumpPlayerUi(tester);
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(
      player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
      isNot(contains(player.currentTrack)),
    );
    expect(find.byType(SnackBar), findsNothing);
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('tapping any part of the mini player opens the full player', (
    tester,
  ) async {
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());
    await pumpUi(tester);

    // Tap the mini-player surface itself, independent of test viewport size.
    await tester.tap(find.byKey(const ValueKey('draggable_player_surface')));
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('circular reveal demo opens the selected playlist and exits', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: CircleRevealDemoPage()));

    expect(find.text('Neon Nights'), findsOneWidget);
    expect(find.text('Dawn Drive'), findsOneWidget);
    expect(find.byType(PlaylistPage), findsNothing);

    await tester.tap(find.text('Dawn Drive'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsOneWidget);

    expect(find.text('First Light'), findsOneWidget);
    expect(
      find
          .byType(IconButton)
          .evaluate()
          .any((element) => (element.widget as IconButton).key != null),
      isTrue,
    );

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsNothing);
    expect(find.text('Подборки'), findsOneWidget);
  });

  testWidgets('invitation waits for onboarding and does not auto-join', (
    tester,
  ) async {
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await tester.pumpWidget(
      FlowLyApp(askForArtists: true, links: links.stream),
    );
    links.add(Uri.parse('https://flowly-751a7.web.app/room/abc123'));
    await pumpUi(tester);
    expect(find.text('Войти по коду'), findsNothing);
    await tester.tap(find.text('Готово'));
    await pumpUi(tester);
    expect(find.text('ABC123'), findsOneWidget);
    expect(find.text('Ваше имя'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Войти по коду'), findsOneWidget);
    links.add(Uri.parse('https://flowly-751a7.web.app/room/456def'));
    await pumpUi(tester);
    expect(find.text('456DEF'), findsOneWidget);
  });

  testWidgets('first launch picker covers both bottom controls', (
    tester,
  ) async {
    await tester.pumpWidget(const FlowLyApp(askForArtists: true));
    await pumpUi(tester);
    expect(find.text('Выбрано 0 из 50'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(DraggableView), findsNothing);
    await tester.tap(find.text('Готово'));
    await pumpUi(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('mini player opens and closes the full-screen player', (
    tester,
  ) async {
    final player = PlayerController.instance;
    if (player.currentTrack.title != PlayerController.catalog.first.title) {
      player.playTrack(PlayerController.catalog.first);
    }
    await tester.pumpWidget(const FlowLyApp());
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);

    expect(find.byKey(const ValueKey('home-app-icon')), findsOneWidget);
    await PlaybackSettings.instance.setOption('floating', true);
    await tester.pump();
    final floating = find.byKey(const ValueKey('draggable_player_surface'));
    final card = tester.widget<GestureDetector>(floating).child! as Container;
    expect(
      (card.decoration! as BoxDecoration).borderRadius,
      BorderRadius.circular(miniCoverRadius),
    );
    final barTop = tester.getRect(find.byType(NavigationBar)).top;
    expect(tester.getRect(floating).bottom, barTop - floatingPlayerGap);
    expect(tester.getRect(floating).left, 12);
    expect(
      tester.getRect(floating).right,
      tester.getRect(find.byType(NavigationBar)).right - 12,
    );
    expect(find.byKey(const ValueKey('nav-fill')), findsNothing);
    final home = find.byKey(const ValueKey('home-app-icon'));
    expect(
      MainTabs.insetOf(tester.element(home)),
      miniPlayerHeight + floatingPlayerGap,
    );
    expect(
      tester
          .getRect(
            find
                .ancestor(of: home, matching: find.byType(CustomScrollView))
                .first,
          )
          .bottom,
      barTop,
    );
    await PlaybackSettings.instance.setOption('floating', false);
    await tester.pump();
    expect(MainTabs.insetOf(tester.element(home)), 0);

    await PlaybackSettings.instance.setBarFill(false);
    await tester.pump();
    final backdrop = find.byKey(const ValueKey('player-backdrop'));
    expect(backdrop, findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).backgroundColor,
      ui.canvas,
    );
    final miniTitle = find.byKey(const ValueKey('mini-title-label'));
    expect(miniTitle, findsOneWidget);
    expect(tester.getSize(backdrop).height, miniPlayerHeight);
    final surface = tester.widget<GestureDetector>(
      find.byKey(const ValueKey('draggable_player_surface')),
    );
    final panel = surface.child! as Container;
    final decoration = panel.decoration! as BoxDecoration;
    expect(panel.clipBehavior, Clip.antiAlias);
    expect(
      decoration.borderRadius,
      const BorderRadius.vertical(top: Radius.circular(18)),
    );
    await PlaybackSettings.instance.setBarFill(true);
    await tester.pump();
    final nav = find.descendant(
      of: find.byKey(const ValueKey('nav-fill')),
      matching: find.byType(TrackBackdrop),
    );
    expect(nav, findsOneWidget);
    expect(find.byType(TrackBackdrop), findsOneWidget);
    expect(
      tester.getRect(nav).top,
      tester
          .getRect(find.byKey(const ValueKey('draggable_player_surface')))
          .top,
    );
    expect(
      tester.getRect(nav).bottom,
      tester.getRect(find.byType(NavigationBar)).bottom,
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('mini-artist-label')))
          .style
          ?.fontWeight,
      FontWeight.w400,
    );
    await PlaybackSettings.instance.setBarFill(false);
    await tester.pump();
    expect(nav, findsNothing);
    final origin = tester.getTopLeft(miniTitle);
    final drag = await tester.startGesture(tester.getCenter(miniTitle));
    await drag.moveBy(const Offset(25, 0));
    await drag.moveBy(const Offset(12, 0));
    await tester.pump();
    expect(tester.getTopLeft(miniTitle), origin);
    await drag.cancel();
    await tester.pump();
    await tester.tap(miniTitle);
    await pumpPlayerUi(tester);
    expect(backdrop, findsOneWidget);
    await tester.tap(find.byTooltip('Очередь'));
    await pumpPlayerUi(tester);
    final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
    final queue = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    final proxy =
        queue.proxyDecorator!(const SizedBox(), 1, kAlwaysCompleteAnimation)
            as Material;
    expect(proxy.color, sheet.backgroundColor);
    expect(proxy.surfaceTintColor, Colors.transparent);
    await tester.binding.handlePopRoute();
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(tester.getSize(backdrop).height, miniPlayerHeight);
    expect(find.byKey(const ValueKey('mini-title-label')), findsOneWidget);
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('catalog IDs reach Android lookup without API configuration', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('com.frezzdev.flowly/newpipe');
    final messenger = tester.binding.defaultBinaryMessenger;
    var searched = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'searchMusic') searched = true;
      return <dynamic>[];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await PlayerController.instance.playTrack(
      const PlayerTrack(
        title: 'Local lookup test',
        artist: 'Test artist',
        album: 'Test album',
        color: Colors.black,
        icon: Icons.music_note,
        duration: Duration(minutes: 3),
        deezerId: 987654,
      ),
    );
    expect(searched, isTrue);
    expect(PlayerController.instance.isPlaying, isFalse);
  });
}
