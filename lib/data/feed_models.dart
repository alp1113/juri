import 'match_models.dart';

/// Which slice of the feed the reader is looking at.
enum FeedFilter { forYou, myClub, league }

/// The longest a take may run. Short enough that a take is an opinion rather
/// than an essay, and short enough to read in a scrolling list.
const takeMaxLength = 280;

/// What the public counts become after tapping [direction].
///
/// Second tap on the same direction clears, which is what every up/down
/// control does. One tap can move both numbers: flipping an up to a down
/// takes one off the left and adds one to the right.
({int likes, int dislikes, int mine}) applyVote({
  required int likes,
  required int dislikes,
  required int mine,
  required int direction,
}) {
  final now = mine == direction ? 0 : direction;
  return shiftVote(likes: likes, dislikes: dislikes, was: mine, now: now);
}

/// Moves the counters from [was] to [now] without inferring which button
/// was pressed. The server path already knows both ends of the change.
({int likes, int dislikes, int mine}) shiftVote({
  required int likes,
  required int dislikes,
  required int was,
  required int now,
}) => (
  likes: (likes + (now == 1 ? 1 : 0) - (was == 1 ? 1 : 0)).clamp(0, 1 << 30),
  dislikes: (dislikes + (now == -1 ? 1 : 0) - (was == -1 ? 1 : 0)).clamp(
    0,
    1 << 30,
  ),
  mine: now,
);

/// A supporter's written opinion about one player in one match.
///
/// A take is never free-floating text: it hangs off a rating of a specific
/// appearance. That is what gives "he was incredible" its meaning — who said
/// it, about which ninety minutes, and from which stand. It also rate-limits
/// the feed to football that was actually watched.
class Take {
  final String id,
      authorId,
      authorClubId,
      appearanceId,
      playerId,
      matchId,
      clubId,
      body;
  final double score;
  final DateTime createdAt;
  final DateTime? editedAt;
  final int likeCount, dislikeCount, replyCount;

  /// The author's username. Null for the reader's own takes, which the card
  /// labels rather than names.
  final String? authorName;

  /// How this reader voted: 1 up, -1 down, 0 not yet. Both directions are
  /// public, so a card shows two counts rather than one net number.
  final int myVote;

  /// Written by the reader holding the phone.
  final bool mine;

  /// False while the take lives only on this device. The card says so rather
  /// than implying an audience the write has not reached. Local state stays
  /// authoritative for the body and score; this flag only tracks whether the
  /// server has accepted the same appearance.
  final bool published;

  const Take({
    required this.id,
    required this.authorId,
    required this.authorClubId,
    required this.appearanceId,
    required this.playerId,
    required this.matchId,
    required this.clubId,
    required this.body,
    required this.score,
    required this.createdAt,
    this.editedAt,
    this.likeCount = 0,
    this.dislikeCount = 0,
    this.replyCount = 0,
    this.authorName,
    this.myVote = 0,
    this.mine = false,
    this.published = false,
  });

  bool get likedByMe => myVote == 1;
  bool get dislikedByMe => myVote == -1;

  /// A take as the server stores it, with the author's profile embedded.
  factory Take.fromRow(
    Map<String, dynamic> row, {
    required String? currentUserId,
    required Map<String, int> myVotes,
  }) {
    final profile = row['profiles'];
    final id = '${row['id']}';
    return Take(
      id: id,
      authorId: '${row['user_id']}',
      authorClubId: '${row['supporter_club_id']}',
      appearanceId: '${row['appearance_id']}',
      playerId: '${row['player_id']}',
      matchId: '${row['match_id']}',
      clubId: '${row['club_id']}',
      body: '${row['body']}',
      score: (row['genel_puan'] as num).toDouble(),
      createdAt: DateTime.parse(row['created_at'] as String),
      editedAt: row['edited_at'] == null
          ? null
          : DateTime.parse(row['edited_at'] as String),
      likeCount: (row['like_count'] as num?)?.toInt() ?? 0,
      dislikeCount: (row['dislike_count'] as num?)?.toInt() ?? 0,
      replyCount: (row['reply_count'] as num?)?.toInt() ?? 0,
      authorName: profile is Map ? profile['username'] as String? : null,
      myVote: myVotes[id] ?? 0,
      mine: currentUserId != null && '${row['user_id']}' == currentUserId,
      published: true,
    );
  }

  /// A saved review carrying a note is already a take; the appearance supplies
  /// the player and match the note is about. [published] is the server's word,
  /// not the phone's: a just-saved note stays unpublished until the push
  /// lands, so the card does not claim an audience it does not have.
  static Take? fromReview(
    MatchReview review,
    PlayerAppearance appearance, {
    required bool mine,
    bool published = false,
  }) {
    final body = review.juriNotu?.trim();
    if (body == null || body.isEmpty) return null;
    return Take(
      id: review.id,
      authorId: review.userId,
      authorClubId: review.supporterClubId,
      appearanceId: review.appearanceId,
      playerId: appearance.playerId,
      matchId: appearance.matchId,
      clubId: appearance.clubId,
      body: body,
      score: review.genelPuan,
      createdAt: review.createdAt,
      editedAt: review.editedAt,
      mine: mine,
      published: published,
    );
  }

  bool get edited => editedAt != null;
  DateTime get updatedAt => editedAt ?? createdAt;

  /// Whether the card should wear the "saved on this device" caption.
  ///
  /// A missing [published] flag is not enough once a server exists: own rows
  /// are dropped from the community refresh so they are not shown twice, and
  /// a session that has not finished reconciling would otherwise caption
  /// every live take as local. With a server the line is only honest if we
  /// tried to push this appearance and the server refused.
  bool locallyUnpublished({
    required bool hasServer,
    bool publishFailed = false,
  }) {
    if (published) return false;
    if (!mine) return false;
    if (!hasServer) return true;
    return publishFailed;
  }
}

/// Something the fixture data itself can prove happened.
///
/// Every kind here is folded out of lineups, minutes and the five published
/// event types. Nothing in this list is an opinion, so the feed has real
/// content on the day it ships, before a single supporter has spoken.
enum MomentKind {
  hatTrick,
  comeback,
  lateWinner,
  redCard,
  rout,
  derby,
  benchImpact,
  brace,
  assistDouble,
  cleanSheet,
  firstGoal,
}

/// How loudly a moment argues for its place in the feed, before recency and
/// club affinity are applied.
int momentWeight(MomentKind kind) => switch (kind) {
  MomentKind.hatTrick => 100,
  MomentKind.comeback => 80,
  MomentKind.lateWinner => 78,
  MomentKind.redCard => 70,
  MomentKind.rout => 62,
  MomentKind.derby => 60,
  MomentKind.benchImpact => 58,
  MomentKind.brace => 55,
  MomentKind.assistDouble => 50,
  MomentKind.cleanSheet => 45,
  MomentKind.firstGoal => 40,
};

class LeagueMoment {
  final MomentKind kind;
  final String matchId, clubId;

  /// Null for moments that belong to a fixture rather than to one player —
  /// a rout or a derby is not anybody's personal moment.
  final String? playerId;

  /// Goals, assists or the minute, depending on the kind. Null where the kind
  /// carries no number of its own.
  final int? value;
  final DateTime at;
  const LeagueMoment({
    required this.kind,
    required this.matchId,
    required this.clubId,
    required this.at,
    this.playerId,
    this.value,
  });
  String get id => 'moment-${kind.name}-$matchId-${playerId ?? clubId}';
  int get weight => momentWeight(kind);
}

/// A nudge toward the one thing the reader can do that the app cannot do for
/// them. Prompts are the only feed items that ask rather than tell, so they
/// are capped and individually dismissible.
enum PromptKind {
  /// Your club played and you have not rated anybody in that match.
  rateLatest,

  /// You gave a score strong enough to be worth explaining and left no note.
  explainRating,
}

/// Editorial blocks carried inside the feed rather than on a separate screen.
/// The feed is the home surface, so the league's own furniture — the round,
/// the table, the scorers — rides in it as cards.
enum EditorialKind { spotlight, fixtures, scorers, standings, links }

sealed class FeedItem {
  const FeedItem();
  String get id;

  /// When the thing happened. Match kickoff for a moment, the write time for
  /// a take. Drives both ordering and the recency decay.
  DateTime get at;

  /// Clubs this item concerns. Drives the "Takımım" filter and the affinity
  /// term in the ranking.
  Set<String> get clubs;

  /// Base importance before recency and affinity.
  int get weight;

  /// A player or match this item is about, so the ranking can avoid running
  /// two cards about the same thing back to back.
  String? get subject;
}

/// One answer inside a take's thread.
///
/// [parentId] is the whole structure: null means the reply hangs directly off
/// the take, anything else means it answers another reply. [depth] is the
/// server's cache of how far down that chain it sits, so a list can indent a
/// row without walking it.
class Reply {
  final String id, reviewId, authorId, authorClubId, body;
  final String? parentId, authorName;
  final int depth, likeCount, dislikeCount, myVote;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool mine;

  const Reply({
    required this.id,
    required this.reviewId,
    required this.authorId,
    required this.authorClubId,
    required this.body,
    required this.createdAt,
    this.parentId,
    this.authorName,
    this.depth = 0,
    this.likeCount = 0,
    this.dislikeCount = 0,
    this.myVote = 0,
    this.editedAt,
    this.mine = false,
  });

  factory Reply.fromRow(
    Map<String, dynamic> row, {
    required String? currentUserId,
    required Map<String, int> myVotes,
  }) {
    final profile = row['profiles'];
    final id = '${row['id']}';
    return Reply(
      id: id,
      reviewId: '${row['review_id']}',
      parentId: row['parent_id'] == null ? null : '${row['parent_id']}',
      authorId: '${row['user_id']}',
      authorClubId: '${row['supporter_club_id']}',
      body: '${row['body']}',
      depth: (row['depth'] as num?)?.toInt() ?? 0,
      likeCount: (row['like_count'] as num?)?.toInt() ?? 0,
      dislikeCount: (row['dislike_count'] as num?)?.toInt() ?? 0,
      myVote: myVotes[id] ?? 0,
      authorName: profile is Map ? profile['username'] as String? : null,
      createdAt: DateTime.parse(row['created_at'] as String),
      editedAt: row['edited_at'] == null
          ? null
          : DateTime.parse(row['edited_at'] as String),
      mine: currentUserId != null && '${row['user_id']}' == currentUserId,
    );
  }

  bool get likedByMe => myVote == 1;
  bool get dislikedByMe => myVote == -1;
  bool get edited => editedAt != null;
  DateTime get updatedAt => editedAt ?? createdAt;

  Reply withVote({
    required int vote,
    required int likes,
    required int dislikes,
  }) => Reply(
    id: id,
    reviewId: reviewId,
    parentId: parentId,
    authorId: authorId,
    authorClubId: authorClubId,
    body: body,
    depth: depth,
    likeCount: likes,
    dislikeCount: dislikes,
    myVote: vote,
    authorName: authorName,
    createdAt: createdAt,
    editedAt: editedAt,
    mine: mine,
  );
}

/// Flattens a thread into display order: every reply directly under the one it
/// answers, newest branches last, so a list can render it with indentation.
///
/// Orphans — a reply whose parent was deleted or hidden out from under it —
/// are surfaced at the root rather than dropped, because losing somebody's
/// words to a moderation action on a different row is worse than a stray
/// indent.
List<Reply> threadOrder(Iterable<Reply> replies) {
  final all = replies.toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  final ids = {for (final r in all) r.id};
  final children = <String?, List<Reply>>{};
  for (final r in all) {
    final key = r.parentId != null && ids.contains(r.parentId)
        ? r.parentId
        : null;
    (children[key] ??= []).add(r);
  }
  final out = <Reply>[];
  void walk(String? parent) {
    for (final r in children[parent] ?? const <Reply>[]) {
      out.add(r);
      walk(r.id);
    }
  }

  walk(null);
  return out;
}

class TakeItem extends FeedItem {
  final Take take;
  const TakeItem(this.take);
  @override
  String get id => 'take-${take.id}';
  @override
  DateTime get at => take.updatedAt;
  @override
  Set<String> get clubs => {take.clubId, take.authorClubId};
  @override
  int get weight => 90 + take.likeCount - take.dislikeCount;
  @override
  String? get subject => take.playerId;
}

class MomentItem extends FeedItem {
  final LeagueMoment moment;
  const MomentItem(this.moment);
  @override
  String get id => moment.id;
  @override
  DateTime get at => moment.at;
  @override
  Set<String> get clubs => {moment.clubId};
  @override
  int get weight => moment.weight;
  @override
  String? get subject => moment.playerId ?? moment.matchId;
}

class PromptItem extends FeedItem {
  final PromptKind kind;
  final String matchId;
  final Set<String> matchClubs;

  /// Set for [PromptKind.explainRating], where the prompt points at one
  /// specific rating the reader already gave.
  final String? appearanceId;
  const PromptItem({
    required this.kind,
    required this.matchId,
    required this.matchClubs,
    this.appearanceId,
  });
  @override
  String get id => 'prompt-${kind.name}-${appearanceId ?? matchId}';
  @override
  DateTime get at => DateTime.now().toUtc();
  @override
  Set<String> get clubs => matchClubs;
  @override
  int get weight => 95;
  @override
  String? get subject => matchId;
}

class PollItem extends FeedItem {
  final String matchId;
  final List<String> candidateIds;
  final Set<String> matchClubs;
  final DateTime kickoff;
  const PollItem({
    required this.matchId,
    required this.candidateIds,
    required this.matchClubs,
    required this.kickoff,
  });
  @override
  String get id => 'poll-$matchId';
  @override
  DateTime get at => kickoff;
  @override
  Set<String> get clubs => matchClubs;
  @override
  int get weight => 72;
  @override
  String? get subject => matchId;
}

class EditorialItem extends FeedItem {
  final EditorialKind kind;
  const EditorialItem(this.kind);
  @override
  String get id => 'editorial-${kind.name}';
  @override
  DateTime get at => DateTime.now().toUtc();
  @override
  Set<String> get clubs => const {};
  @override
  int get weight => 0;
  @override
  String? get subject => null;
}
