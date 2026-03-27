/// AppUser — Domain model wrapping the Supabase User.
///
/// Decouples the rest of the app from Supabase's User type,
/// making it easy to swap auth providers in the future.
library;

import 'package:supabase_flutter/supabase_flutter.dart' show User;

class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    this.displayName,
    this.avatarUrl,
    this.createdAt,
  });

  /// Construct from a Supabase [User].
  factory AppUser.fromSupabaseUser(User user) {
    final metadata = user.userMetadata;
    return AppUser(
      id: user.id,
      email: user.email ?? '',
      displayName: metadata?['display_name'] as String? ??
          metadata?['full_name'] as String? ??
          metadata?['name'] as String?,
      avatarUrl: metadata?['avatar_url'] as String? ??
          metadata?['picture'] as String?,
      createdAt: DateTime.tryParse(user.createdAt),
    );
  }

  /// Unique user identifier.
  final String id;

  /// User's email address.
  final String email;

  /// User-chosen display name (optional).
  final String? displayName;

  /// Profile picture URL (optional).
  final String? avatarUrl;

  /// When the account was created.
  final DateTime? createdAt;

  /// Returns the best available name for display.
  String get displayLabel =>
      displayName?.isNotEmpty == true ? displayName! : email.split('@').first;

  /// First letter for avatar placeholder.
  String get initials => displayLabel.isNotEmpty ? displayLabel[0].toUpperCase() : '?';

  AppUser copyWith({
    String? displayName,
    String? avatarUrl,
  }) {
    return AppUser(
      id: id,
      email: email,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      createdAt: createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is AppUser && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'AppUser(id: $id, email: $email, name: $displayLabel)';
}
