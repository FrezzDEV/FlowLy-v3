import 'package:material_ui/material_ui.dart';

import '../../core/data/lyrics/lrclib_service.dart';
import '../player/player_controller.dart';
import '../player/queue_controller.dart';
import 'room_service.dart';

/// Keyed by recording so room polling does not restart the lookup.
class RoomLyrics extends StatefulWidget {
  const RoomLyrics({super.key, required this.track, required this.room});
  final PlayerTrack track;
  final RoomState room;

  @override
  State<RoomLyrics> createState() => _RoomLyricsState();
}

class _RoomLyricsState extends State<RoomLyrics> {
  final player = PlayerController.instance;
  late final lyrics = LrclibService.instance.fetch(
    deezerId: widget.track.deezerId,
    title: widget.track.title,
    artist: widget.track.artist,
    album: widget.track.album,
    duration: widget.track.duration,
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: FutureBuilder<TrackLyrics?>(
      future: lyrics,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: Text('Загружаем текст…'));
        }
        final data = snapshot.data;
        if (data == null || !data.hasLyrics) {
          return Center(
            child: Text(
              snapshot.hasError
                  ? 'Не удалось загрузить текст'
                  : 'Текст пока недоступен',
            ),
          );
        }
        const style = TextStyle(
          fontSize: 19,
          height: 1.6,
          fontWeight: FontWeight.w600,
        );
        if (data.synced.isEmpty) {
          return Text(
            data.plain!.trim(),
            textAlign: TextAlign.center,
            style: style,
          );
        }
        return ListenableBuilder(
          listenable: player.positionTick,
          builder: (context, _) {
            final time = sameRecording(widget.track, player.currentTrack)
                ? player.position
                : widget.room.expectedPosition;
            final active = data.synced.lastIndexWhere(
              (line) => line.time <= time,
            );
            return Text.rich(
              TextSpan(
                children: [
                  for (final (i, line) in data.synced.indexed)
                    TextSpan(
                      text: '${line.text}\n',
                      style: TextStyle(
                        color: i == active ? Colors.white : Colors.white60,
                      ),
                    ),
                ],
              ),
              textAlign: TextAlign.center,
              style: style,
            );
          },
        );
      },
    ),
  );
}
