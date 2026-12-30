import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/ui/flowly_sheet.dart';
import 'models.dart';

Map<String, Uri> catalogSearch(String artist, String title) {
  final q = '$artist $title'.trim();
  return {
    'SoundCloud': Uri.https('soundcloud.com', '/search/sounds', {'q': q}),
    'Bandcamp': Uri.https('bandcamp.com', '/search', {
      'q': q,
      'item_type': 't',
    }),
    'VK Музыка': Uri.https('vk.com', '/audio', {'q': q}),
    'Яндекс Музыка': Uri.https('music.yandex.ru', '/search', {'text': q}),
  };
}

Future<void> showCatalogs(BuildContext context, PlayerTrack track) async {
  final selected = await showFlowLySheet<Uri>(
    context,
    (sheet) => Material(
      color: const Color(0xFF17181D),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Найти в другом сервисе',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '${track.artist} — ${track.title}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              for (final entry in catalogSearch(
                track.artist,
                track.title,
              ).entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.key),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: () => Navigator.of(sheet).pop(entry.value),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  if (selected == null) return;
  try {
    await const MethodChannel(
      'flowly/catalog',
    ).invokeMethod<void>('open', selected.toString());
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Не удалось открыть сервис')),
      );
    }
  }
}
