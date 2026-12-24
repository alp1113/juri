/// How much agreement the app requires before it will show a number.
///
/// These are the rules that keep a community score honest: a mean drawn from
/// two people is not a verdict, and the app would rather say "henüz
/// puanlanmadı" than dress one opinion up as the crowd's.
///
/// A ten-person pilot cannot clear them. Five ratings on the *same player in
/// the same match*, across 618 players and 45 finished fixtures, is a threshold built
/// for thousands of supporters — ten friends rating whatever they fancy would
/// never publish a single score, and the pilot would test the feed while never
/// once showing the thing the product is actually about.
///
/// So there is a pilot mode. It is deliberately a **build flag, not a
/// constant**: "we'll put it back before launch" is exactly the kind of promise
/// that gets forgotten, whereas a default of `false` means a release build has
/// the real thresholds unless somebody explicitly asks for otherwise.
///
///   flutter build web --dart-define=PILOT_MODE=true
///
/// Nothing about the honesty machinery changes underneath. A two-rating score
/// still carries the low-sample caption, the distribution bars still show the
/// shape, and a club score still needs its own supporters. The bar moves; the
/// labelling does not.
abstract final class Thresholds {
  static const pilot = bool.fromEnvironment('PILOT_MODE');

  /// Ratings on one appearance before its score is shown at all.
  static int get publish => pilot ? 2 : 5;

  /// Above this many ratings a score stops being flagged as a small sample.
  static const lowSampleCeiling = 20;

  /// Rated matches a player needs before they carry a season score.
  static int get seasonMatches => pilot ? 1 : 3;

  /// Rated matches a player needs before they can be ranked against others.
  static int get rankingMatches => pilot ? 1 : 5;
}
