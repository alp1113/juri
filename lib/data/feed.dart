import 'feed_models.dart';
import 'local_state.dart';
import 'match_models.dart';
import 'models.dart';
import 'moments.dart';
import 'repository.dart';

/// The boundary a server implementation will replace.
///
/// Mirrors [FootballRepository]: the widgets ask this for a list of feed items
/// and never learn where they came from, so swapping the local composer for a
/// Supabase-backed one touches no screen.
abstract class FeedRepository {
  /// The reader's feed under one filter, ranked and ready to render.
  List<FeedItem> feed({
    required FeedFilter filter,
    required String supporterClubId,
    int limit,
  });

  /// Every take the device can see, newest first, with nothing else mixed in.
  /// The posts surface is only this — no moments, prompts or polls.
  List<Take> get allTakes;

  /// Takes written about one player, newest first.
  List<Take> takesForPlayer(String playerId);

  /// Takes written about one appearance, newest first.
  List<Take> takesForAppearance(String appearanceId);

  /// Every moment the fixture data supports, newest first.
  List<LeagueMoment> get moments;

  /// True while no take the device can see has been published anywhere.
  /// Drives the one line on Sözler that tells the reader why the list is
  /// only theirs so far.
  bool get takesAreLocalOnly;
}

/// Composes a feed out of what this device can actually prove about the
/// league: moments folded from the fixture file, prompts pointing at
/// football the reader has not judged yet, and man-of-the-match polls.
/// Written takes belong on Sözler, via [allTakes].
class LocalFeedRepository implements FeedRepository {
  final FootballRepository football;
  final LocalUserState user;

  /// Other supporters' takes, when a server is attached. Left null the app
  /// runs exactly as it did before there was one, which is also how every
  /// data test constructs it.
  final List<Take> Function()? remoteTakes;

  /// Whether a local review has already been accepted by the server. Own
  /// takes are always built from the phone copy; without this they would stay
  /// captioned as unpublished even after a successful push.
  final bool Function(String appearanceId)? isPublished;

  LocalFeedRepository({
    required this.football,
    required this.user,
    this.remoteTakes,
    this.isPublished,
  });

  List<LeagueMoment>? _moments;

  /// Moments depend only on the bundled fixtures, which never change while the
  /// app runs, so this is computed once and never invalidated.
  @override
  List<LeagueMoment> get moments =>
      _moments ??= MomentFinder.season(football.matches, {
        for (final m in football.matches)
          m.id: football.appearancesForMatch(m.id),
      });

  @override
  bool get takesAreLocalOnly => _takes().every((t) => !t.published);

  /// The reader's own takes come from local state rather than from the server
  /// copy: it is authoritative for them, it is current the instant they hit
  /// save, and it is there with no signal.
  List<Take> _takes() {
    final out = <Take>[];
    for (final review in user.reviewHistory) {
      final appearance = football.appearance(review.appearanceId);
      if (appearance == null) continue;
      final take = Take.fromReview(
        review,
        appearance,
        mine: true,
        published: isPublished?.call(review.appearanceId) ?? false,
      );
      if (take != null) out.add(take);
    }
    for (final take in remoteTakes?.call() ?? const <Take>[]) {
      if (take.mine) continue;
      if (football.appearance(take.appearanceId) == null) continue;
      out.add(take);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  @override
  List<Take> get allTakes => List.unmodifiable(_takes());

  @override
  List<Take> takesForPlayer(String playerId) =>
      _takes().where((t) => t.playerId == playerId).toList();

  @override
  List<Take> takesForAppearance(String appearanceId) =>
      _takes().where((t) => t.appearanceId == appearanceId).toList();

  @override
  List<FeedItem> feed({
    required FeedFilter filter,
    required String supporterClubId,
    int limit = 60,
  }) {
    // Takes live on Sözler. Akış is the league's own furniture: moments the
    // fixture file can prove, a couple of asks, man-of-the-match, editorial.
    final items = <FeedItem>[
      for (final take in _takes().take(40)) TakeItem(take),
      for (final moment in moments) MomentItem(moment),
      ..._prompts(supporterClubId),
      ..._polls(),
    ];
    final scoped = filter == FeedFilter.myClub
        ? items.where((i) => i.clubs.contains(supporterClubId)).toList()
        : items;
    final now = DateTime.now().toUtc();
    final ranked = scoped.toList()
      ..sort((a, b) {
        final byScore = _score(
          b,
          filter,
          supporterClubId,
          now,
        ).compareTo(_score(a, filter, supporterClubId, now));
        return byScore != 0 ? byScore : b.at.compareTo(a.at);
      });
    return List.unmodifiable(
      _withEditorial(_diversify(ranked).take(limit).toList()),
    );
  }

  /// Importance, decayed by age and lifted by how close the item sits to the
  /// reader's own stand. "Süper Lig" drops the affinity term so the league
  /// tab is the same league for everybody.
  double _score(
    FeedItem item,
    FeedFilter filter,
    String supporterClubId,
    DateTime now,
  ) {
    final days = now.difference(item.at).inMinutes / 1440;
    final recency = 1 / (1 + (days < 0 ? 0 : days) / 4);
    var affinity = 1.0;
    if (item.clubs.contains(supporterClubId)) {
      affinity = 1.7;
    } else if (item.clubs.any(MomentFinder.bigFour.contains)) {
      affinity = 1.15;
    }
    return item.weight * recency * (filter == FeedFilter.league ? 1 : affinity);
  }

  /// Keeps two cards about the same player or the same fixture from sitting on
  /// top of each other. A hat-trick and that player's first goal are both true
  /// and both his, and reading them back to back makes the feed look broken.
  List<FeedItem> _diversify(List<FeedItem> ranked) {
    final pool = ranked.toList();
    final out = <FeedItem>[];
    while (pool.isNotEmpty) {
      // Take the best remaining item that is not about what we just showed.
      // Falling back to index 0 only happens when everything left shares one
      // subject, which is a real state and better than dropping the items.
      var index = 0;
      if (out.isNotEmpty && out.last.subject != null) {
        final alternative = pool.indexWhere(
          (i) => i.subject != out.last.subject,
        );
        if (alternative >= 0) index = alternative;
      }
      out.add(pool.removeAt(index));
    }
    return out;
  }

  /// The league's own furniture, dealt into the feed at fixed depths so it
  /// reads as part of the scroll rather than as a separate screen.
  static const _editorialSlots = {
    0: EditorialKind.spotlight,
    4: EditorialKind.fixtures,
    9: EditorialKind.scorers,
    15: EditorialKind.standings,
  };

  List<FeedItem> _withEditorial(List<FeedItem> items) {
    final out = <FeedItem>[];
    for (var i = 0; i <= items.length; i++) {
      final slot = _editorialSlots[i];
      if (slot != null) out.add(EditorialItem(slot));
      if (i < items.length) out.add(items[i]);
    }
    // Anything the list was too short to reach still belongs on the page.
    for (final slot in _editorialSlots.values) {
      if (!out.any((e) => e is EditorialItem && e.kind == slot)) {
        out.add(EditorialItem(slot));
      }
    }
    return out..add(const EditorialItem(EditorialKind.links));
  }

  /// At most two asks, both dismissible, both pointing at football the reader
  /// has actually seen listed rather than at a generic "post something".
  List<PromptItem> _prompts(String supporterClubId) {
    final out = <PromptItem>[];
    final latest = football
        .matchesForClub(supporterClubId)
        .where((m) => m.status == MatchStatus.finished)
        .firstOrNull;
    if (latest != null) {
      final rateable = football
          .appearancesForMatch(latest.id)
          .where((a) => a.clubId == supporterClubId && a.reviewPermitted);
      if (rateable.isNotEmpty &&
          rateable.every((a) => user.reviewFor(a.id) == null)) {
        out.add(
          PromptItem(
            kind: PromptKind.rateLatest,
            matchId: latest.id,
            matchClubs: {latest.homeClubId, latest.awayClubId},
          ),
        );
      }
    }
    for (final review in user.reviewHistory) {
      final note = review.juriNotu?.trim();
      if (note != null && note.isNotEmpty) continue;
      // Only a score strong enough to argue about is worth a prompt; a 6 needs
      // no defending.
      if (review.genelPuan < 8 && review.genelPuan > 4) continue;
      final appearance = football.appearance(review.appearanceId);
      final match = appearance == null
          ? null
          : football.match(appearance.matchId);
      if (appearance == null || match == null) continue;
      out.add(
        PromptItem(
          kind: PromptKind.explainRating,
          matchId: match.id,
          matchClubs: {match.homeClubId, match.awayClubId},
          appearanceId: appearance.id,
        ),
      );
      break;
    }
    return out
        .where((p) => !user.dismissedPrompts.contains(p.id))
        .take(2)
        .toList();
  }

  /// Man of the match, over the players the fixture data puts on the
  /// scoresheet. A match nobody scored or assisted in has nothing to choose
  /// between, so it gets no poll rather than a list of eleven names.
  List<PollItem> _polls({int matches = 3}) {
    final finished =
        football.matches.where((m) => m.status == MatchStatus.finished).toList()
          ..sort((a, b) => b.kickoff.compareTo(a.kickoff));
    final out = <PollItem>[];
    for (final match in finished.take(matches)) {
      final candidates = <String>[];
      for (final e in match.events) {
        if (!e.isGoal && !e.isAssist) continue;
        if (candidates.contains(e.playerId)) continue;
        if (football.player(e.playerId) == null) continue;
        candidates.add(e.playerId);
      }
      if (candidates.length < 2) continue;
      out.add(
        PollItem(
          matchId: match.id,
          candidateIds: candidates.take(5).toList(),
          matchClubs: {match.homeClubId, match.awayClubId},
          kickoff: match.kickoff,
        ),
      );
    }
    return out;
  }
}

/// The players a poll offers, resolved against the squad data.
List<Player> pollCandidates(FootballRepository football, PollItem poll) => [
  for (final id in poll.candidateIds)
    if (football.player(id) != null) football.player(id)!,
];
