/// Domain entity representing an authenticated user or admin session.
class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    this.displayName,
    this.isAdmin = false,
    this.isLocalDemo = false,
  });

  final String uid;
  final String email;
  final String? displayName;
  final bool isAdmin;
  final bool isLocalDemo;
}
