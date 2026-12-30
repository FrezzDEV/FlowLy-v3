import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';
import '../player/radio_queue.dart';
import 'room_artwork.dart';

class RoomPicker extends StatefulWidget {
  const RoomPicker({super.key});
  @override
  State<RoomPicker> createState() => _RoomPickerState();
}

class _RoomPickerState extends State<RoomPicker> {
  final player = PlayerController.instance;
  late final library = {
    for (final track in [
      ...player.recentlyPlayed,
      ...player.recentSearchTracks,
      for (final playlist in player.playlists) ...playlist.tracks,
      ...player.recommendations,
    ])
      trackTextKey(track): track,
  };
  Timer? timer;
  int revision = 0;
  String query = '';
  bool loading = false;
  bool failed = false;
  List<PlayerTrack> remote = [];
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void search(String text) {
    timer?.cancel();
    final token = ++revision;
    final value = text.trim();
    setState(() {
      query = value.toLowerCase();
      failed = false;
      loading = value.isNotEmpty;
      remote = [];
    });
    if (value.isEmpty) return;
    timer = Timer(const Duration(milliseconds: 350), () async {
      try {
        final rows = await DeezerService.instance.searchTracks(value);
        if (mounted && revision == token) {
          setState(() {
            remote = rows.map(player.trackFromDeezer).toList();
            loading = false;
          });
        }
      } catch (_) {
        if (mounted && revision == token) {
          setState(() {
            failed = true;
            loading = false;
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final results = {
      for (final entry in library.entries)
        if ('${entry.value.title} ${entry.value.artist}'.toLowerCase().contains(
          query,
        ))
          entry.key: entry.value,
      for (final track in remote) trackTextKey(track): track,
    }.values.toList();
    return Scaffold(
      backgroundColor: const Color(0xff0d0a09),
      appBar: AppBar(
        title: const Text('Добавить трек'),
        backgroundColor: Colors.transparent,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: TextField(
                onChanged: search,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Трек или исполнитель',
                  filled: true,
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                ),
              ),
            ),
            if (loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: results.length + 1,
                itemBuilder: (context, i) {
                  if (i == results.length) {
                    if (failed) {
                      return TextButton(
                        onPressed: () => search(query),
                        child: const Text('Ошибка поиска. Повторить'),
                      );
                    }
                    if (loading || results.isNotEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Center(
                      child: Text(
                        query.isEmpty
                            ? 'Найди трек через поиск'
                            : 'Ничего не найдено',
                      ),
                    );
                  }
                  final track = results[i];
                  return ListTile(
                    leading: RoomArtwork(track),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.add),
                    onTap: () => Navigator.pop(context, track),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
