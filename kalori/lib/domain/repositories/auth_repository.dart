import '../entities/app_user.dart';

/// Offline-first authentication repository contract.
abstract class AuthRepository {
  /// Emits the active [AppUser] (or `null` when signed out / anonymous offline user).
  Stream<AppUser?> authStateChanges();

  /// Synchronous snapshot of the latest user if known.
  AppUser? get currentUser;

  /// Whether a live Firebase Cloud project is configured.
  bool get isCloudAvailable;

  /// Signs in via Firebase Auth Email & Password and resolves admin role.
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  });

  /// Registers a new account via Firebase Auth Email & Password.
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
  });

  /// Activates a local offline Admin session for managing SQLite nutrition data
  /// and reviewing local `model_logs` when Firebase is not yet configured.
  Future<AppUser> signInLocalAdmin();

  /// Signs out from Firebase and/or local admin session.
  Future<void> signOut();
}
