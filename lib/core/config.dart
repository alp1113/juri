/// Where the app talks to the server.
///
/// The publishable key is public by construction: it ships inside every copy of the
/// binary, and Supabase is designed that way. It grants nothing on its own —
/// every table is behind row level security, so this key can only do what an
/// unauthenticated caller is allowed to do, which is almost nothing. The
/// secret key is the one that must never appear in this app.
///
/// Both can be overridden at build time:
///   flutter build ios --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_PUBLISHABLE_KEY=...
abstract final class Backend {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://nvfywqnmlhnlkcwtddye.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_r7TiyapKMNuMkhX_OU8v5Q_hWNoksuJ',
  );
  static bool get configured => url.isNotEmpty && publishableKey.isNotEmpty;

  /// Stamped in by the deploy script. During a pilot the single most useful
  /// thing a tester can tell you is which build they were looking at, and
  /// "the latest one" is never true for everybody at once.
  static const buildStamp = String.fromEnvironment('BUILD_STAMP');
}
