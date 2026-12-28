import 'detail.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../player/player_controller.dart';

/// Saving playlists and favorites to a file, and bringing them back.
class BackupSection extends StatelessWidget {
  const BackupSection({super.key, required this.onRestored});

  final VoidCallback onRestored;

  static void _say(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save(BuildContext context) async {
    try {
      final folder = await getTemporaryDirectory();
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('${folder.path}/flowly-backup-$day.json');
      await file.writeAsString(PlayerController.instance.exportBackup());
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (_) {
      if (context.mounted) _say(context, 'Не удалось создать копию');
    }
  }

  Future<void> _restore(BuildContext context) async {
    try {
      final file = await openFile();
      if (file == null) return;
      if (await file.length() > 20 * 1024 * 1024) {
        throw const FormatException('Файл слишком большой.');
      }
      final added = await PlayerController.instance.restoreBackup(
        await file.readAsString(),
      );
      onRestored();
      if (context.mounted) _say(context, 'Восстановлено треков: $added');
    } on FormatException catch (error) {
      if (context.mounted) _say(context, error.message);
    } catch (_) {
      if (context.mounted) _say(context, 'Не удалось прочитать файл');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      intro(
        'Копия на устройстве',
        'Сохраните плейлисты, избранное и настройки в один файл.',
      ),
      panel([
        line(
          'Сохранить в файл',
          icon: CupertinoIcons.arrow_down_to_line,
          tap: () => _save(context),
        ),
        line(
          'Восстановить из файла',
          icon: CupertinoIcons.arrow_up_to_line,
          note: 'Добавит треки к текущей библиотеке',
          tap: () => _restore(context),
        ),
      ]),
      gap,
      const Text('Загруженная музыка в копию не входит.', style: subtle),
    ],
  );
}
