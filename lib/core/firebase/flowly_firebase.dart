import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_options.dart';

class FlowLyFirebase {
  FlowLyFirebase._();

  static String? initializationError;

  static bool get isConfigured =>
      DefaultFirebaseOptions.currentPlatform != null;

  static bool get isInitialized => Firebase.apps.isNotEmpty;

  @visibleForTesting
  static FirebaseAuth? testAuth;
  static FirebaseAuth? get auth =>
      testAuth ?? (isInitialized ? FirebaseAuth.instance : null);

  static Future<void> initialize() async {
    final options = DefaultFirebaseOptions.currentPlatform;
    if (options == null || Firebase.apps.isNotEmpty) return;
    try {
      await Firebase.initializeApp(options: options);
      initializationError = null;
    } catch (error) {
      initializationError = error.toString();
    }
  }
}
