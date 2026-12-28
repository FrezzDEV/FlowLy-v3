import 'package:flowly/core/version.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import '../auth/account_screen.dart';
import 'package:flowly/design_system/style.dart' as ui;
import 'dart:async';

import '../profile/year_recap.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/metadata/track_metadata.dart';

import '../auth/auth_screen.dart';
import '../player/player_controller.dart';
import 'artist_grid.dart';
import 'backup_section.dart';
import 'detail.dart';
import 'app_sections.dart';
import '../auth/black_hole.dart';
import 'playback_section.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.onBack});
  final VoidCallback? onBack;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _tagLabels = <String, String>{
    'ai': 'ИИ-треки',
    'hardstyle': 'Hardstyle',
    'hardtekk': 'Hardtekk',
    'slowed': 'Slowed',
    'speed_up': 'Speed Up',
    'reverb': 'Reverb',
    'nightcore': 'Nightcore',
    'phonk': 'Phonk',
    'funk': 'Funk',
    'remix': 'Ремиксы',
    'cover': 'Каверы',
    'parody': 'Пародии',
    'mashup': 'Mashup',
    'acoustic': 'Acoustic',
    'live': 'Live',
    'instrumental': 'Instrumental',
  };

  final _api = FlowLyApiService.instance;
  final _player = PlayerController.instance;
  final Set<String> _excludedTags = {};

  final List<String> _preferredArtists = [];
  bool _loading = true;
  bool _saving = false;
  bool _saveAgain = false;
  bool _edited = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _player.addListener(_syncArtists);
    _loadPreferences();
  }

  @override
  void dispose() {
    _player.removeListener(_syncArtists);

    super.dispose();
  }

  /// Artists can be followed from a profile or on the first launch.
  void _syncArtists() {
    if (!mounted || listEquals(_preferredArtists, _player.favoriteArtists)) {
      return;
    }
    setState(() {
      _preferredArtists
        ..clear()
        ..addAll(_player.favoriteArtists);
    });
  }

  Future<void> _loadPreferences() async {
    _preferredArtists
      ..clear()
      ..addAll(_player.favoriteArtists);
    _excludedTags
      ..clear()
      ..addAll(_player.excludedTags);
    if (!_api.isConfigured) {
      if (mounted)
        setState(() {
          _loading = false;
          _loadError = 'Настройки рекомендаций хранятся на устройстве.';
        });
      return;
    }
    try {
      final data = await _api.fetchDiscoveryPreferences();
      if (!mounted) return;
      if (_edited) {
        setState(() => _loading = false);
        return;
      }
      final remoteArtists = (data['preferred_artists'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false);
      final artists =
          remoteArtists.isEmpty && _player.favoriteArtists.isNotEmpty
          ? _player.favoriteArtists
          : remoteArtists;
      setState(() {
        _preferredArtists
          ..clear()
          ..addAll(artists);
        _excludedTags
          ..clear()
          ..addAll(
            (data['excluded_tags'] as List? ?? const []).whereType<String>(),
          );
        _loading = false;
        _loadError = null;
      });
      unawaited(_player.setFavoriteArtists(artists));
      unawaited(_player.setExcludedTags(_excludedTags));
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _preferredArtists
            ..clear()
            ..addAll(_player.favoriteArtists);
          _loadError =
              'Не удалось синхронизировать рекомендации. Локальный список сохранён.';
        });
    }
  }

  void _applyRestored() {
    if (!mounted) return;
    setState(() {
      _preferredArtists
        ..clear()
        ..addAll(_player.favoriteArtists);
      _excludedTags
        ..clear()
        ..addAll(_player.excludedTags);
    });
    unawaited(_savePreferences());
  }

  Future<void> _savePreferences() async {
    _edited = true;
    if (_saving) {
      _saveAgain = true;
      return;
    }
    setState(() => _saving = true);
    try {
      do {
        _saveAgain = false;
        final artists = List.of(_preferredArtists);
        final tags = _excludedTags.toList();
        await _player.setFavoriteArtists(artists);
        await _player.setExcludedTags(tags);
        if (_api.isConfigured) {
          try {
            await _api.saveDiscoveryPreferences(
              preferredArtists: artists,
              excludedTags: tags,
            );
            if (mounted) setState(() => _loadError = null);
          } catch (_) {
            if (mounted)
              setState(
                () => _loadError =
                    'Настройки рекомендаций сохранены на устройстве. Синхронизация пока недоступна.',
              );
          }
        }
      } while (_saveAgain && mounted);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseArtists() async {
    final selected = await ArtistPicker.open(context, _preferredArtists);
    if (selected == null || !mounted) return;
    setState(() {
      _preferredArtists
        ..clear()
        ..addAll(selected);
    });
    unawaited(_savePreferences());
  }

  Future<void> _exclusions() async {
    final draft = {..._excludedTags};
    final result = await openDetail<bool>(
      context,
      StatefulBuilder(
        builder: (ctx, update) => DetailPage('Не рекомендовать', [
          section('Исключения'),
          const Text(
            'Отмеченные категории не попадут в рекомендации.',
            style: subtle,
          ),
          gap,
          panel([
            for (final e in _tagLabels.entries)
              choice(
                e.value,
                draft.contains(e.key),
                () => update(() {
                  if (!draft.remove(e.key)) draft.add(e.key);
                }),
                icon: switch (e.key) {
                  'ai' => CupertinoIcons.sparkles,
                  'slowed' => CupertinoIcons.tortoise,
                  'speed_up' => CupertinoIcons.hare,
                  'nightcore' => CupertinoIcons.moon,
                  'remix' || 'mashup' => CupertinoIcons.shuffle,
                  'cover' || 'live' => CupertinoIcons.mic,
                  'parody' => CupertinoIcons.smiley,
                  'instrumental' || 'acoustic' => CupertinoIcons.music_note,
                  'reverb' => CupertinoIcons.speaker_3,
                  _ => CupertinoIcons.waveform,
                },
              ),
          ]),
          gap,
          primary('Сохранить', () => Navigator.pop(ctx, true)),
          TextButton(
            onPressed: () => update(draft.clear),
            child: const Text('Сбросить выбор'),
          ),
        ], art: Glass.exclude),
      ),
    );
    if (result != true || !mounted) return;
    setState(() {
      _excludedTags
        ..clear()
        ..addAll(draft);
    });
    await _savePreferences();
  }

  void _page(String title, List<Widget> children, {Glass? art}) =>
      openDetail<void>(context, DetailPage(title, children, art: art));

  @override
  Widget build(BuildContext context) {
    final sections = [
      accountGroup('Музыка', [
        accountItem(
          context,
          CupertinoIcons.person_2,
          'Рекомендации',
          _chooseArtists,
          detail: 'Любимые исполнители',
        ),
        accountItem(
          context,
          CupertinoIcons.minus_circle,
          'Не рекомендовать',
          _exclusions,
          detail: 'Исключения из рекомендаций',
        ),
        accountItem(
          context,
          CupertinoIcons.chart_bar,
          'Музыкальный профиль',
          () =>
              openDetail<void>(context, const YearRecapScreen(overview: true)),
          detail: 'Итоги года',
        ),
      ]),
      if (_saving || _loading) const LinearProgressIndicator(minHeight: 1),
      if (_loadError != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(_loadError!, style: ui.rowSubtitle),
        ),
      accountGroup('Плеер', [
        accountItem(
          context,
          CupertinoIcons.waveform,
          'Воспроизведение',
          () => _page('Воспроизведение', const [
            PlaybackSection(),
          ], art: Glass.sound),
          detail: 'Качество звука, трафик, плавный переход',
        ),
        accountItem(
          context,
          CupertinoIcons.arrow_down_circle,
          'Офлайн',
          () => _page('Офлайн', const [OfflineSection()], art: Glass.download),
          detail: 'Загрузки и память устройства',
        ),
      ]),
      accountGroup('Приложение', [
        accountItem(
          context,
          CupertinoIcons.bell,
          'Уведомления',
          () => _page('Уведомления', const [
            NotificationsSection(),
          ], art: Glass.bell),
        ),
        accountItem(
          context,
          CupertinoIcons.paintbrush,
          'Внешний вид',
          () => _page('Внешний вид', const [AppearanceSection()]),
        ),
        accountItem(
          context,
          CupertinoIcons.globe,
          'Язык',
          () => _page('Язык', [
            section('Язык приложения'),
            panel([
              line('Русский', end: const Icon(CupertinoIcons.check_mark)),
              for (final locale in ['English', 'Қазақша'])
                line(locale, end: const Text('Скоро', style: subtle)),
            ]),
            gap,
            const Text(
              'Сейчас FlowLy доступен на русском языке.',
              style: subtle,
            ),
          ], art: Glass.globe),
          value: 'Русский',
        ),
        accountItem(
          context,
          CupertinoIcons.archivebox,
          'Резервная копия',
          () => _page('Резервная копия', [
            BackupSection(onRestored: _applyRestored),
          ], art: Glass.box),
          detail: 'Сохранение и восстановление библиотеки',
        ),
        accountItem(
          context,
          CupertinoIcons.info,
          'О приложении',
          () => _page('О приложении', [
            const SizedBox(height: 242, child: BlackHole()),
            intro('FlowLy', 'Версия $flowLyVersion'),
            panel([
              line(
                'Что нового',
                icon: CupertinoIcons.sparkles,
                note:
                    'Обновлённые настройки аккаунта, музыкальный профиль и выбор вида мини-плеера.',
              ),
              line(
                'Конфиденциальность',
                icon: CupertinoIcons.lock,
                note:
                    'Управление историей и скачивание данных доступны в настройках аккаунта.',
              ),
              line(
                'Лицензии',
                icon: CupertinoIcons.doc_text,
                tap: () => openDetail<void>(
                  context,
                  const LicensePage(
                    applicationName: 'FlowLy',
                    applicationVersion: flowLyVersion,
                  ),
                ),
              ),
            ]),
            gap,
            const Text(
              'Сделано с любовью к музыке',
              style: subtle,
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      ]),
    ];
    return AuthScreen(
      onBack: widget.onBack,
      sections: sections,
      guest: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          automaticallyImplyLeading: false,
          title: const Text('Настройки', style: ui.pageHeading),
        ),
        body: ListView(
          key: const ValueKey('settings-list'),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            accountGroup('Аккаунт', [
              accountItem(context, CupertinoIcons.person, 'Аккаунт', () {
                Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    builder: (ctx) => AuthScreen(
                      onAuthenticated: () => Navigator.of(ctx).pop(),
                    ),
                  ),
                );
              }, detail: 'Регистрация, вход и восстановление пароля'),
            ], gap: 6),
            ...sections,
          ],
        ),
      ),
    );
  }
}

class ArtistPicker extends StatefulWidget {
  static Future<List<String>?> open(
    BuildContext context,
    List<String> initial,
  ) => Navigator.of(context, rootNavigator: true).push<List<String>>(
    PageRouteBuilder<List<String>>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (ctx, _, _) => Scaffold(
        backgroundColor: Colors.black,
        appBar: detailHeader(ctx, 'Рекомендации'),
        body: ArtistPicker(initial: initial),
      ),
    ),
  );

  const ArtistPicker({
    super.key,
    required this.initial,
    this.title = 'Любимые исполнители',
  });
  final List<String> initial;
  final String title;

  @override
  State<ArtistPicker> createState() => _ArtistPickerState();
}

class _ArtistPickerState extends State<ArtistPicker> {
  final _controller = TextEditingController();
  final _api = FlowLyApiService.instance;
  late final List<String> _selected = List<String>.from(widget.initial);
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  late List<Map<String, dynamic>> _suggestions = [
    for (final name in widget.initial) <String, dynamic>{'name': name},
  ];
  bool _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final player = PlayerController.instance;
    final trending = <Map<String, dynamic>>[];
    final chart = <Map<String, dynamic>>[];
    final chosen = _suggestions;
    void refresh() {
      if (!mounted) return;
      setState(() {
        _suggestions = suggestedArtists(
          chosen: chosen,
          trending: trending,
          searches: player.recentSearchedArtists,
          popular: chart,
          history: chart.isEmpty ? player.recentlyPlayed : const [],
        );
      });
    }

    refresh();
    await Future.wait([
      _api.trendingArtists().then((rows) {
        trending.addAll(rows);
        refresh();
      }),
      () async {
        try {
          chart.addAll(await DeezerService.instance.fetchPopularArtists());
          refresh();
        } catch (_) {
          // Community and device suggestions remain available.
        }
      }(),
    ]);
    if (!mounted) return;
    final pictures = {
      for (final artist in [...chart, ...player.recentSearchedArtists])
        '${artist['name']}'.toLowerCase():
            artist['picture_medium'] ?? artist['picture'],
    };
    final missing = <Map<String, dynamic>>[];
    for (final artist in [...chosen, ...trending]) {
      final picture = pictures['${artist['name']}'.toLowerCase()];
      if (picture == null || picture == '') {
        missing.add(artist);
      } else {
        artist['picture_medium'] = picture;
      }
    }
    refresh();
    for (var i = 0; mounted && i < missing.length; i += 4) {
      await Future.wait(
        missing.skip(i).take(4).map((artist) async {
          final credit = await TrackMetadataService.instance.resolveArtist(
            ArtistCredit('${artist['name']}'),
          );
          artist['picture_medium'] = credit.picture;
        }),
      );
      refresh();
    }
  }

  void _toggle(String name) => setState(() {
    if (!_selected.remove(name) && name.isNotEmpty && _selected.length < 50) {
      _selected.add(name);
      if (_controller.text.trim().isNotEmpty) {
        unawaited(_api.recordArtistSelection(name));
      }
    }
  });

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final request = ++_request;
    if (query.isEmpty) {
      setState(() {
        _results = [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _loading = true);
      var result = <Map<String, dynamic>>[];
      if (_api.isConfigured) {
        try {
          result = await _api.searchArtists(query);
        } catch (_) {
          // Deezer search is available as a direct fallback.
        }
      }
      if (result.isEmpty) {
        try {
          result = await DeezerService.instance.searchArtists(query);
        } catch (_) {
          // Keep the picker usable and show an empty state if both fail.
        }
      }
      if (mounted && request == _request) {
        setState(() {
          _results = result;
          _loading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: SizedBox.expand(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
              Text(widget.title, style: heading),
              smallGap,
              Text('Выбрано ${_selected.length} из 50', style: subtle),
              gap,
            ],
            TextField(
              controller: _controller,
              onChanged: _search,
              decoration: fieldStyle(
                'Поиск исполнителей',
                CupertinoIcons.search,
              ),
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              section(
                _controller.text.isEmpty
                    ? 'Популярные сейчас'
                    : 'Результаты поиска',
              ),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child:
                  !_loading &&
                      (_controller.text.isEmpty ? _suggestions : _results)
                          .isEmpty
                  ? Center(
                      child: Text(
                        _controller.text.isEmpty
                            ? 'Ищите исполнителей по имени'
                            : 'Ничего не найдено',
                        style: subtle,
                      ),
                    )
                  : ArtistGrid(
                      artists: _controller.text.trim().isEmpty
                          ? _suggestions
                          : _results,
                      selected: _selected,
                      onTap: _toggle,
                    ),
            ),
            smallGap,
            primary(
              _selected.isEmpty ? 'Готово' : 'Готово · ${_selected.length}',
              () => Navigator.pop(context, _selected),
            ),
            smallGap,
          ],
        ),
      ),
    ),
  );
}
