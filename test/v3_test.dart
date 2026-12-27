import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowly/core/storage/library_store.dart';
import 'package:flowly/features/player/sleep_timer_controller.dart';

void main() {
  test(
    'Drift preserves order, replacements, empty collections and recovery data',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/store.db');
      final first = LibraryStore(NativeDatabase(file));
      await first.load();
      await Future.wait([
        first.setStringList('artists', ['outdated']),
        first.setStringList('artists', ['third', 'first']),
        first.setStringList('empty', []),
        first.setString('corrupt', '[damaged'),
      ]);
      await first.close();
      final restored = LibraryStore(NativeDatabase(file));
      await restored.load();
      expect(restored.getStringList('artists'), ['third', 'first']);
      expect(restored.getStringList('empty'), isEmpty);
      expect(restored.getString('corrupt'), '[damaged');
      await restored.close();
    },
  );
  testWidgets('replacing a timed pause cancels the earlier deadline', (
    tester,
  ) async {
    int pauses = 0;
    final timer = SleepTimerController(
      onChange: () {},
      onExpire: () => pauses++,
    );
    timer.schedule(const Duration(minutes: 1));
    timer.schedule();
    await tester.pump(const Duration(minutes: 2));
    expect(timer.afterTrack, isTrue);
    expect(pauses, 0);
    timer.schedule(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(pauses, 1);
    expect(timer.active, isFalse);
  });
}
