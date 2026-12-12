import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/firebase_auth_repository.dart';
import '../../../data/repositories/firestore_sync_repository.dart';
import '../../../domain/entities/app_user.dart';
import '../../../domain/repositories/auth_repository.dart';
import '../../../domain/repositories/cloud_sync_repository.dart';

class AuthActionState {
  const AuthActionState({
    this.isBusy = false,
    this.statusMessage,
    this.errorMessage,
  });

  final bool isBusy;
  final String? statusMessage;
  final String? errorMessage;

  AuthActionState copyWith({
    bool? isBusy,
    String? statusMessage,
    String? errorMessage,
    bool clearMessages = false,
  }) {
    return AuthActionState(
      isBusy: isBusy ?? this.isBusy,
      statusMessage:
          clearMessages ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthActionState>((ref) {
  return AuthController(
    authRepo: ref.watch(authRepositoryProvider),
    syncRepo: ref.watch(cloudSyncRepositoryProvider),
  );
});

class AuthController extends StateNotifier<AuthActionState> {
  AuthController({
    required this._authRepo,
    required this._syncRepo,
  }) : super(const AuthActionState());

  final AuthRepository _authRepo;
  final CloudSyncRepository _syncRepo;

  Future<AppUser?> signIn(String email, String password) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      final user = await _authRepo.signInWithEmail(
        email: email,
        password: password,
      );
      state = state.copyWith(
        isBusy: false,
        statusMessage: 'Berhasil masuk sebagai ${user.email}',
      );
      return user;
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
      return null;
    }
  }

  Future<AppUser?> register(String email, String password) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      final user = await _authRepo.registerWithEmail(
        email: email,
        password: password,
      );
      state = state.copyWith(
        isBusy: false,
        statusMessage: 'Akun ${user.email} berhasil dibuat!',
      );
      return user;
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
      return null;
    }
  }

  Future<AppUser> signInLocalAdmin() async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    final user = await _authRepo.signInLocalAdmin();
    state = state.copyWith(
      isBusy: false,
      statusMessage: 'Mode Admin Lokal (Offline) aktif.',
    );
    return user;
  }

  Future<void> signOut() async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    await _authRepo.signOut();
    state = state.copyWith(
      isBusy: false,
      statusMessage: 'Anda telah keluar dari sesi akun.',
    );
  }

  Future<void> backupJournal(String uid) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      final res = await _syncRepo.backupUserJournalToCloud(uid);
      state = state.copyWith(isBusy: false, statusMessage: res.message);
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
    }
  }

  Future<void> restoreJournal(String uid) async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      final res = await _syncRepo.restoreUserJournalFromCloud(uid);
      state = state.copyWith(isBusy: false, statusMessage: res.message);
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
    }
  }

  Future<void> pullLatestFoodCatalog() async {
    state = state.copyWith(isBusy: true, clearMessages: true);
    try {
      final res = await _syncRepo.pullFoodCatalogFromCloud();
      state = state.copyWith(isBusy: false, statusMessage: res.message);
    } catch (e) {
      state = state.copyWith(
        isBusy: false,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
    }
  }
}
