import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/metadata/track_metadata.dart';
import 'listening_stats.dart';
import 'profile_screen.dart' show listenedText, monthTitle;

/// The year that has something to tell: the current one, or the latest that
/// was listened in.
({int year, MonthStats stats, String? bestMonth}) yearSummary(
  Map<String, MonthStats> months,
  int currentYear,
) {
  final years = {
    for (final key in months.keys) int.tryParse(key.split('-').first) ?? 0,
  };
  final year = years.contains(currentYear) || years.isEmpty
      ? currentYear
      : years.reduce((a, b) => a > b ? a : b);
  final total = MonthStats();
  String? best;
  for (final entry in months.entries) {
    if (!entry.key.startsWith('$year-')) continue;
    total.merge(entry.value);
    if (best == null || entry.value.seconds > months[best]!.seconds) {
      best = entry.key;
    }
  }
  return (year: year, stats: total, bestMonth: best);
}

/// The listening of a year told as full-screen stories. Open at any time.
class YearRecapScreen extends StatefulWidget {
  const YearRecapScreen({super.key});

  @override
  State<YearRecapScreen> createState() => _YearRecapScreenState();
}

class _YearRecapScreenState extends State<YearRecapScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _timer =
      AnimationController(vsync: this, duration: const Duration(seconds: 7))
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _step(1);
        });
  ImageProvider? _portrait;
  ImageProvider? _cover;

  Future<void> _prepare() async {
    await ListeningStats.instance.load();
    if (!mounted) return;
    final stats = yearSummary(
      ListeningStats.instance.months,
      DateTime.now().year,
    ).stats;
    final artists = topOf(stats.artists, 1);
    final tracks = topOf(stats.tracks, 1);
    final player = PlayerController.instance;
    final known = [
      player.currentTrack,
      ...player.recentlyPlayed,
      for (final p in player.playlists) ...p.tracks,
    ];
    setState(() {});
    if (artists.isNotEmpty) {
      final name = artists.first.key;
      final artist = known
          .where((t) => t.artist == name && (t.artistImageUrl ?? '').isNotEmpty)
          .firstOrNull;
      _preload(
        true,
        () async =>
            artist?.artistImageUrl ??
            (await TrackMetadataService.instance.resolveArtist(
              ArtistCredit(name),
            )).picture,
      );
    }
    if (tracks.isNotEmpty) {
      final label = tracks.first.key;
      _preload(false, () async {
        final item = known
            .where(
              (t) =>
                  '${t.artist} - ${t.title}' == label &&
                  (t.imageUrl ?? '').isNotEmpty,
            )
            .firstOrNull;
        if (item != null) return item.imageUrl;
        final rows = await DeezerService.instance.searchTracks(label, limit: 5);
        return rows
            .where(
              (t) =>
                  '${t.artist} - ${t.title}'.toLowerCase() ==
                  label.toLowerCase(),
            )
            .firstOrNull
            ?.albumCoverUrl;
      });
    }
  }

  Future<void> _preload(
    bool portrait,
    Future<String?> Function() resolve,
  ) async {
    try {
      final url = await resolve();
      if (!mounted || url == null || url.isEmpty) return;
      final image = NetworkImage(url);
      await precacheImage(image, context, onError: (_, __) {});
      if (mounted)
        setState(() {
          if (portrait) {
            _portrait = image;
          } else {
            _cover = image;
          }
        });
    } catch (_) {
      /* Offline stories still show the listening totals. */
    }
  }

  Widget _art(bool portrait) {
    final image = portrait ? _portrait : _cover;
    final fallback = ColoredBox(
      color: Colors.white12,
      child: Center(
        child: Icon(
          portrait ? Icons.person_rounded : Icons.music_note_rounded,
          size: 80,
          color: Colors.white70,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(portrait ? 90 : 22),
      child: SizedBox.square(
        dimension: 180,
        child: image == null
            ? fallback
            : Image(
                image: image,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
              ),
      ),
    );
  }

  int _page = 0;
  int _count = 1;

  static const _colors = [
    [Color(0xFF8E54E9), Color(0xFF1B0F3B)],
    [Color(0xFF1DB954), Color(0xFF06281A)],
    [Color(0xFFFF5E9C), Color(0xFF3A0B24)],
    [Color(0xFFFF8A3D), Color(0xFF3B1504)],
    [Color(0xFF1E88E5), Color(0xFF07213C)],
    [Color(0xFFE5484D), Color(0xFF2E0A0C)],
    [Color(0xFF00BFA6), Color(0xFF04302B)],
  ];

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _timer.stop();
    } else if (!_timer.isAnimating) {
      _timer.forward();
    }
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  void _step(int by) {
    final next = (_page + by).clamp(0, _count - 1);
    // The last story stays until it is closed.
    if (next == _page && by > 0) return;
    setState(() => _page = next);
    if (!MediaQuery.disableAnimationsOf(context)) _timer.forward(from: 0);
  }

  Widget _summary(MonthStats stats, String? bestMonth) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      children: [
        _small('Время прослушивания'),
        const SizedBox(height: 6),
        _big(listenedText(stats.seconds)),
        const SizedBox(height: 18),
        Row(
          children: [
            for (final metric in {
              'Треков': stats.tracks.length,
              'Исполнителей': stats.artists.length,
              'Жанров': stats.genres.length,
            }.entries)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${metric.value}',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      metric.key,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (bestMonth != null) ...[
          const SizedBox(height: 18),
          _small('Самый активный месяц'),
          _small(monthTitle(bestMonth)),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final summary = yearSummary(
      ListeningStats.instance.months,
      DateTime.now().year,
    );
    final pages = _pages(summary.year, summary.stats, summary.bestMonth);
    _count = pages.length;
    final page = _page.clamp(0, _count - 1);
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => _step(
          details.localPosition.dx < MediaQuery.sizeOf(context).width / 3
              ? -1
              : 1,
        ),
        onLongPressStart: (_) => _timer.stop(),
        onLongPressEnd: MediaQuery.disableAnimationsOf(context)
            ? null
            : (_) => _timer.forward(),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _colors[page % _colors.length],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < _count; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: AnimatedBuilder(
                              animation: _timer,
                              builder: (context, _) => LinearProgressIndicator(
                                value: i < page
                                    ? 1
                                    : i == page
                                    ? _timer.value
                                    : 0,
                                minHeight: 3,
                                color: Colors.white,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Закрыть',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(child: pages[page]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _pages(int year, MonthStats stats, String? bestMonth) {
    if (stats.seconds == 0) {
      return [
        _story([
          _small('Твои итоги $year'),
          _big('Пока пусто'),
          _small('Включите музыку — и здесь появится ваша история.'),
        ]),
      ];
    }
    final artists = topOf(stats.artists);
    final tracks = topOf(stats.tracks);
    final genres = topOf(stats.genres);
    final parts = topOf(stats.dayParts, 1);
    final minutes = stats.seconds ~/ 60;
    return [
      _story([
        _big('Твой $year'),
        _small('Посмотрим, что звучало. Нажимай, чтобы листать.'),
      ]),
      _story([
        _small('Ты слушал музыку'),
        _big('$minutes мин'),
        _small(
          minutes >= 60
              ? 'Это ${listenedText(stats.seconds)}'
              : 'Всё только начинается',
        ),
      ]),
      if (artists.isNotEmpty)
        _story([
          _small('Исполнитель года'),
          _art(true),
          _big(artists.first.key),
          _small(listenedText(artists.first.value)),
          _small(
            'Прослушиваний треков — ${stats.artistPlays[artists.first.key] ?? "нет данных"}',
          ),
        ]),
      if (tracks.isNotEmpty)
        _story([
          _small('Трек года'),
          _art(false),
          _big(tracks.first.key),
          _small(listenedText(tracks.first.value)),
          _small(
            'Прослушиваний — ${stats.trackPlays[tracks.first.key] ?? "нет данных"}',
          ),
          _small(
            '${(100 * tracks.first.value / stats.seconds).toStringAsFixed(1).replaceAll('.', ',')}% времени прослушивания за год',
          ),
        ]),
      if (artists.isNotEmpty)
        _story([_big('Топ исполнителей'), ..._ranking(artists)]),
      if (tracks.isNotEmpty) _story([_big('Топ треков'), ..._ranking(tracks)]),
      if (genres.isNotEmpty) _story([_big('Твои жанры'), ..._ranking(genres)]),
      _story([
        if (bestMonth != null) ...[
          _small('Самый музыкальный месяц'),
          _big(monthTitle(bestMonth)),
        ],
        if (parts.isNotEmpty)
          _small('Чаще всего слушаешь ${parts.first.key.toLowerCase()}'),
      ]),
      _story([
        _big('Итоги $year'),
        _summary(stats, bestMonth),
        if (artists.isNotEmpty)
          _small('Исполнитель года • ${artists.first.key}'),
        if (tracks.isNotEmpty) _small('Трек года • ${tracks.first.key}'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () {
            _timer.stop();
            SharePlus.instance.share(
              ShareParams(
                text: [
                  'Мои итоги $year в FlowLy',
                  '$minutes минут музыки',
                  if (artists.isNotEmpty)
                    'Исполнитель года: ${artists.first.key}',
                  if (tracks.isNotEmpty) 'Трек года: ${tracks.first.key}',
                ].join('\n'),
              ),
            );
          },
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
          ),
          icon: const Icon(Icons.share_rounded),
          label: const Text('Поделиться'),
        ),
      ]),
    ];
  }

  Widget _story(List<Widget> children) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final child in children)
        Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: child),
    ],
  );

  Widget _big(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(
      fontSize: 40,
      height: 1.1,
      fontWeight: FontWeight.w900,
      color: Colors.white,
    ),
  );

  Widget _small(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 17, height: 1.4, color: Colors.white),
  );

  List<Widget> _ranking(List<MapEntry<String, int>> top) => [
    for (var i = 0; i < top.length; i++)
      Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              '${i + 1}',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          Expanded(
            child: Text(
              top[i].key,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            listenedText(top[i].value),
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
        ],
      ),
  ];
}
