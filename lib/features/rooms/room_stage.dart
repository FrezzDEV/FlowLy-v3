import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/metadata/track_metadata.dart';
import '../player/animated_music_player.dart';
import '../links/flow_link.dart';
import '../player/player_controller.dart';
import '../player/queue_controller.dart';
import 'room_artwork.dart';
import 'room_picker.dart';
import 'room_lyrics.dart';
import 'room_service.dart';

String _time(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

String _plain(String name) =>
    name.trim().replaceFirst(RegExp(r'^@+'), '').trimLeft();
String _name(Map member) => _plain(member['name']?.toString() ?? 'Гость');

PlayerTrack? _current(RoomState room, PlayerController player) =>
    room.isHost ? player.currentTrack : player.trackFromShared(room.track);

enum _Tab { queue, members, lyrics }

class RoomStage extends StatefulWidget {
  const RoomStage({super.key, required this.room, this.invite});
  final RoomState room;
  final String? invite;
  @override
  State<RoomStage> createState() => _RoomStageState();
}

class _RoomStageState extends State<RoomStage> {
  final rooms = RoomService.instance;
  final player = PlayerController.instance;
  RoomState get room => widget.room;
  _Tab selectedTab = _Tab.queue;
  bool sending = false;

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> share() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'FlowLy',
          text:
              'Слушаем вместе в FlowLy. Код комнаты: ${room.code}\n${FlowLink(LinkKind.room, room.code).uri}',
        ),
      );
    } catch (_) {
      message('Не удалось поделиться. Скопируй код комнаты.');
    }
  }

  Future<void> add() async {
    setState(() => sending = true);
    try {
      final track = await Navigator.push<PlayerTrack>(
        context,
        MaterialPageRoute(builder: (_) => const RoomPicker()),
      );
      if (!mounted || track == null || rooms.state?.code != room.code) return;
      if (room.isHost) {
        if (sameRecording(track, player.currentTrack)) {
          message('Этот трек уже играет');
          return;
        }
        await player.addToQueue(track);
        await rooms.sync();
      } else if (!await rooms.suggest(track)) {
        message('Не удалось предложить трек. Попробуй ещё раз.');
        return;
      }
      if (!mounted) return;
      setState(() => selectedTab = _Tab.queue);
      message(room.isHost ? 'Трек добавлен' : 'Трек предложен ведущему');
    } catch (_) {
      message('Не удалось добавить трек');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  RoomAvatar avatar(Map? member, {String? name, double size = 36}) =>
      RoomAvatar(
        name ?? _name(member!),
        photo: member?['avatar']?.toString(),
        local: member?['self'] == true ? rooms.localPhoto : null,
        size: size,
      );

  Widget listeners() {
    final list = room.members;
    final count = list.length;
    final single = count % 10 == 1 && count % 100 != 11;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                if (count > 0)
                  SizedBox(
                    width: 36 + 28.0 * (math.min(count, 4) - 1),
                    height: 36,
                    child: Stack(
                      children: [
                        for (var i = math.min(count, 4) - 1; i >= 0; i--)
                          Positioned(left: i * 28.0, child: avatar(list[i])),
                      ],
                    ),
                  ),
                const SizedBox(width: 9),
                Text(
                  '$count ${single ? 'слушает' : 'слушают'}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        OutlinedButton.icon(
          onPressed: share,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Colors.white70),
            minimumSize: const Size(0, 31),
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Позвать'),
        ),
      ],
    );
  }

  Widget stage(double height) {
    return Stack(
      children: [
        Positioned.fill(
          child: ListenableBuilder(
            listenable: Listenable.merge([
              player,
              TrackMetadataService.instance,
            ]),
            builder: (context, _) {
              final track = _current(room, player);
              final fallback = Image.asset(
                'assets/rooms/stage.png',
                fit: BoxFit.cover,
              );
              if (track == null || track.title.isEmpty) return fallback;
              final source =
                  AlbumCover.artworkFor(track) ??
                  (sameRecording(track, player.currentTrack)
                      ? AlbumCover.artworkFor(player.currentTrack)
                      : null);
              if (source == null) return fallback;
              return Stack(
                fit: StackFit.expand,
                children: [
                  Image(
                    image: source,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback,
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xb3000000),
                          Color(0x80000000),
                          Color(0x24000000),
                          Color(0xc9000000),
                          Color(0xf20b0807),
                        ],
                        stops: [0, .35, .55, .81, 1],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Container(
          constraints: BoxConstraints(minHeight: height),
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(context).top,
            16,
            12,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                        tooltip: 'Назад',
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerRight,
                        tooltip: 'Поделиться',
                        onPressed: share,
                        icon: const Icon(Icons.share_outlined),
                      ),
                    ],
                  ),
                  const Text(
                    'Комната',
                    style: TextStyle(
                      fontSize: 31,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1,
                      height: 1.1,
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Скопировать код',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: room.code));
                        message('Код скопирован');
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              room.code,
                              style: const TextStyle(
                                fontSize: 16,
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 7),
                            const Icon(Icons.copy_rounded, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                  listeners(),
                  if (widget.invite != null && widget.invite != room.code)
                    Text(
                      'Чтобы войти в ${widget.invite}, сначала выйди из этой комнаты.',
                    ),
                  if (rooms.message case final text?) Text(text),
                ],
              ),
              const SizedBox(height: 48),
              _RoomPlayer(room: room, emptyAction: sending ? null : add),
            ],
          ),
        ),
      ],
    );
  }

  Widget tab(String title, _Tab target) {
    final selected = selectedTab == target;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: () => setState(() => selectedTab = target),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 2,
                  color: selected ? Colors.white : Colors.transparent,
                ),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 17,
                  color: selected ? Colors.white : Colors.white60,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget participants() {
    return Column(
      children: [
        for (final m in room.members)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: avatar(m),
            title: Text(_name(m), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: m['host'] == true
                ? const Text('Ведущий', style: TextStyle(color: Colors.white70))
                : null,
          ),
        TextButton(
          onPressed: rooms.leave,
          style: TextButton.styleFrom(foregroundColor: const Color(0xffffb5a3)),
          child: Text(room.isHost ? 'Закрыть комнату' : 'Выйти из комнаты'),
        ),
      ],
    );
  }

  Widget queue() {
    final host = room.members.where((m) => m['host'] == true).firstOrNull;
    final hostName = host == null ? null : _name(host);
    final tracks = room.isHost
        ? [
            for (final t
                in player.queue.skip(player.currentQueueIndex + 1).take(20))
              (track: t, by: rooms.credit(t) ?? hostName),
          ]
        : [
            for (final entry in room.upcoming)
              if (player.trackFromShared(entry) case final t?)
                (track: t, by: entry['roomAddedBy']?.toString() ?? hostName),
          ];
    if (tracks.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 26),
          child: Text(
            'В очереди пока нет треков',
            style: TextStyle(color: Colors.white60),
          ),
        ),
      );
    }

    Widget tile(({PlayerTrack track, String? by}) row) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          RoomArtwork(row.track),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  row.track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: Colors.white70),
                ),
              ],
            ),
          ),
          if (row.by case final by?) ...[
            const SizedBox(width: 6),
            avatar(
              room.members.where((m) => _name(m) == _plain(by)).firstOrNull,
              name: _plain(by),
              size: 26,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .19,
              ),
              child: Text(
                _plain(by),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ],
      ),
    );
    if (!room.isHost) {
      return SliverToBoxAdapter(
        child: Column(children: tracks.map(tile).toList()),
      );
    }
    final offset = player.currentQueueIndex + 1;
    return SliverReorderableList(
      key: ObjectKey(player.currentTrack),
      itemCount: tracks.length,
      onReorderItem: (from, to) {
        if (from == to) return;
        player.moveInQueue(offset + from, offset + to + (to > from ? 1 : 0));
        unawaited(rooms.sync());
      },
      proxyDecorator: (child, _, _) => Material(
        color: const Color(0xff40271d),
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        child: child,
      ),
      itemBuilder: (context, index) {
        final row = tracks[index];
        return ReorderableDelayedDragStartListener(
          key: ObjectKey(row.track),
          index: index,
          child: InkWell(
            onTap: () async {
              // Promote the selection before playing so skipped songs stay queued.
              if (index > 0) player.moveInQueue(offset + index, offset);
              await player.playQueuedTrack(row.track);
              if (mounted && rooms.state?.code == room.code) await rooms.sync();
            },
            child: tile(row),
          ),
        );
      },
    );
  }

  Widget content() {
    if (selectedTab == _Tab.members) {
      return SliverToBoxAdapter(child: participants());
    }
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        if (selectedTab == _Tab.queue) return queue();
        final track = _current(room, player);
        return SliverToBoxAdapter(
          child: track == null || track.title.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Сейчас ничего не играет')),
                )
              : RoomLyrics(
                  key: ValueKey((
                    track.deezerId,
                    track.title,
                    track.artist,
                    track.album,
                    track.duration,
                  )),
                  track: track,
                  room: room,
                ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0b0807),
      body: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                final footer =
                    math.max(12.0, MediaQuery.paddingOf(context).bottom) +
                    8 +
                    math.max(
                      46.0,
                      MediaQuery.textScalerOf(context).scale(17) * 1.5 + 16,
                    );
                final height = math.min(
                  box.maxWidth * 1.45,
                  math.max(0.0, box.maxHeight - footer) * .615,
                );
                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(child: stage(height)),
                    DecoratedSliver(
                      decoration: const BoxDecoration(
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(21),
                        ),
                        border: Border(
                          top: BorderSide(color: Colors.white24, width: .6),
                        ),
                        gradient: RadialGradient(
                          center: Alignment(-.55, -1),
                          radius: 1.34,
                          colors: [
                            Color(0xff371e14),
                            Color(0xff1c100c),
                            Color(0xff0b0807),
                          ],
                        ),
                      ),
                      sliver: SliverPadding(
                        padding: EdgeInsets.fromLTRB(17, 0, 17, footer + 8),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: Column(
                                children: [
                                  Container(
                                    width: 34,
                                    height: 4,
                                    margin: const EdgeInsets.only(top: 8),
                                    decoration: BoxDecoration(
                                      color: Colors.white30,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  DecoratedBox(
                                    decoration: const BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: Colors.white12,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        tab('Очередь', _Tab.queue),
                                        tab('Участники', _Tab.members),
                                        tab('Текст', _Tab.lyrics),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                ],
                              ),
                            ),
                            content(),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: sending ? null : add,
                icon: const Icon(Icons.add, size: 25),
                label: const Text(
                  'Добавить трек',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(double.infinity, 46),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomPlayer extends StatelessWidget {
  const _RoomPlayer({required this.room, required this.emptyAction});
  final RoomState room;
  final VoidCallback? emptyAction;
  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final rooms = RoomService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([player, player.positionTick]),
      builder: (context, _) {
        final track = _current(room, player);
        final empty = track == null || track.title.isEmpty;
        final playing = room.isHost
            ? player.isPlaying || player.isResolvingTrack
            : room.playing && !rooms.pausedHere;
        final local = !empty && sameRecording(track, player.currentTrack);
        final duration = local
            ? player.currentPlaybackDuration
            : track?.duration ?? Duration.zero;
        final position = empty
            ? Duration.zero
            : local
            ? player.position
            : room.expectedPosition;
        final progress = duration.inMilliseconds <= 0
            ? 0.0
            : (position.inMilliseconds / duration.inMilliseconds).clamp(
                0.0,
                1.0,
              );
        final canToggle = room.isHost || room.playing || rooms.pausedHere;
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        empty ? 'Выбери трек' : track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 30,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.7,
                        ),
                      ),
                      Text(
                        empty
                            ? 'Добавь музыку в очередь'
                            : !canToggle
                            ? 'Пауза у ведущего'
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filled(
                  tooltip: empty
                      ? 'Выбрать трек'
                      : playing
                      ? 'Пауза'
                      : 'Воспроизвести',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.square(48),
                  ),
                  onPressed: empty
                      ? emptyAction
                      : canToggle
                      ? rooms.togglePlayback
                      : null,
                  icon: Icon(
                    empty
                        ? Icons.add
                        : playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 29,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 4,
                  disabledThumbRadius: 4,
                ),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: Colors.white,
                disabledActiveTrackColor: Colors.white,
                disabledThumbColor: Colors.white,
                inactiveTrackColor: Colors.white30,
                disabledInactiveTrackColor: Colors.white30,
                thumbColor: Colors.white,
              ),
              child: SizedBox(
                height: 28,
                child: Slider(
                  value: progress,
                  onChanged: room.isHost && duration.inMilliseconds > 0
                      ? player.seek
                      : null,
                  onChangeEnd: room.isHost ? (_) => rooms.sync() : null,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_time(position), style: const TextStyle(fontSize: 12)),
                Text(_time(duration), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ],
        );
      },
    );
  }
}
