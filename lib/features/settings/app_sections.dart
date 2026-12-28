import '../../navigation/main_bar.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

import '../../core/settings/playback_settings.dart';
import '../player/animated_music_player.dart' show AlbumCover;
import '../player/player_controller.dart';
import '../player/draggable_player.dart' show miniPlayerRadius;
import '../player/track_backdrop.dart';
import 'detail.dart';

class NotificationsSection extends StatelessWidget {
  const NotificationsSection({super.key});
  @override
  Widget build(BuildContext context) {
    final s = PlaybackSettings.instance;
    const labels = [
      'Новые релизы',
      'Приглашения в комнаты',
      'Рекомендации',
      'Новости FlowLy',
    ];
    const icons = [
      CupertinoIcons.music_note,
      CupertinoIcons.person_2,
      CupertinoIcons.sparkles,
      CupertinoIcons.bell,
    ];
    return ListenableBuilder(
      listenable: s,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          section('Что присылать'),
          panel([
            for (final (i, label) in labels.indexed)
              toggle(
                label,
                s.notification(i),
                (v) => s.setOption('notification$i', v),
                icon: icons[i],
              ),
          ]),
          gap,
          panel([
            line(
              'Настройки устройства',
              icon: CupertinoIcons.device_phone_portrait,
              end: const Icon(CupertinoIcons.arrow_up_right_square),
              tap: () async {
                try {
                  await s.openNotificationSettings();
                } catch (_) {
                  if (context.mounted)
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Откройте уведомления FlowLy в настройках Android.',
                        ),
                      ),
                    );
                }
              },
            ),
          ]),
          gap,
          const Text(
            'Выбор сохранится на устройстве. Рассылка уведомлений пока не подключена.',
            style: subtle,
          ),
        ],
      ),
    );
  }
}

class AppearanceSection extends StatelessWidget {
  const AppearanceSection({super.key});
  @override
  Widget build(BuildContext context) {
    final s = PlaybackSettings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Предпросмотр',
            textAlign: TextAlign.center,
            style: subtle,
          ),
          gap,
          const _Preview(),
          gap,
          section('Мини-плеер'),
          panel([
            choice(
              'Вместе с панелью',
              !s.floating,
              () => s.setOption('floating', false),
              icon: CupertinoIcons.rectangle_dock,
              note: 'Скругление только сверху',
            ),
            choice(
              'Отдельная карточка',
              s.floating,
              () => s.setOption('floating', true),
              icon: CupertinoIcons.rectangle,
              note: 'Скругление со всех сторон',
            ),
            if (!s.floating)
              toggle(
                'Заливка нижней панели',
                s.barFill,
                s.setBarFill,
                icon: CupertinoIcons.layers,
                note: 'Использовать цвета обложки',
              ),
          ]),
          section('Анимация'),
          panel([
            if (!s.reduceMotion)
              toggle(
                'Движение частиц',
                s.particles,
                (v) => s.setOption('particles', v),
                icon: CupertinoIcons.sparkles,
              ),
            toggle(
              'Уменьшить движение',
              s.reduceMotion,
              (v) => s.setOption('reduceMotion', v),
              icon: CupertinoIcons.minus_circle,
            ),
          ]),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview();
  @override
  Widget build(BuildContext context) {
    final s = PlaybackSettings.instance;
    final p = PlayerController.instance;
    return ListenableBuilder(
      listenable: p,
      builder: (_, _) {
        final t = p.currentTrack;
        final empty = t.title.isEmpty;
        return Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xff09090a),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
          ),
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              SizedBox(
                height: 238,
                width: double.infinity,
                child: empty
                    ? Image.asset(
                        'assets/settings/preview.png',
                        cacheWidth: 900,
                        fit: BoxFit.cover,
                      )
                    : AlbumCover(track: t, size: 340),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black87],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: s.floating ? 10 : 0),
                child: Column(
                  children: [
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: s.floating
                            ? BorderRadius.circular(14)
                            : const BorderRadius.vertical(
                                top: Radius.circular(miniPlayerRadius),
                              ),
                        color: empty
                            ? const Color(0xff342634)
                            : trackBackdropColor(t),
                      ),
                      child: Stack(
                        children: [
                          if (!empty)
                            Positioned.fill(child: TrackBackdrop(track: t)),
                          Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(5),
                                      child: empty
                                          ? Image.asset(
                                              'assets/settings/preview.png',
                                              width: 38,
                                              height: 38,
                                              cacheWidth: 130,
                                              fit: BoxFit.cover,
                                            )
                                          : AlbumCover(track: t, size: 38),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            empty ? 'FlowLy' : t.title,
                                            style: rowStyle.copyWith(
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          Text(
                                            empty ? 'Мини-плеер' : t.artist,
                                            style: subtle.copyWith(
                                              fontSize: 11,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.skip_previous_rounded,
                                      size: 21,
                                    ),
                                    const SizedBox(width: 9),
                                    Icon(
                                      p.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 9),
                                    const Icon(
                                      Icons.skip_next_rounded,
                                      size: 21,
                                    ),
                                  ],
                                ),
                              ),
                              if (s.joined) _icons(),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (!s.joined)
                      ColoredBox(
                        color: const Color(0xff09090a),
                        child: _icons(),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _icons() => const SizedBox(
    height: 46,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        Icon(Icons.home_rounded, size: 21, color: Colors.white54),
        Icon(Icons.search_rounded, size: 21, color: Colors.white54),
        LibraryNavIcon(color: Colors.white54),
        Icon(Icons.settings_rounded, size: 22),
      ],
    ),
  );
}
