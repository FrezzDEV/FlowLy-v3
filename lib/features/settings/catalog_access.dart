import 'package:material_ui/material_ui.dart';

import '../../core/data/providers/catalog_streams.dart';
import '../../core/ui/flowly_sheet.dart';
import '../player/player_controller.dart';
import 'detail.dart';

class CatalogAccess extends StatelessWidget {
  const CatalogAccess({super.key});

  @override
  Widget build(BuildContext context) => panel([
    for (final service in [Catalog.vk, Catalog.yandex])
      line(
        service.label,
        tap: () =>
            _editToken(context, PlayerController.instance.catalogs, service),
      ),
  ]);
}

Future<void> _editToken(
  BuildContext context,
  CatalogStreams streams,
  Catalog source,
) async {
  final connected = await streams.token(source) != null;
  if (!context.mounted) return;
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
  if (result == null) return;
  await streams.saveToken(source, result.isEmpty ? null : result);
}
