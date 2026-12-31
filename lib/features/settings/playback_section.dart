import '../../core/settings/audio_effects.dart';
import '../../core/storage/track_storage.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

import '../../core/settings/playback_settings.dart';
import '../player/player_controller.dart';
import 'detail.dart';
import 'catalog_access.dart';

class PlaybackSection extends StatelessWidget {
  const PlaybackSection({super.key});
  @override
  Widget build(BuildContext context) {
    final settings = PlaybackSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          section('Качество звука'),
          panel([
            for (final item in AudioQuality.values)
              line(
                item.label,
                note: item.description,
                tap: () => settings.setQuality(item),
                end: item == settings.quality
                    ? const Icon(CupertinoIcons.check_mark, size: 20)
                    : const SizedBox.shrink(),
              ),
          ]),
          section('Мобильный интернет'),
          panel([
            toggle(
              'Экономия трафика',
              settings.dataSaver,
              settings.setDataSaver,
              note: 'Снижать качество в мобильной сети',
            ),
          ]),
          section('Эквалайзер'),
          ListenableBuilder(
            listenable: AudioEffects.instance,
            builder: (_, _) {
              final effects = AudioEffects.instance;
              const names = ['Бас', 'Средние', 'Высокие'];
              return panel([
                for (final (i, db) in effects.gains.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 80,
                          child: Text(names[i], style: subtle),
                        ),
                        Expanded(
                          child: Slider(
                            value: db.toDouble(),
                            min: -9,
                            max: 9,
                            divisions: 18,
                            activeColor: Colors.white,
                            onChanged: (v) => effects.change(i, v.round()),
                          ),
                        ),
                        Text('$db дБ', style: subtle),
                      ],
                    ),
                  ),
                toggle(
                  'Выравнивание громкости',
                  effects.normalize,
                  effects.setNormalize,
                  note: effects.unsupported
                      ? 'Аудиоэффект недоступен на этом устройстве'
                      : 'Снижать перепады громкости на Android 9 и новее',
                ),
              ]);
            },
          ),
          section('Переход между треками'),
          panel([
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Text(
                    settings.fadeSeconds == 0
                        ? 'Выключен'
                        : '${settings.fadeSeconds} сек',
                    style: rowStyle,
                  ),
                  Slider(
                    value: settings.fadeSeconds.toDouble(),
                    min: 0,
                    max: 12,
                    divisions: 12,
                    thumbColor: Colors.white,
                    activeColor: Colors.white,
                    onChanged: (v) => settings.setFadeSeconds(v.round()),
                  ),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('0 сек', style: subtle),
                      Text('12 сек', style: subtle),
                    ],
                  ),
                ],
              ),
            ),
          ]),
          gap,
          const Text(
            'Если следующий трек подготовлен, он начнётся до окончания текущего. При 0 сек треки идут без паузы.',
            style: subtle,
          ),
          section('Токены доступа'),
          const CatalogAccess(),
        ],
      ),
    );
  }
}

class OfflineSection extends StatefulWidget {
  const OfflineSection({super.key});
  @override
  State<OfflineSection> createState() => _OfflineState();
}

class _OfflineState extends State<OfflineSection> {
  final player = PlayerController.instance;
  final settings = PlaybackSettings.instance;
  late Future<int> bytes = player.downloadedBytes();
  late Future<TrackFolder> folder = TrackFolder.current();

  Future<void> _storage(TrackFolder current) async {
    final selected = await openDetail<TrackFolder>(
      context,
      _StoragePage(current),
    );
    if (selected != null && mounted) {
      setState(() => folder = Future.value(selected));
    }
  }

  late Set<String> files = _files();
  Set<String> _files() => player.savedTracks
      .map((t) => t.localAudioPath)
      .whereType<String>()
      .toSet();
  @override
  void initState() {
    super.initState();
    player.addListener(_changed);
  }

  @override
  void dispose() {
    player.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final next = _files();
    if (next.length == files.length && files.containsAll(next)) return;
    setState(() {
      files = next;
      bytes = player.downloadedBytes();
    });
  }

  Future<void> _confirm(bool offlineOnly) async {
    final ok = await openDetail<bool>(
      context,
      Builder(
        builder: (ctx) => DetailPage('Удаление загрузок', [
          intro(
            offlineOnly
                ? 'Удалить офлайн-рекомендации?'
                : 'Удалить все загрузки?',
            offlineOnly
                ? 'Скачанные вручную треки останутся.'
                : 'Аудиофайлы будут удалены с устройства.',
          ),
          primary('Отмена', () => Navigator.pop(ctx)),
          gap,
          primary('Удалить', () => Navigator.pop(ctx, true), outline: true),
        ], art: Glass.download),
      ),
    );
    if (ok == true && mounted) {
      try {
        await player.removeAllDownloads(offlineOnly: offlineOnly);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось очистить загрузки')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (_, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Память устройства',
          textAlign: TextAlign.center,
          style: heading,
        ),
        FutureBuilder<int>(
          future: bytes,
          builder: (_, s) {
            final mb = (s.data ?? 0) / 1048576;
            return intro(
              !s.hasData
                  ? '—'
                  : mb >= 1024
                  ? '${(mb / 1024).toStringAsFixed(1)} ГБ'
                  : '${mb.round()} МБ',
              'Скачано треков · ${files.length}',
            );
          },
        ),
        section('Загрузки'),
        panel([
          FutureBuilder<TrackFolder>(
            future: folder,
            builder: (_, snapshot) => line(
              'Папка для треков',
              icon: CupertinoIcons.folder,
              note: snapshot.data?.label ?? '…',
              tap: snapshot.hasData
                  ? () => _storage(snapshot.requireData)
                  : null,
            ),
          ),
          toggle(
            'Только по Wi-Fi',
            settings.wifiOnly,
            (v) => settings.setOption('wifiOnly', v),
            icon: CupertinoIcons.wifi,
            note: 'Для автозагрузки рекомендаций',
          ),
          toggle(
            'Автозагрузка',
            settings.autoOffline,
            (v) {
              settings.setAutoOffline(v);
              if (v) player.topUpOffline();
            },
            icon: CupertinoIcons.arrow_down_circle,
            note: 'До ${PlayerController.offlineBatch} треков офлайн',
          ),
        ]),
        gap,
        panel([
          line(
            'Очистить офлайн-рекомендации',
            icon: CupertinoIcons.sparkles,
            tap: () => _confirm(true),
          ),
          line(
            'Удалить все загрузки',
            icon: CupertinoIcons.trash,
            tap: () => _confirm(false),
          ),
        ]),
      ],
    ),
  );
}

class _StoragePage extends StatefulWidget {
  const _StoragePage(this.current);
  final TrackFolder current;

  @override
  State<_StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<_StoragePage> {
  bool busy = false;
  String? error;

  Future<void> _select({bool internal = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final selected = internal
          ? TrackFolder.internal
          : await TrackFolder.choose();
      if (selected == null || !mounted) return;
      await selected.select();
      if (mounted) Navigator.pop(context, selected);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Нет доступа к папке. Попробуйте выбрать другую.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => DetailPage('Папка для треков', [
    section('Новые загрузки'),
    panel([
      choice(
        'В приложении',
        widget.current.uri == null,
        busy ? null : () => _select(internal: true),
        icon: CupertinoIcons.device_phone_portrait,
        note: 'Файлы удалятся вместе с приложением',
      ),
      choice(
        'Выбрать папку',
        widget.current.uri != null,
        busy ? null : () => _select(),
        icon: CupertinoIcons.folder,
        note: widget.current.uri == null
            ? 'На устройстве или карте памяти'
            : widget.current.label,
      ),
    ]),
    gap,
    const Text(
      'Выбор действует для новых треков и офлайн-рекомендаций. Уже скачанные файлы останутся на своих местах.',
      style: subtle,
    ),
    gap,
    const Text(
      'В выбранной папке треки видны другим приложениям с доступом к ней. При удалении загрузки из FlowLy удаляется и файл.',
      style: subtle,
    ),
    if (error != null) ...[gap, Text(error!, style: rowStyle)],
  ]);
}
