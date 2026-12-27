import 'dart:async';
import 'package:flutter/foundation.dart';

class SleepTimerController {
  SleepTimerController({required this.onExpire, required this.onChange});
  final VoidCallback onExpire, onChange;
  Timer? _timer;
  DateTime? _deadline;
  bool _afterTrack = false;
  bool get afterTrack => _afterTrack;
  bool get active => _afterTrack || _deadline != null;
  Duration? get remaining => _deadline?.difference(DateTime.now());

  void schedule([Duration? delay]) {
    _timer?.cancel();
    _afterTrack = delay == null;
    _deadline = delay == null ? null : DateTime.now().add(delay);
    if (delay != null) {
      _timer = Timer(delay, () {
        cancel();
        onExpire();
      });
    }
    onChange();
  }

  void cancel() {
    _timer?.cancel();
    _deadline = null;
    _afterTrack = false;
    onChange();
  }
}
