import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A supporter's account, as the app needs to know it.
class SupporterProfile {
  final String id, username;
  final String? clubId;
  const SupporterProfile({
    required this.id,
    required this.username,
    this.clubId,
  });
  factory SupporterProfile.fromRow(Map<String, dynamic> row) =>
      SupporterProfile(
        id: '${row['id']}',
        username: '${row['username']}',
        clubId: row['supported_club_id'] as String?,
      );

  /// The one thing that must be true before a supporter can say anything: the
  /// server refuses a take whose badge does not match a chosen club.
  bool get hasClub => clubId != null;
}

/// A failure the reader is allowed to see, carrying a copy key rather than a
/// server string. Supabase speaks English and this app does not.
class AccountFailure implements Exception {
  final String messageKey;
  const AccountFailure(this.messageKey);
  @override
  String toString() => 'AccountFailure($messageKey)';
}

/// The account boundary.
///
/// Screens talk to this and never to Supabase, for the same reason they talk
/// to [FootballRepository] and never to a JSON file.
abstract class AccountGateway extends ChangeNotifier {
  SupporterProfile? get profile;
  bool get signedIn;

  /// True until the first session check finishes, so the app can hold the
  /// splash instead of flashing the login screen at a signed-in reader.
  bool get restoring;

  Future<bool> usernameAvailable(String username);
  Future<void> signUp({
    required String username,
    required String email,
    required String password,
  });
  Future<void> signIn({
    required String usernameOrEmail,
    required String password,
  });
  Future<void> signOut();
  Future<void> chooseClub(String clubId);

  /// Removes the account and everything it wrote from the server.
  Future<void> deleteAccount();
}

class SupabaseAccounts extends AccountGateway {
  final SupabaseClient client;
  SupporterProfile? _profile;
  bool _restoring = true;
  StreamSubscription<AuthState>? _subscription;
  bool _disposed = false;

  SupabaseAccounts(this.client) {
    _subscription = client.auth.onAuthStateChange.listen((state) async {
      if (state.session == null) {
        _profile = null;
        _restoring = false;
        notifyListeners();
      } else {
        await _loadProfile();
      }
    });
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    if (client.auth.currentSession == null) {
      _restoring = false;
      notifyListeners();
      return;
    }
    await _loadProfile();
  }

  @override
  SupporterProfile? get profile => _profile;
  @override
  bool get signedIn => _profile != null;
  @override
  bool get restoring => _restoring;

  Future<void> _loadProfile() async {
    final id = client.auth.currentUser?.id;
    if (id == null) {
      _profile = null;
      _restoring = false;
      notifyListeners();
      return;
    }
    try {
      final row = await client
          .from('profiles')
          .select('id, username, supported_club_id')
          .eq('id', id)
          .maybeSingle();
      if (_disposed || client.auth.currentUser?.id != id) return;
      _profile = row == null ? null : SupporterProfile.fromRow(row);
    } catch (_) {
      // A profile that cannot be read right now is not a profile that does not
      // exist. Keep whatever was already loaded rather than signing the reader
      // out because the network blinked.
    }
    _restoring = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  Future<bool> usernameAvailable(String username) async {
    try {
      final result = await client.rpc<dynamic>(
        'username_available',
        params: {'p_username': username.trim().toLowerCase()},
      );
      return result == true;
    } catch (_) {
      throw const AccountFailure('authNetwork');
    }
  }

  @override
  Future<void> signUp({
    required String username,
    required String email,
    required String password,
  }) async {
    final name = username.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(name)) {
      throw const AccountFailure('authUsernameShape');
    }
    // Checked before the call so a taken name reads as a taken name rather
    // than as the database constraint it would otherwise trip inside the
    // signup trigger.
    if (!await usernameAvailable(name)) {
      throw const AccountFailure('authUsernameTaken');
    }
    try {
      await client.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'username': name},
      );
    } on AuthException catch (e) {
      throw AccountFailure(_authKey(e));
    } catch (_) {
      throw const AccountFailure('authNetwork');
    }
    await _loadProfile();
  }

  @override
  Future<void> signIn({
    required String usernameOrEmail,
    required String password,
  }) async {
    final input = usernameOrEmail.trim();
    var email = input;
    if (!input.contains('@')) {
      // The server hands back an address only once the password already
      // matched, so this cannot be used to walk usernames into emails.
      try {
        final resolved = await client.rpc<dynamic>(
          'email_for_login',
          params: {'p_username': input.toLowerCase(), 'p_password': password},
        );
        if (resolved is! String || resolved.isEmpty) {
          throw const AccountFailure('authBadCredentials');
        }
        email = resolved;
      } on AccountFailure {
        rethrow;
      } on PostgrestException catch (e) {
        throw AccountFailure(e.code == 'PT429' ? 'authTooMany' : 'authNetwork');
      } catch (_) {
        throw const AccountFailure('authNetwork');
      }
    }
    try {
      await client.auth.signInWithPassword(email: email, password: password);
    } on AuthException catch (e) {
      throw AccountFailure(_authKey(e));
    } catch (_) {
      throw const AccountFailure('authNetwork');
    }
    await _loadProfile();
  }

  @override
  Future<void> signOut() async {
    await client.auth.signOut();
    _profile = null;
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {
    if (client.auth.currentUser == null) {
      throw const AccountFailure('authSignedOut');
    }
    try {
      await client.rpc<void>('delete_account');
    } catch (_) {
      throw const AccountFailure('authNotDeleted');
    }
    // The account is gone, so the server may refuse to end its session. The
    // device forgets the tokens either way.
    try {
      await client.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    _profile = null;
    notifyListeners();
  }

  @override
  Future<void> chooseClub(String clubId) async {
    final id = client.auth.currentUser?.id;
    if (id == null) throw const AccountFailure('authSignedOut');
    try {
      final row = await client
          .from('profiles')
          .update({'supported_club_id': clubId})
          .eq('id', id)
          .select('id, username, supported_club_id')
          .single();
      _profile = SupporterProfile.fromRow(row);
      notifyListeners();
    } catch (_) {
      throw const AccountFailure('authClubNotSaved');
    }
  }

  /// Supabase reports in English. Map the cases a reader can actually cause;
  /// everything else is a generic failure rather than a leaked server string.
  static String _authKey(AuthException e) {
    final message = e.message.toLowerCase();
    if (message.contains('already registered') ||
        e.code == 'user_already_exists') {
      return 'authEmailTaken';
    }
    if (message.contains('invalid login credentials')) {
      return 'authBadCredentials';
    }
    if (message.contains('password')) return 'authWeakPassword';
    if (message.contains('email')) return 'authBadEmail';
    return 'authFailed';
  }
}
