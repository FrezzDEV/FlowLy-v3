import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../design_system/style.dart';
import '../player/player_controller.dart';
import '../library/local_import.dart';
import '../player/animated_music_player.dart';
import '../player/draggable_player.dart';
import '../../core/ui/press_scale.dart';

final playerProvider = Provider((ref) => PlayerController.instance);

class Spotlight extends ConsumerWidget {
  const Spotlight({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final saved =
        player.playlistById(PlayerController.downloadsPlaylistId)?.tracks ?? [];
    final mix = [
      player.recommendations,
      saved,
      player.recentlyPlayed,
      player.popularTracks,
    ].firstWhere((songs) => songs.isNotEmpty, orElse: () => <PlayerTrack>[]);
    final track = mix.firstOrNull;
    const height = bold ? 302.0 : 206.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(bold ? 0 : 20, 0, bold ? 0 : 20, 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(bold ? 0 : 28),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedContainer(
                duration: motion(context, paletteMs),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    colors: [
                      canvas,
                      track?.color ??
                          (bold
                              ? const Color(0xff303d22)
                              : const Color(0xff59407a)),
                      brand,
                    ],
                  ),
                ),
              ),
              if (track != null && track.imageUrl != null)
                Positioned.fill(
                  left: bold ? 0 : 120,
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: AlbumCover(track: track, size: height),
                  ),
                ),
              const CustomPaint(painter: _Contours()),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                    colors: [Color(0xf208090b), Colors.transparent],
                  ),
                ),
              ),
              Positioned(
                left: 22,
                right: 22,
                top: 22,
                bottom: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.graphic_eq_rounded, size: 20, color: brand),
                        SizedBox(width: 8),
                        Text(
                          bold ? 'FLOWLY  /  01' : 'ПЕРСОНАЛЬНЫЙ МИКС',
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        bold ? 'ТВОЙ\nПОТОК.' : 'Твоя волна',
                        style: TextStyle(
                          height: .98,
                          letterSpacing: bold ? -3 : -1.5,
                          fontSize: bold ? 60 : 36,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (track == null)
                      const ImportAudio(large: true)
                    else
                      Row(
                        children: [
                          PressScale(
                            builder: (change) => InkWell(
                              onHighlightChanged: change,
                              onTap: () {
                                player.playTrack(track, queue: mix);
                                draggablePlayerKey.currentState?.open();
                              },
                              child: const CircleAvatar(
                                backgroundColor: brand,
                                radius: 25,
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.black,
                                  size: 36,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Contours extends CustomPainter {
  const _Contours();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (int i = 0; i < 34; i++) {
      pen.color = Color.lerp(brand, secondary, i / 34)!.withValues(alpha: .62);
      final path = Path();
      for (int j = 0; j <= 125; j++) {
        final t = j * math.pi * 2 / 125;
        final radius =
            (.21 + i * .009 + .07 * math.sin(3 * t + i * .06)) * size.width;
        final x = size.width * .81 + radius * math.cos(t);
        final y = size.height * .37 + radius * math.sin(t) * .84;
        if (j == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(_Contours oldDelegate) => false;
}

class ContinueList extends StatelessWidget {
  const ContinueList({super.key});
  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final history = player.recentlyPlayed.take(5).toList();
    return Column(
      children: [
        for (final (i, song) in history.indexed)
          TweenAnimationBuilder<double>(
            key: ValueKey((song.title, song.artist, i)),
            duration: motion(context, 300 + i * 40),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0, end: 1),
            builder: (_, v, child) => Opacity(
              opacity: v,
              child: Transform.translate(
                offset: Offset(0, 16 * (1 - v)),
                child: child,
              ),
            ),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: AlbumCover(track: song, size: 48),
              title: Text(
                song.title,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
              subtitle: Text(
                song.artist,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
              trailing: const Icon(Icons.arrow_outward_rounded, color: brand),
              onTap: () => player.playTrack(song, queue: history),
            ),
          ),
      ],
    );
  }
}
