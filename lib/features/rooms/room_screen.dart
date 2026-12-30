import '../../navigation/main_bar.dart';
import 'room_stage.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/flowly_sheet.dart';

import 'room_service.dart';

/// Listening together: create or join a room, invite, see the shared queue.
class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, this.inviteCode});
  final String? inviteCode;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final _code = TextEditingController(text: widget.inviteCode);
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _enter(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = RoomService.instance;
    return ListenableBuilder(
      listenable: rooms,
      builder: (context, _) {
        final state = rooms.state;
        if (state != null) {
          return RoomStage(
            key: ValueKey(state.code),
            room: state,
            invite: widget.inviteCode,
          );
        }
        return Scaffold(
          backgroundColor: const Color(0xFF08090B),
          appBar: AppBar(
            title: const Text('Слушать вместе'),
            backgroundColor: const Color(0xFF08090B),
            surfaceTintColor: Colors.transparent,
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              32 + MainTabs.insetOf(context),
            ),
            children: _entrance(rooms),
          ),
        );
      },
    );
  }

  List<Widget> _entrance(RoomService rooms) => [
    const Text(
      'Один создаёт комнату, остальные входят по коду. Музыка у всех '
      'играет как у хозяина, а треки в очередь может предлагать каждый.',
      style: TextStyle(color: Colors.white60, height: 1.4),
    ),
    if (rooms.message != null)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(rooms.message!),
      ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _busy ? null : () => _enter(rooms.create),
      child: const Text('Создать комнату'),
    ),
    const SizedBox(height: 28),
    TextField(
      controller: _code,
      maxLength: 6,
      textCapitalization: TextCapitalization.characters,
      decoration: flowLyInput('Код комнаты'),
    ),
    const SizedBox(height: 8),
    OutlinedButton(
      onPressed: _busy ? null : () => _enter(() => rooms.join(_code.text)),
      child: const Text('Войти по коду'),
    ),
  ];
}
