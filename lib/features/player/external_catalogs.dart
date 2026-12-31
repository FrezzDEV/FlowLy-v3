import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/flowly_sheet.dart';
import '../../core/data/providers/catalog_streams.dart';
import 'player_controller.dart';
import 'queue_controller.dart';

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
  final player = PlayerController.instance;
  final active = sameRecording(track, player.currentTrack)
      ? player.playingCatalog
      : null;
  final links = catalogSearch(track.artist, track.title);
  final streams = player.catalogs;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final choice = await showFlowLySheet<({Catalog? source})>(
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
                'Источник воспроизведения',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '${track.artist} — ${track.title}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.autorenew_rounded),
                title: const Text('Автоматически'),
                onTap: () => Navigator.of(sheet).pop((source: null)),
              ),
              for (final source in Catalog.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    active == source
                        ? Icons.graphic_eq_rounded
                        : Icons.play_circle_outline_rounded,
                  ),
                  title: Text(source.label),
                  subtitle: active == source
                      ? const Text('Текущий источник')
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (source.needsToken)
                        IconButton(
                          tooltip: 'Доступ к ${source.label}',
                          icon: const Icon(Icons.key_rounded),
                          onPressed: () => _editToken(sheet, streams, source),
                        ),
                      IconButton(
                        tooltip: 'Открыть поиск в ${source.label}',
                        icon: const Icon(Icons.open_in_new_rounded),
                        onPressed: () =>
                            _openSearch(sheet, links[source.label]!),
                      ),
                    ],
                  ),
                  onTap: () async {
                    if (source.needsToken &&
                        await streams.token(source) == null) {
                      if (!sheet.mounted ||
                          !await _editToken(sheet, streams, source)) {
                        return;
                      }
                    }
                    if (sheet.mounted) {
                      Navigator.of(sheet).pop((source: source));
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
  if (choice == null) return;
  await player.playFromCatalog(track, choice.source);
  if (messenger != null &&
      messenger.mounted &&
      player.playbackError != null &&
      sameRecording(track, player.currentTrack)) {
    messenger.showSnackBar(SnackBar(content: Text(player.playbackError!)));
  }
}

Future<bool> _editToken(
  BuildContext context,
  CatalogStreams streams,
  Catalog source,
) async {
  final connected = await streams.token(source) != null;
  if (!context.mounted) return false;
  var value = '';
  final result = await showFlowLySheet<String>(
    context,
    (sheet) => StatefulBuilder(
      builder: (context, update) => FlowLySheet(
        title: source.label,
        subtitle: source == Catalog.vk
            ? 'Нужен личный токен приложения с доступом к VK Audio API.'
            : 'Нужен личный OAuth-токен Яндекса с доступом к полным трекам.',
        actionLabel: connected ? 'Обновить токен' : 'Подключить',
        onAction: value.isEmpty ? null : () => Navigator.pop(sheet, value),
        children: [
          TextField(
            decoration: flowLyInput('Токен доступа'),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (text) => update(() => value = text.trim()),
          ),
          const SizedBox(height: 10),
          const Text(
            'Токен хранится на устройстве и не передаётся FlowLy API.',
            style: TextStyle(color: Colors.white60),
          ),
          if (connected)
            TextButton(
              onPressed: () => Navigator.pop(sheet, ''),
              child: const Text('Отключить'),
            ),
        ],
      ),
    ),
  );
  if (result == null) return false;
  await streams.saveToken(source, result.isEmpty ? null : result);
  return result.isNotEmpty;
}

Future<void> _openSearch(BuildContext context, Uri selected) async {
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
