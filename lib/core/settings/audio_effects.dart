import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AudioEffects extends ChangeNotifier {
  AudioEffects._();
  static final instance = AudioEffects._();
  static const _channel = MethodChannel('flowly/effects');
  final gains = [0, 0, 0];
  bool normalize = false;
  bool unsupported = false;
  int _session = 0;
  int _revision = 0;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    normalize = prefs.getBool('effects.normalize') ?? false;
    for (var i = 0; i < gains.length; i++) {
      gains[i] = (prefs.getInt('effects.gain.$i') ?? 0).clamp(-9, 9);
    }
    notifyListeners();
    await _apply();
  }

  void attach(int? session) {
    _session = session ?? 0;
    unawaited(_apply());
  }

  Future<void> change(int index, int db) async {
    gains[index] = db;
    notifyListeners();
    unawaited(_apply());
    await (await SharedPreferences.getInstance()).setInt(
      'effects.gain.$index',
      db,
    );
  }

  Future<void> setNormalize(bool value) async {
    normalize = value;
    notifyListeners();
    unawaited(_apply());
    await (await SharedPreferences.getInstance()).setBool(
      'effects.normalize',
      value,
    );
  }

  Future<void> _apply() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final revision = ++_revision;
    bool ok;
    try {
      ok =
          await _channel.invokeMethod<bool>('apply', {
            'session': _session,
            'gains': gains,
            'normalize': normalize,
          }) ??
          false;
    } on Object {
      ok = false;
    }
    if (revision != _revision) return;
    unsupported = _session > 0 && !ok;
    notifyListeners();
  }
}
