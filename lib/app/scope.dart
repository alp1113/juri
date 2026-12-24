import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/accounts.dart';
import '../data/community.dart';
import '../data/feed.dart';
import '../data/local_state.dart';
import '../data/profiles.dart';
import '../data/match_models.dart';
import '../data/staff_models.dart';
import '../data/remote_takes.dart';
import '../data/repository.dart';

class AppScope extends InheritedNotifier<Listenable> {
  final FootballRepository repository;
  final LocalUserState user;

  /// The feed boundary, built over the same sources every screen uses.
  final FeedRepository feed;

  /// Null when the app is running without a server — which is how every data
  /// test builds it, and how the app behaved before there was one.
  final AccountGateway? accounts;
  final RemoteTakes? remote;
  final CommunityService? community;

  /// Where other supporters' profiles come from. Null in a local build, where
  /// the only profile that exists is the one on this device.
  final ProfileDirectory? profiles;

  AppScope({
    super.key,
    required this.repository,
    required this.user,
    required super.child,
    this.accounts,
    this.remote,
    this.community,
    this.profiles,
  }) : feed = LocalFeedRepository(
         football: repository,
         user: user,
         remoteTakes: remote == null ? null : () => remote.takes,
         isPublished: remote == null ? null : (id) => remote.isPublished(id),
       ),
       // Votes, remote takes and account changes used to land in RemoteTakes
       // without this widget hearing them. Screens read those through
       // AppScope.of, so a like sat invisible until an unrelated rebuild.
       super(
         notifier: Listenable.merge([user, ?accounts, ?remote, ?community]),
       );
  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  void _requireOwner() {
    if (accounts != null &&
        (!accounts!.signedIn ||
            user.accountId != accounts!.profile!.id ||
            remote?.isCurrent != true)) {
      throw const AccountFailure('authSignedOut');
    }
  }

  void tick() {
    if (user.haptics) HapticFeedback.selectionClick();
  }

  /// Saves a rating on the device, then mirrors it to the server.
  ///
  /// The local write is awaited and the push is not: a supporter rating a
  /// match on the metro sees the score land immediately, and the take reaches
  /// everyone else when there is signal. A failed push leaves the review on
  /// the phone, where the next sign-in sweep will pick it up.
  Future<void> saveAndPublish({
    required String appearanceId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    _requireOwner();
    final review = await user.saveReview(
      appearanceId: appearanceId,
      genelPuan: genelPuan,
      attributes: attributes,
      juriNotu: juriNotu,
    );
    unawaited(_publishAndRecount(review));
  }

  /// Saves a fixture verdict on the device, then mirrors it to the server.
  /// Same contract as [saveAndPublish]: the local write is awaited, the push
  /// is not.
  Future<void> saveAndPublishMatchRating({
    required String matchId,
    required double score,
    String? note,
  }) async {
    _requireOwner();
    final rating = await user.saveMatchRating(
      matchId: matchId,
      score: score,
      note: note,
    );
    unawaited(_publishAndRecountMatch(rating));
  }

  Future<void> saveAndPublishCoachReview({
    required String assignmentId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    _requireOwner();
    final review = await user.saveCoachReview(
      assignmentId: assignmentId,
      genelPuan: genelPuan,
      attributes: attributes,
      juriNotu: juriNotu,
    );
    unawaited(_publishAndRecountCoach(review));
  }

  Future<void> saveAndPublishPresidentReview({
    required String termId,
    required double genelPuan,
    Map<String, double> attributes = const {},
    String? juriNotu,
  }) async {
    _requireOwner();
    final review = await user.savePresidentReview(
      termId: termId,
      genelPuan: genelPuan,
      attributes: attributes,
      juriNotu: juriNotu,
    );
    unawaited(_publishAndRecountPresident(review));
  }

  /// Pushes the rating, then pulls down the totals it moved.
  ///
  /// The reader's own rating counts toward the community score, but the
  /// app only ever shows the server's totals: pushing without
  /// pulling left the rankings frozen until the next sign-in. A failed push is
  /// recorded by [RemoteTakes], which is what raises the retry banner.
  Future<void> _publishAndRecount(MatchReview review) async {
    await remote?.publish(review);
    await remote?.refreshScores();
  }

  Future<void> _publishAndRecountMatch(MatchRating rating) async {
    await remote?.publishMatchRating(rating);
    await remote?.reloadMyMatchRating(rating.matchId);
    await remote?.refreshScores();
  }

  Future<void> _publishAndRecountCoach(CoachReview review) async {
    await remote?.publishCoachReview(review);
    await remote?.refreshScores();
  }

  Future<void> _publishAndRecountPresident(PresidentReview review) async {
    await remote?.publishPresidentReview(review);
    await remote?.refreshScores();
  }

  /// Sends everything the server has not accepted yet. True when nothing is
  /// left waiting.
  Future<bool> retryUploads() => sweepUploads(user, remote);
}

/// The one route by which saved ratings reach the server in bulk.
Future<bool> sweepUploads(LocalUserState user, RemoteTakes? server) async {
  if (server == null) return true;
  await server.publishAll(user.matchReviews.values.toList());
  await server.publishAllMatchRatings(user.matchRatings.values.toList());
  await server.publishAllCoachReviews(user.coachReviews.values.toList());
  await server.publishAllPresidentReviews(
    user.presidentReviews.values.toList(),
  );
  return server.failedCount == 0;
}

/// Deliberately fire-and-forget. Named so that reads as a decision rather than
/// a missing await.
void unawaited(Future<void>? future) {
  future?.catchError((_) {});
}

/// Asks for the written ratings a screen is about to show. Placed beside the
/// list itself; draws nothing.
class LoadNotes extends StatefulWidget {
  final NotesOf kind;
  final String id;
  const LoadNotes(this.kind, this.id, {super.key});
  @override
  State<LoadNotes> createState() => _LoadNotesState();
}

class _LoadNotesState extends State<LoadNotes> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Runs again after a refresh drops the rows; asking twice is a no-op.
    unawaited(AppScope.of(context).remote?.loadNotes(widget.kind, widget.id));
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
