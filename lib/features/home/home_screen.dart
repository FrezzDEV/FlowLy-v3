import '../../navigation/main_bar.dart';
import '../library/community_playlists.dart';
import 'spotlight.dart';
import 'package:flowly/design_system/style.dart' as ui;
import '../../core/ui/library_gradients.dart';
import '../../core/ui/flowly_sheet.dart';
import '../../core/ui/press_scale.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';

import '../../navigation/circle_reveal_route.dart';
import '../player/player_controller.dart';
import '../library/playlist_detail_screen.dart';
import '../player/draggable_player.dart';
import 'new_releases.dart';

const _muted = Color(0xFFA5A6AC);

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlayerController.instance,
      builder: (context, _) => SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
              sliver: SliverToBoxAdapter(child: _header()),
            ),
            if (!ui.defaultStyle) const SliverToBoxAdapter(child: Spotlight()),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(child: _sectionTitle('Недавние')),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [_quickGrid()],
                ),
              ),
            ),
            // Not const: a rebuild lets it notice new favorite artists.
            // ignore: prefer_const_constructors
            SliverToBoxAdapter(child: NewReleasesSection()),
            const SliverToBoxAdapter(child: CommunitySection()),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 28),
              sliver: SliverToBoxAdapter(child: _popularSection()),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 28),
              sliver: SliverToBoxAdapter(child: _mixSection()),
            ),
            SliverPadding(
              padding: EdgeInsets.only(bottom: 28 + MainTabs.insetOf(context)),
              sliver: SliverToBoxAdapter(child: _recentSection(context)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        const CustomPaint(
          key: ValueKey('home-app-icon'),
          size: Size.square(38),
          painter: _AppIconPainter(),
        ),
        const SizedBox(width: 10),
        const Text('Flow', style: ui.pageHeading),
        Text('Ly', style: ui.pageHeading.copyWith(color: FlowLyAccent.color)),
      ],
    );
  }

  Widget _sectionTitle(
    String title, {
    String? action,
    VoidCallback? onAction,
  }) => Row(
    children: [
      Text(title, style: ui.sectionHeading),
      const Spacer(),
      if (action != null)
        TextButton(
          onPressed: onAction,
          child: Text(
            action,
            style: const TextStyle(color: _muted, fontSize: 14),
          ),
        ),
    ],
  );

  Widget _quickGrid() {
    final recentTracks = PlayerController.instance.recentlyPlayed
        .take(7)
        .toList();
    final count = recentTracks.length + 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final labelSize = MediaQuery.textScalerOf(context).scale(12);
        final columns =
            ((constraints.maxWidth + spacing) / (30 + labelSize * 5.5))
                .floor()
                .clamp(1, 3);
        final tile = (constraints.maxWidth - spacing * (columns - 1)) / columns;
        Offset? tapPosition;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                width: tile,
                child: AspectRatio(
                  aspectRatio: 1.06,
                  child: PressScale(
                    builder: (onHighlightChanged) => Material(
                      color: ui.surface,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onHighlightChanged: onHighlightChanged,
                        onTapDown: (details) =>
                            tapPosition = details.globalPosition,
                        onTap: () {
                          if (i < 2) {
                            final playlistId = i == 0
                                ? PlayerController.favoritesPlaylistId
                                : PlayerController.downloadsPlaylistId;
                            draggablePlayerKey.currentState?.close();
                            final backButtonKey = GlobalKey();
                            context.pushCircleReveal(
                              page: PlaylistDetailScreen(
                                playlistId: playlistId,
                                backButtonKey: backButtonKey,
                              ),
                              tapPosition:
                                  tapPosition ??
                                  Offset(
                                    MediaQuery.sizeOf(context).width / 2,
                                    MediaQuery.sizeOf(context).height / 2,
                                  ),
                              backButtonKey: backButtonKey,
                              backgroundColor: const Color(0xFF08090B),
                            );
                          } else {
                            PlayerController.instance.playTrack(
                              recentTracks[i - 2],
                            );
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (i < 2)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: i == 0
                                      ? favoritesGradient
                                      : downloadsGradient,
                                ),
                              )
                            else if (recentTracks[i - 2].imageUrl != null)
                              Image.network(
                                recentTracks[i - 2].imageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const FlowLySkeletonBlock(radius: 14),
                              )
                            else
                              const FlowLySkeletonBlock(radius: 14),
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Color(i < 2 ? 0x66000000 : 0xD9000000),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  if (i < 2)
                                    Expanded(
                                      child: Center(
                                        child: Icon(
                                          i == 0
                                              ? Icons.favorite_rounded
                                              : Icons.download_rounded,
                                          size: 34,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    i == 0
                                        ? 'Избранное'
                                        : i == 1
                                        ? 'Загрузки'
                                        : recentTracks[i - 2].title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      height: 1.15,
                                    ),
                                  ),
                                  if (i >= 2)
                                    Text(
                                      recentTracks[i - 2].artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 10,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _popularSection() {
    final tracks = PlayerController.instance.popularTracks;
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text('Популярное', style: ui.sectionHeading),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 172,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return GestureDetector(
                onTap: () => PlayerController.instance.playTrack(track),
                child: SizedBox(
                  width: 172,
                  height: 172,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: track.imageUrl == null
                              ? const FlowLySkeletonBlock(radius: 18)
                              : Image.network(
                                  track.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const FlowLySkeletonBlock(radius: 18),
                                ),
                        ),
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xE6101114)],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 14,
                          right: 12,
                          bottom: 14,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ui.rowTitle,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ui.rowSubtitle,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _mixSection() {
    final player = PlayerController.instance;
    final tracks = player.recommendations.take(10).toList();
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text('Для тебя', style: ui.sectionHeading),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 204,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return SizedBox(
                width: 154,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => player.playTrack(track),
                  onLongPress: () {
                    final generation = AccountLibrary.instance.generation;
                    showOptionsSheet(
                      context,
                      title: track.title,
                      subtitle: track.artist,
                      options: [
                        SheetOption(
                          'Играть следующим',
                          onTap: () => player.playNext(track),
                        ),
                        SheetOption(
                          'Не рекомендовать этот трек',
                          description:
                              'Скроем его в подборках и автопроигрывании. Чтобы вернуть, добавьте трек в избранное.',
                          onTap: () {
                            if (generation ==
                                AccountLibrary.instance.generation) {
                              player.dislikeTrack(track);
                            }
                          },
                        ),
                      ],
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: track.imageUrl == null
                            ? const FlowLyArtworkSkeleton(size: 154, radius: 16)
                            : Image.network(
                                track.imageUrl!,
                                width: 154,
                                height: 154,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const FlowLyArtworkSkeleton(
                                      size: 154,
                                      radius: 16,
                                    ),
                              ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _recentSection(BuildContext context) {
    final songs = PlayerController.instance.recentlyPlayed;
    if (songs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _sectionTitle('Недавно прослушано'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 188,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final song = songs[index];
              return SizedBox(
                width: 142,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => PlayerController.instance.playTrack(song),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: song.imageUrl == null
                            ? const FlowLyArtworkSkeleton(size: 142, radius: 14)
                            : Image.network(
                                song.imageUrl!,
                                width: 142,
                                height: 142,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const FlowLyArtworkSkeleton(
                                      size: 142,
                                      radius: 14,
                                    ),
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Same 1600-unit vector and colours as Android's ic_flowly_launcher.
class _AppIconPainter extends CustomPainter {
  const _AppIconPainter();

  static final _note = Path()
    ..addPolygon(const [
      Offset(728, 351),
      Offset(1105, 351),
      Offset(1105, 1159),
      Offset(1051, 1159),
      Offset(1051, 1213),
      Offset(890, 1213),
      Offset(890, 1159),
      Offset(836, 1159),
      Offset(836, 998),
      Offset(890, 998),
      Offset(890, 944),
      Offset(1051, 944),
      Offset(1051, 513),
      Offset(944, 513),
      Offset(944, 566),
      Offset(782, 566),
      Offset(782, 620),
      Offset(674, 620),
      Offset(674, 1213),
      Offset(620, 1213),
      Offset(620, 1267),
      Offset(405, 1267),
      Offset(405, 1213),
      Offset(351, 1213),
      Offset(351, 1051),
      Offset(405, 1051),
      Offset(405, 998),
      Offset(512, 998),
      Offset(512, 944),
      Offset(566, 944),
      Offset(566, 459),
      Offset(620, 459),
      Offset(620, 405),
      Offset(728, 405),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(11)),
      Paint()..color = Colors.black,
    );
    canvas.save();
    canvas.scale(size.width / 1600);
    canvas.drawPath(_note, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AppIconPainter oldDelegate) => false;
}
