import 'package:flowly/core/version.dart';
import '../profile/listening_stats.dart';
import 'package:flowly/design_system/style.dart' as ui;
import 'dart:async';

import '../profile/year_recap.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../../core/settings/playback_settings.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../../core/firebase/flowly_firebase.dart';
import '../auth/auth_screen.dart';
import '../player/player_controller.dart';
import 'artist_grid.dart';
import 'backup_section.dart';
import 'excluded_tag_chips.dart';
import 'playback_section.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _background = ui.canvas;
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
  final _revision = ValueNotifier<int>(0);
  final List<String> _preferredArtists = [];
  bool _loading = true;
  bool _saving = false;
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
    _revision.dispose();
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

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _revision.value++;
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
          _loadError =
              'Список любимых исполнителей сохранён на устройстве; синхронизация сервера недоступна';
        });
      return;
    }
    try {
      final data = await _api.fetchDiscoveryPreferences();
      if (!mounted) return;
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
              'Не удалось синхронизировать настройки рекомендаций; локальный список сохранён';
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
    if (_saving) return;
    setState(() => _saving = true);
    await _player.setFavoriteArtists(_preferredArtists);
    await _player.setExcludedTags(_excludedTags);
    if (!_api.isConfigured) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    try {
      await _api.saveDiscoveryPreferences(
        preferredArtists: List<String>.from(_preferredArtists),
        excludedTags: _excludedTags.toList(),
      );
      if (mounted) setState(() => _saving = false);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Любимые исполнители сохранены на устройстве, но не удалось синхронизировать сервер',
            ),
          ),
        );
      }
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

  void _toggleTag(String tag, bool excluded) {
    setState(() {
      if (excluded) {
        _excludedTags.add(tag);
      } else {
        _excludedTags.remove(tag);
      }
    });
    unawaited(_savePreferences());
  }

  void _push(Widget page) => Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => page,
    ),
  );

  /// A sub-page that follows this screen's state: its content is built again
  /// after every setState here.
  void _openPage(String title, List<Widget> Function() children) => _push(
    ValueListenableBuilder<int>(
      valueListenable: _revision,
      builder: (_, __, ___) => Scaffold(
        backgroundColor: _background,
        appBar: AppBar(backgroundColor: _background, title: Text(title)),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: children(),
        ),
      ),
    ),
  );

  List<Widget> _recommendationSettings() => [
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const _SettingsIcon(Icons.person_search_rounded),
      title: const Text('Любимые исполнители'),
      subtitle: Text(
        _preferredArtists.isEmpty
            ? 'Выберите исполнителей для рекомендаций'
            : _preferredArtists.join(', '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: _chooseArtists,
    ),
    ..._syncState(),
  ];

  List<Widget> _exclusionSettings() => [
    const Text(
      'Отмеченное не попадёт в рекомендации.',
      style: TextStyle(color: Color(0xFF9B9DA4)),
    ),
    const SizedBox(height: 12),
    ExcludedTagChips(
      labels: _tagLabels,
      excluded: _excludedTags,
      onChanged: _toggleTag,
    ),
    ..._syncState(),
  ];

  List<Widget> _syncState() => [
    if (_loading) const LinearProgressIndicator(),
    if (_loadError != null)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(_loadError!, style: ui.rowSubtitle),
      ),
    if (_saving)
      const Padding(
        padding: EdgeInsets.only(top: 12),
        child: LinearProgressIndicator(),
      ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    appBar: AppBar(
      backgroundColor: _background,
      automaticallyImplyLeading: false,
      title: const Text('Настройки', style: ui.pageHeading),
    ),
    body: ListView(
      key: const ValueKey('settings-list'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        if (!ui.defaultStyle)
          AnimatedBuilder(
            animation: ListeningStats.instance,
            builder: (_, child) {
              final stats = ListeningStats.instance.total;
              return Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: false ? ui.brand : ui.surfaceHigh,
                  borderRadius: BorderRadius.circular(false ? 6 : 22),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      false ? 'МОЙ ПРОФИЛЬ' : 'Слушаю в FlowLy',
                      style: TextStyle(
                        color: false ? Colors.black : ui.secondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${stats.seconds ~/ 60} мин',
                      style: TextStyle(
                        color: false ? Colors.black : Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Треков — ${stats.tracks.length}   •   Артистов — ${stats.artists.length}',
                      style: TextStyle(
                        color: false ? Colors.black : Colors.white70,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        const _SettingsSectionTitle('Аккаунт'),
        _SettingsGroup([
          _SettingsRow(
            icon: Icons.person_outline_rounded,
            title: 'Аккаунт',
            subtitle: FlowLyFirebase.auth?.currentUser == null
                ? 'Регистрация, вход и восстановление пароля'
                : 'Личные данные, безопасность и синхронизация',
            onTap: () async {
              final guest = FlowLyFirebase.auth?.currentUser == null;
              await Navigator.of(context, rootNavigator: guest).push(
                PageRouteBuilder<void>(
                  transitionDuration: Duration.zero,
                  reverseTransitionDuration: Duration.zero,
                  pageBuilder: (_, __, ___) => const AuthScreen(),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
          _SettingsRow(
            icon: Icons.star_outline_rounded,
            title: 'Рекомендации',
            subtitle: 'Любимые исполнители',
            onTap: () => _openPage('Рекомендации', _recommendationSettings),
          ),
          _SettingsRow(
            icon: Icons.block_rounded,
            title: 'Не рекомендовать',
            subtitle: 'Отмеченное не попадёт в рекомендации',
            onTap: () => _openPage('Не рекомендовать', _exclusionSettings),
          ),
          _SettingsRow(
            icon: Icons.insights_rounded,
            title: 'Музыкальный профиль',
            subtitle: 'Твои итоги года — в любое время',
            onTap: () => Navigator.of(context, rootNavigator: true).push(
              PageRouteBuilder<void>(
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (_, __, ___) => const YearRecapScreen(),
              ),
            ),
          ),
        ]),
        const _SettingsSectionTitle('Плеер'),
        _SettingsGroup([
          _SettingsRow(
            icon: Icons.music_note_rounded,
            title: 'Воспроизведение',
            subtitle: 'Качество звука, мобильный трафик, плавный переход',
            onTap: () =>
                _openPage('Воспроизведение', () => const [PlaybackSection()]),
          ),
          _SettingsRow(
            icon: Icons.download_rounded,
            title: 'Офлайн',
            subtitle: 'Загрузка музыки и управление',
            onTap: () => _openPage('Офлайн', () => const [OfflineSection()]),
          ),
        ]),
        const _SettingsSectionTitle('Приложение'),
        _SettingsGroup([
          _SettingsRow(
            icon: Icons.notifications_none_rounded,
            title: 'Уведомления',
            subtitle: 'Настройка уведомлений FlowLy',
            onTap: () => _openPage(
              'Уведомления',
              () => const [
                Text('Настройка появится после подключения сервера'),
              ],
            ),
          ),
          _SettingsRow(
            icon: Icons.palette_outlined,
            title: 'Внешний вид',
            subtitle: 'Тема оформления приложения',
            onTap: () =>
                _openPage('Внешний вид', () => const [_AppearanceSection()]),
          ),
          const _SettingsRow(
            icon: Icons.language_rounded,
            title: 'Язык',
            subtitle: 'Русский',
          ),
          _SettingsRow(
            icon: Icons.backup_outlined,
            title: 'Резервная копия',
            subtitle: 'Сохранение и восстановление библиотеки',
            onTap: () => _openPage(
              'Резервная копия',
              () => [BackupSection(onRestored: _applyRestored)],
            ),
          ),
        ]),
        const _SettingsSectionTitle('Информация'),
        _SettingsGroup([
          _SettingsRow(
            icon: Icons.info_outline_rounded,
            title: 'О приложении',
            subtitle: 'Версия и информация о приложении',
            onTap: () => _openPage(
              'О приложении',
              () => const [Text('FlowLy · $flowLyVersion · ${ui.target}')],
            ),
          ),
        ]),
      ],
    ),
  );
}

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PlaybackSettings.instance,
    builder: (context, _) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: const _SettingsIcon(Icons.gradient_rounded),
      title: const Text('Заливка нижней панели'),
      subtitle: const Text(
        'Продолжить фон мини-плеера под значками навигации',
        style: TextStyle(color: Color(0xFF9B9DA4)),
      ),
      value: PlaybackSettings.instance.barFill,
      onChanged: PlaybackSettings.instance.setBarFill,
    ),
  );
}

class _SettingsIcon extends StatelessWidget {
  const _SettingsIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    alignment: Alignment.center,
    decoration: const BoxDecoration(
      color: Color(0xFF23252B),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 21, color: Colors.white70),
  );
}

/// Rows of one section on a shared rounded card, divided by thin lines.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.rows);
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Material(
    color: ui.defaultStyle ? const Color(0xFF141519) : ui.surface,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0)
            const Divider(
              height: 1,
              thickness: 1,
              indent: 70,
              color: Color(0xFF24262C),
            ),
          rows[i],
        ],
      ],
    ),
  );
}

class ArtistPicker extends StatefulWidget {
  static Future<List<String>?> open(
    BuildContext context,
    List<String> initial,
  ) => Navigator.of(context, rootNavigator: true).push<List<String>>(
    PageRouteBuilder<List<String>>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) =>
          Scaffold(body: ArtistPicker(initial: initial)),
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
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Выбрано ${_selected.length} из 50',
                        style: const TextStyle(color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: () => Navigator.pop(context, _selected),
                  child: const Text('Готово'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: 'Найти исполнителя',
                prefixIcon: Icon(Icons.search_rounded),
                filled: true,
                fillColor: Color(0xFF1C1D24),
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.all(Radius.circular(32)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ArtistGrid(
                artists: _controller.text.trim().isEmpty
                    ? _suggestions
                    : _results,
                selected: _selected,
                onTap: _toggle,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
    child: Text(title, style: ui.sectionHeading),
  );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    leading: _SettingsIcon(icon),
    title: Text(title, style: ui.rowTitle),
    subtitle: Text(subtitle, style: ui.rowSubtitle),
    trailing: onTap == null
        ? null
        : const Icon(Icons.chevron_right_rounded, color: Color(0xFF8E8E8E)),
  );
}
