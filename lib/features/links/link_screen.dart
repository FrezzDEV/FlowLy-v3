import 'package:material_ui/material_ui.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../library/artist_profile_screen.dart';
import '../library/playlist_detail_screen.dart';
import '../library/playlist_sheets.dart';
import '../player/player_controller.dart';
import '../player/draggable_player.dart';
import '../rooms/room_screen.dart';
import 'flow_link.dart';

Widget sharedDestination(FlowLink link) => switch (link.kind) {
  LinkKind.room => RoomScreen(inviteCode: link.id),
  LinkKind.artist => ArtistProfileScreen(
    artistId: int.parse(link.id),
    fallbackTrack: const PlayerTrack(
      title: '',
      artist: 'Исполнитель',
      duration: Duration.zero,
      color: Colors.black,
      icon: Icons.music_note_rounded,
    ),
  ),
  _ => _Preview(link),
};

typedef _Collection = ({String name, List<PlayerTrack> tracks});

class _Preview extends StatefulWidget {
  const _Preview(this.link);
  final FlowLink link;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final player = PlayerController.instance;
  late Future<_Collection> result = _load();
  bool saving = false;
  bool get single => widget.link.kind == LinkKind.track;

  Future<_Collection> _load() async {
    final link = widget.link;
    if (link.id == 'shared') return link.unpack();
    final id = int.parse(link.id);
    final catalog = DeezerService.instance;
    if (single) {
      final track = player.trackFromDeezer(await catalog.fetchSharedTrack(id));
      return (name: track.title, tracks: [track]);
    }
    final list = await catalog.fetchPlaylist(id);
    return (
      name: list.title,
      tracks: list.tracks.map(player.trackFromDeezer).toList(),
    );
  }

  Future<void> _save(_Collection data) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final names = player.playlists.map((p) => p.name.toLowerCase()).toSet();
      var name = data.name;
      for (var i = 2; names.contains(name.toLowerCase()); i++) {
        name = '${data.name} ($i)';
      }
      final copy = await player.createPlaylist(name);
      await player.addTracksToPlaylist(copy.id, data.tracks);
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistDetailScreen(playlistId: copy.id),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить плейлист.')),
      );
    }
  }

  bool _available(PlayerTrack t) => t.deezerId != null || t.videoId != null;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(single ? 'Трек' : 'Плейлист')),
    body: FutureBuilder<_Collection>(
      future: result,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Не удалось открыть ссылку.'),
                if (widget.link.id != 'shared')
                  TextButton(
                    onPressed: () => setState(() => result = _load()),
                    child: const Text('Повторить'),
                  ),
              ],
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final queue = data.tracks.where(_available).toList();
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 96),
          itemCount: data.tracks.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (single && data.tracks.first.imageUrl != null)
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.network(
                          data.tracks.first.imageUrl!,
                          width: 240,
                          height: 240,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  if (!single) ...[
                    Text(
                      data.name,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: saving ? null : () => _save(data),
                      icon: const Icon(Icons.library_add_rounded),
                      label: const Text('Сохранить копию'),
                    ),
                    if (data.tracks.isEmpty) const Text('Плейлист пуст'),
                  ],
                  if (queue.length != data.tracks.length)
                    const Text(
                      'Для локальных треков переданы только названия и исполнители.',
                    ),
                  const SizedBox(height: 16),
                ],
              );
            }
            final t = data.tracks[index - 1];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _available(t)
                    ? Icons.play_circle_fill_rounded
                    : Icons.music_off_rounded,
                size: 34,
              ),
              title: Text(
                t.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                t.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.playlist_add_rounded),
                tooltip: 'В плейлист',
                onPressed: () => showSaveTrackToPlaylistSheet(context, t),
              ),
              onTap: !_available(t)
                  ? null
                  : () {
                      player.playTrack(t, queue: queue);
                      draggablePlayerKey.currentState?.open();
                    },
            );
          },
        );
      },
    ),
  );
}
