import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final bootstrap = ref.watch(firebaseBootstrapProvider);
  final repo = FirebaseAndLocalAuthRepository(
    isFirebaseConfigured: bootstrap.isConfigured,
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final authStateStreamProvider = StreamProvider<AppUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

/// Concrete [AuthRepository] backed by Firebase Auth when configured,
/// with a built-in Local Offline Admin fallback so offline-first usage never breaks.
class FirebaseAndLocalAuthRepository implements AuthRepository {
  FirebaseAndLocalAuthRepository({required this._isFirebaseConfigured}) {
    if (_isFirebaseConfigured) {
      _firebaseSub = FirebaseAuth.instance.authStateChanges().listen(
        (fbUser) async {
          if (fbUser == null) {
            if (_current?.isLocalDemo != true) {
              _emit(null);
            }
            return;
          }
          final mapped = await _mapFirebaseUser(fbUser);
          _emit(mapped);
        },
        onError: (_) {},
      );
    }
  }

  final bool _isFirebaseConfigured;
  final StreamController<AppUser?> _controller =
      StreamController<AppUser?>.broadcast();
  StreamSubscription<User?>? _firebaseSub;
  AppUser? _current;

  @override
  bool get isCloudAvailable => _isFirebaseConfigured;

  @override
  AppUser? get currentUser => _current;

  void _emit(AppUser? user) {
    _current = user;
    if (!_controller.isClosed) {
      _controller.add(user);
    }
  }

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _current;
    yield* _controller.stream;
  }

  Future<AppUser> _mapFirebaseUser(User fbUser) async {
    bool isAdmin = false;
    try {
      final adminDoc = await FirebaseFirestore.instance
          .collection('admins')
          .doc(fbUser.uid)
          .get();
      if (adminDoc.exists) {
        final data = adminDoc.data();
        isAdmin = (data?['active'] as bool?) ?? true;
      }
    } catch (_) {
      isAdmin = false;
    }

    return AppUser(
      uid: fbUser.uid,
      email: fbUser.email ?? '',
      displayName: fbUser.displayName,
      isAdmin: isAdmin,
      isLocalDemo: false,
    );
  }

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    if (!_isFirebaseConfigured) {
      throw StateError(
        'Proyek Firebase Cloud belum dikonfigurasi pada build ini. '
        'Gunakan "Mode Admin Lokal (Offline)" atau hubungkan Firebase sesuai FIREBASE_SETUP.md.',
      );
    }

    final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final fbUser = cred.user;
    if (fbUser == null) {
      throw StateError('Gagal memuat sesi pengguna Firebase.');
    }
    final mapped = await _mapFirebaseUser(fbUser);
    _emit(mapped);
    return mapped;
  }

  @override
  Future<AppUser> registerWithEmail({
    required String email,
    required String password,
  }) async {
    if (!_isFirebaseConfigured) {
      throw StateError(
        'Proyek Firebase Cloud belum dikonfigurasi pada build ini. '
        'Lihat FIREBASE_SETUP.md untuk mengaktifkan registrasi cloud.',
      );
    }

    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final fbUser = cred.user;
    if (fbUser == null) {
      throw StateError('Gagal membuat akun pengguna Firebase.');
    }
    final mapped = await _mapFirebaseUser(fbUser);
    _emit(mapped);
    return mapped;
  }

  @override
  Future<AppUser> signInLocalAdmin() async {
    const localAdmin = AppUser(
      uid: 'local-offline-admin',
      email: 'admin@kalori.local',
      displayName: 'Admin Lokal (Offline)',
      isAdmin: true,
      isLocalDemo: true,
    );
    _emit(localAdmin);
    return localAdmin;
  }

  @override
  Future<void> signOut() async {
    if (_isFirebaseConfigured && _current?.isLocalDemo != true) {
      await FirebaseAuth.instance.signOut();
    }
    _emit(null);
  }

  void dispose() {
    _firebaseSub?.cancel();
    _controller.close();
  }
}
