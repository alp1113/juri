import 'attributes.dart';
import 'models.dart';

/// A head coach the dataset can name.
///
/// Photographs are optional. A missing portrait falls back to initials —
/// inventing a face would be the same lie the player layer refuses to tell.
class Coach {
  final String id, name;
  final String? nationality, photo;
  const Coach({
    required this.id,
    required this.name,
    this.nationality,
    this.photo,
  });
  factory Coach.fromJson(Map<String, dynamic> j) => Coach(
    id: '${j['id']}',
    name: j['display_name'] as String,
    nationality: j['nationality'] as String?,
    photo: bundledPhoto(j),
  );

  String get initials => name
      .split(' ')
      .where((s) => s.isNotEmpty)
      .take(2)
      .map((s) => s[0])
      .join();
}

/// The person who is the public face of a club's administration.
///
/// The copy around them says "Başkan ve Yönetim" because many of the
/// decisions being judged are collective. The profile identity stays one
/// person, so a term is never blended with the next.
class President {
  final String id, name;
  final String? photo;
  const President({required this.id, required this.name, this.photo});
  factory President.fromJson(Map<String, dynamic> j) => President(
    id: '${j['id']}',
    name: j['display_name'] as String,
    photo: bundledPhoto(j),
  );

  String get initials => name
      .split(' ')
      .where((s) => s.isNotEmpty)
      .take(2)
      .map((s) => s[0])
      .join();
}

/// One continuous appointment of a coach at a club.
///
/// [end] is exclusive. A kickoff landing on the boundary belongs to the next
/// spell, which is how an afternoon sacking and an evening interim do not
/// both claim the same fixture.
class CoachSpell {
  final String id, coachId, clubId;
  final DateTime? start, end;
  final bool interim;
  const CoachSpell({
    required this.id,
    required this.coachId,
    required this.clubId,
    this.start,
    this.end,
    this.interim = false,
  });
  factory CoachSpell.fromJson(Map<String, dynamic> j) => CoachSpell(
    id: '${j['id']}',
    coachId: '${j['coach_id']}',
    clubId: '${j['club_id']}',
    start: DateTime.tryParse('${j['start'] ?? ''}'),
    end: DateTime.tryParse('${j['end'] ?? ''}'),
    interim: j['interim'] == true,
  );

  bool covers(DateTime kickoff) {
    if (start != null && kickoff.isBefore(start!)) return false;
    if (end != null && !kickoff.isBefore(end!)) return false;
    return true;
  }
}

/// One continuous term of a president at a club in one season.
///
/// A mid-season change produces a second term rather than one blended
/// rating. [end] null means still in office.
class PresidentTerm {
  final String id, presidentId, clubId, season;
  final DateTime? start, end;
  const PresidentTerm({
    required this.id,
    required this.presidentId,
    required this.clubId,
    required this.season,
    this.start,
    this.end,
  });
  factory PresidentTerm.fromJson(Map<String, dynamic> j) => PresidentTerm(
    id: '${j['id']}',
    presidentId: '${j['president_id']}',
    clubId: '${j['club_id']}',
    season: '${j['season']}',
    start: DateTime.tryParse('${j['start'] ?? ''}'),
    end: DateTime.tryParse('${j['end'] ?? ''}'),
  );

  bool get inOffice => end == null;
}

/// The coach responsible for one club in one fixture.
///
/// Deliberately not "whoever stood in the technical area". A touchline ban
/// leaves [coachId] on the head coach and sets [onTouchline] false, so the
/// assistant is not scored for a match they did not plan.
class CoachAssignment {
  final String id, matchId, clubId, coachId, spellId;
  final bool interim, onTouchline;
  const CoachAssignment({
    required this.id,
    required this.matchId,
    required this.clubId,
    required this.coachId,
    required this.spellId,
    this.interim = false,
    this.onTouchline = true,
  });

  String get templateId => AttributeCatalog.coachId;
  AttributeTemplate get template => AttributeCatalog.coach;

  /// Stable id derived from the fixture and the club, not the coach: if the
  /// responsible person is corrected later, saved reviews stay attached to
  /// the ninety minutes they were written about.
  static String idFor(String matchId, String clubId) => 'ca-$matchId-$clubId';
}

/// A per-match verdict on a coach. Same shape as a player [MatchReview]:
/// independent Genel Puan, optional attributes, optional note, affiliation
/// snapshotted at write time.
class CoachReview {
  final String id, userId, assignmentId, supporterClubId;
  final double genelPuan;
  final Map<String, double> attributes;
  final String? juriNotu;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool valid;
  final String? authorName;
  const CoachReview({
    required this.id,
    required this.userId,
    required this.assignmentId,
    required this.genelPuan,
    this.attributes = const {},
    this.juriNotu,
    required this.supporterClubId,
    required this.createdAt,
    this.editedAt,
    this.valid = true,
    this.authorName,
  });
  factory CoachReview.fromJson(Map<String, dynamic> j) => CoachReview(
    id: '${j['id']}',
    userId: '${j['userId']}',
    assignmentId: '${j['assignmentId']}',
    genelPuan: (j['genelPuan'] as num).toDouble(),
    attributes: {
      for (final e in (j['attributes'] as Map? ?? {}).entries)
        '${e.key}': (e.value as num).toDouble(),
    },
    juriNotu: j['juriNotu'] as String?,
    supporterClubId: '${j['supporterClubId']}',
    createdAt: DateTime.parse(j['createdAt'] as String),
    editedAt: j['editedAt'] == null
        ? null
        : DateTime.parse(j['editedAt'] as String),
    valid: j['valid'] != false,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'assignmentId': assignmentId,
    'genelPuan': genelPuan,
    'attributes': attributes,
    'juriNotu': juriNotu,
    'supporterClubId': supporterClubId,
    'createdAt': createdAt.toIso8601String(),
    'editedAt': editedAt?.toIso8601String(),
    'valid': valid,
  };
  bool get edited => editedAt != null;
  CoachReview copyWith({
    double? genelPuan,
    Map<String, double>? attributes,
    String? juriNotu,
    DateTime? editedAt,
    bool clearNote = false,
  }) => CoachReview(
    id: id,
    userId: userId,
    assignmentId: assignmentId,
    genelPuan: genelPuan ?? this.genelPuan,
    attributes: attributes ?? this.attributes,
    juriNotu: clearNote ? null : (juriNotu ?? this.juriNotu),
    supporterClubId: supporterClubId,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    valid: valid,
    authorName: authorName,
  );
}

/// One supporter's current assessment of a president's term.
///
/// Editable throughout the season: saving again replaces the previous
/// contribution rather than adding a second vote. The unique key is the
/// term, so two presidents in one season never share a rating.
class PresidentReview {
  final String id, userId, termId, supporterClubId;
  final double genelPuan;
  final Map<String, double> attributes;
  final String? juriNotu;
  final DateTime createdAt;
  final DateTime? editedAt;
  final bool valid;
  final String? authorName;
  const PresidentReview({
    required this.id,
    required this.userId,
    required this.termId,
    required this.genelPuan,
    this.attributes = const {},
    this.juriNotu,
    required this.supporterClubId,
    required this.createdAt,
    this.editedAt,
    this.valid = true,
    this.authorName,
  });
  factory PresidentReview.fromJson(Map<String, dynamic> j) => PresidentReview(
    id: '${j['id']}',
    userId: '${j['userId']}',
    termId: '${j['termId']}',
    genelPuan: (j['genelPuan'] as num).toDouble(),
    attributes: {
      for (final e in (j['attributes'] as Map? ?? {}).entries)
        '${e.key}': (e.value as num).toDouble(),
    },
    juriNotu: j['juriNotu'] as String?,
    supporterClubId: '${j['supporterClubId']}',
    createdAt: DateTime.parse(j['createdAt'] as String),
    editedAt: j['editedAt'] == null
        ? null
        : DateTime.parse(j['editedAt'] as String),
    valid: j['valid'] != false,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'termId': termId,
    'genelPuan': genelPuan,
    'attributes': attributes,
    'juriNotu': juriNotu,
    'supporterClubId': supporterClubId,
    'createdAt': createdAt.toIso8601String(),
    'editedAt': editedAt?.toIso8601String(),
    'valid': valid,
  };
  bool get edited => editedAt != null;
  PresidentReview copyWith({
    double? genelPuan,
    Map<String, double>? attributes,
    String? juriNotu,
    DateTime? editedAt,
    bool clearNote = false,
  }) => PresidentReview(
    id: id,
    userId: userId,
    termId: termId,
    genelPuan: genelPuan ?? this.genelPuan,
    attributes: attributes ?? this.attributes,
    juriNotu: clearNote ? null : (juriNotu ?? this.juriNotu),
    supporterClubId: supporterClubId,
    createdAt: createdAt,
    editedAt: editedAt ?? this.editedAt,
    valid: valid,
    authorName: authorName,
  );
}

/// Per-match override when the spell table is not the whole story: a
/// touchline ban, a wrongly dated sacking, a caretaker named for one fixture.
class CoachAssignmentOverride {
  final String matchId, clubId, coachId;
  final bool? onTouchline;
  final bool? interim;
  const CoachAssignmentOverride({
    required this.matchId,
    required this.clubId,
    required this.coachId,
    this.onTouchline,
    this.interim,
  });
  factory CoachAssignmentOverride.fromJson(Map<String, dynamic> j) =>
      CoachAssignmentOverride(
        matchId: '${j['matchId']}',
        clubId: '${j['clubId']}',
        coachId: '${j['coachId']}',
        onTouchline: j['onTouchline'] as bool?,
        interim: j['interim'] as bool?,
      );
}
