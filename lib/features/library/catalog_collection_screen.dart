import 'package:flowly/core/ui/track_count.dart';
import '../../navigation/main_bar.dart';
import '../artist/artist_photo.dart';
import 'dart:math' show min;

import 'package:material_ui/material_ui.dart';

import '../../navigation/reveal_stagger.dart';
import '../player/draggable_player.dart';
import '../player/player_controller.dart';
import 'playlist_sheets.dart';

class CatalogCollectionScreen extends StatelessWidget {
  const CatalogCollectionScreen({
    super.key,
    required this.title,
    required this.tracks,
    this.imageUrl,
    this.trackCount,
    this.albumId,
    this.backButtonKey,
  });

  final String title;
  final List<PlayerTrack> tracks;
  final String? imageUrl;
  final int? trackCount;
  final int? albumId;
  final GlobalKey? backButtonKey;

  @override
  Widget build(BuildContext context) {
    final controller = PlayerController.instance;
    final artist = tracks.isEmpty ? '' : tracks.first.artist;
    final totalDuration = tracks.fold<int>(
      0,
      (sum, track) => sum + track.duration.inSeconds,
    );
    final screenSize = MediaQuery.sizeOf(context);
    final coverHeightLimit = screenSize.height < 700
        ? screenSize.height * .24
        : screenSize.height * .42;
    final coverSize = min(min(screenSize.width - 64, 390.0), coverHeightLimit);
    String formatDuration(int seconds) =>
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFF050505),
        appBar: AppBar(
          automaticallyImplyLeading: backButtonKey == null,
          leading: IconButton(
            key: backButtonKey,
            tooltip: 'Назад',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded, size: 29),
          ),
          title: const SizedBox.shrink(),
          backgroundColor: const Color(0xFF050505),
          surfaceTintColor: Colors.transparent,
          actions: _albumActions(context, controller),
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            32 + MainTabs.insetOf(context),
          ),
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(25),
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: imageUrl != null && imageUrl!.isNotEmpty
                      ? Image.network(
                          imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _albumArtworkFallback(),
                        )
                      : _albumArtworkFallback(),
                ),
              ),
            ),
            const SizedBox(height: 25),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 37,
                height: 1.08,
                fontWeight: FontWeight.w800,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 12),
            if (artist.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ClipOval(
                    child: ArtistPhoto(
                      artist,
                      tracks.first.artistImageUrl,
                      size: 38,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 19,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 16),
            Text(
              'Альбом  •  ${trackCountLabel(trackCount ?? tracks.length)}  •  ${totalDuration == 0 ? '—' : '${totalDuration ~/ 60} мин'}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 16),
            ),
            const SizedBox(height: 27),
            LayoutBuilder(
              builder: (context, constraints) {
                final play = SizedBox(
                  height: 58,
                  child: ElevatedButton.icon(
                    onPressed: tracks.isEmpty
                        ? null
                        : () {
                            controller.playTrack(tracks.first, queue: tracks);
                            draggablePlayerKey.currentState?.open();
                          },
                    icon: const Icon(Icons.play_arrow_rounded, size: 29),
                    label: const Text(
                      'Слушать',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      disabledBackgroundColor: Colors.white24,
                      shape: const StadiumBorder(),
                    ),
                  ),
                );
                final actions = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _AlbumActionButton(
                      icon: Icons.shuffle_rounded,
                      tooltip: 'Перемешать',
                      onPressed: tracks.isEmpty
                          ? null
                          : () {
                              final index =
                                  DateTime.now().microsecondsSinceEpoch %
                                  tracks.length;
                              controller.playTrack(
                                tracks[index],
                                queue: tracks,
                              );
                              draggablePlayerKey.currentState?.open();
                            },
                    ),
                    const SizedBox(width: 10),
                    _AlbumActionButton(
                      icon: Icons.download_rounded,
                      tooltip: 'Скачать альбом',
                      onPressed: tracks.isEmpty
                          ? null
                          : () async {
                              final failures = await controller.downloadTracks(
                                tracks,
                              );
                              if (!context.mounted || failures.isEmpty) {
                                return;
                              }
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Не удалось скачать: ${trackCountLabel(failures.length)}.',
                                  ),
                                ),
                              );
                            },
                    ),
                  ],
                );
                final fontSize = MediaQuery.textScalerOf(context).scale(18);
                if (constraints.maxWidth < 136 + 58 + fontSize * 4.5) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      play,
                      const SizedBox(height: 10),
                      Center(child: actions),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: play),
                    const SizedBox(width: 10),
                    actions,
                  ],
                );
              },
            ),
            const SizedBox(height: 34),
            ...List<Widget>.generate(tracks.length, (index) {
              final track = tracks[index];
              final isCurrent =
                  (controller.currentTrack.deezerId != null &&
                      controller.currentTrack.deezerId == track.deezerId) ||
                  (controller.currentTrack.title == track.title &&
                      controller.currentTrack.artist == track.artist);
              final isPlaying = isCurrent && controller.isPlaying;
              return RevealStagger(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 29,
                        child: Text(
                          (index + 1).toString(),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onLongPress: () =>
                              showSaveTrackToPlaylistSheet(context, track),
                          onTap: () {
                            controller.playTrack(track, queue: tracks);
                            draggablePlayerKey.currentState?.open();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        formatDuration(track.duration.inSeconds),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 42,
                        height: 42,
                        child: IconButton(
                          tooltip: isPlaying ? 'Пауза' : 'Воспроизвести',
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            if (isCurrent) {
                              controller.togglePlay();
                            } else {
                              controller.playTrack(track, queue: tracks);
                              draggablePlayerKey.currentState?.open();
                            }
                          },
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 25,
                          ),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF151515),
                            side: const BorderSide(
                              color: Color(0xFF292929),
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  List<Widget> _albumActions(
    BuildContext context,
    PlayerController controller,
  ) {
    final id = albumId;
    if (id == null) return const [];
    final isSaved = controller.isAlbumSaved(id);
    final canChange = isSaved || tracks.isNotEmpty;
    final actionLabel = isSaved ? 'Убрать из библиотеки' : 'Сохранить альбом';

    Future<void> setSaved(bool save) async {
      // The menu can stay open while the library changes.
      if (controller.isAlbumSaved(id) == save) return;
      final saved = await controller.toggleSavedAlbum(
        albumId: id,
        title: title,
        tracks: tracks,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              saved
                  ? 'Альбом сохранён в библиотеке'
                  : 'Альбом удалён из библиотеки',
            ),
          ),
        );
    }

    return [
      IconButton(
        tooltip: actionLabel,
        onPressed: canChange ? () => setSaved(!isSaved) : null,
        icon: Icon(
          isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
        ),
      ),
      PopupMenuButton<bool>(
        tooltip: 'Дополнительно',
        color: const Color(0xFF202020),
        onSelected: setSaved,
        itemBuilder: (_) => [
          PopupMenuItem(
            value: !isSaved,
            enabled: canChange,
            child: Text(actionLabel),
          ),
        ],
        icon: const Icon(Icons.more_vert_rounded),
      ),
      const SizedBox(width: 8),
    ];
  }

  Widget _albumArtworkFallback() => Container(
    color: const Color(0xFF202126),
    alignment: Alignment.center,
    child: const Icon(Icons.album_rounded, size: 88, color: Colors.white54),
  );
}

class _AlbumActionButton extends StatelessWidget {
  const _AlbumActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 58,
    height: 58,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white, size: 23),
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xFF080808),
        side: const BorderSide(color: Color(0xFF424242), width: 1.4),
      ),
    ),
  );
}
