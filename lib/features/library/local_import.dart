import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import '../player/player_controller.dart';
import 'package:path_provider/path_provider.dart';

class ImportAudio extends StatefulWidget {
  const ImportAudio({super.key, this.large = false});
  final bool large;
  @override
  State<ImportAudio> createState() => _ImportAudioState();
}

class _ImportAudioState extends State<ImportAudio> {
  bool busy = false;

  Future<void> pick() async {
    if (busy) return;
    setState(() => busy = true);
    var saved = 0;
    try {
      final files = await openFiles(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'Аудио', mimeTypes: ['audio/*']),
        ],
      );
      if (files.isEmpty) return;
      final root = await getApplicationSupportDirectory();
      final directory = await Directory(
        '${root.path}/imports',
      ).create(recursive: true);
      for (final source in files) {
        final dot = source.name.lastIndexOf('.');
        if (dot <= 0) continue;
        final ext = source.name.substring(dot + 1).toLowerCase();
        if (!const [
          'mp3',
          'flac',
          'm4a',
          'aac',
          'ogg',
          'opus',
          'wav',
        ].contains(ext)) {
          continue;
        }
        final name = source.name.substring(0, dot).split(' - ');
        final file = File(
          '${directory.path}/${DateTime.now().microsecondsSinceEpoch}.$ext',
        );
        try {
          await source.openRead().cast<List<int>>().pipe(file.openWrite());
          final song = PlayerTrack(
            artist: name.length > 1 ? name.first : 'На устройстве',
            title: name.skip(name.length > 1 ? 1 : 0).join(' - '),
            album: 'Мои файлы',
            duration: Duration.zero,
            color: const Color(0xFF644878),
            icon: Icons.graphic_eq,
            localAudioPath: file.path,
          );
          if (await PlayerController.instance.addTrackToPlaylist(
            PlayerController.downloadsPlaylistId,
            song,
          )) {
            saved++;
          } else {
            await file.delete();
          }
        } on FileSystemException {
          if (await file.exists()) await file.delete();
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved > 0
                  ? 'Добавлено в «Скачанные» — $saved'
                  : 'Нет новых поддерживаемых файлов',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось прочитать файл')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.large
      ? FilledButton.icon(
          onPressed: busy ? null : pick,
          icon: const Icon(Icons.library_music_rounded),
          label: Text(busy ? 'Импорт…' : 'Выбрать аудио'),
        )
      : IconButton(
          tooltip: 'Импорт аудио',
          onPressed: busy ? null : pick,
          icon: Icon(
            busy ? Icons.hourglass_top : Icons.create_new_folder_outlined,
          ),
        );
}
