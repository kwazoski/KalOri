import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the startup status of Firebase initialization.
class FirebaseBootstrapState {
  const FirebaseBootstrapState({
    required this.isConfigured,
    this.initError,
  });

  final bool isConfigured;
  final String? initError;
}

/// Safely attempts to initialize Firebase without crashing offline-first mode
/// when `google-services.json` / `GoogleService-Info.plist` is not yet attached.
Future<FirebaseBootstrapState> initializeFirebaseSafely() async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
    return const FirebaseBootstrapState(isConfigured: true);
  } catch (e) {
    return FirebaseBootstrapState(
      isConfigured: false,
      initError: e.toString(),
    );
  }
}

/// Riverpod provider exposing whether Cloud Firebase is active in this build.
final firebaseBootstrapProvider = Provider<FirebaseBootstrapState>((ref) {
  return const FirebaseBootstrapState(isConfigured: false);
});
