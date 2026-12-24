/// Local asset path for a bundled portrait. Empty stays empty — the UI
/// draws initials rather than inventing a face.
String? bundledPhoto(Map<String, dynamic> j) {
  final asset = j['photo_asset'] as String?;
  if (asset != null && asset.isNotEmpty) return asset;
  final file = j['photo_file'] as String?;
  if (file == null || file.isEmpty) return null;
  return file.startsWith('data/') ? file : 'data/$file';
}

String normalizeSearch(String value) {
  const replacements = {
    'İ': 'i',
    'I': 'i',
    'ı': 'i',
    'ş': 's',
    'ğ': 'g',
    'ü': 'u',
    'ö': 'o',
    'ç': 'c',
  };
  var result = value.replaceAll('İ', 'i').replaceAll('I', 'i').toLowerCase();
  replacements.forEach((from, to) => result = result.replaceAll(from, to));
  return result;
}

String formatValue(num? value) {
  if (value == null) return '—';
  String compact(num number) => number == number.roundToDouble()
      ? number.toInt().toString()
      : number.toStringAsFixed(1);
  if (value >= 1000000) return '€${compact(value / 1000000)}M';
  if (value >= 1000) return '€${compact(value / 1000)}K';
  return '€${value.toInt()}';
}

String formatScore(num value, {int decimals = 1}) =>
    value.toStringAsFixed(decimals).replaceAll('.', ',');

double snapHalf(num value) => (value * 2).round() / 2;

class Club {
  final String id, name, shortName, city;
  const Club({
    required this.id,
    required this.name,
    required this.shortName,
    required this.city,
  });

  /// Stand-in for an identifier the football dataset does not carry, so a
  /// stale reference degrades to a labelled placeholder instead of a crash.
  factory Club.unknown(String id) =>
      Club(id: id, name: 'Bilinmeyen kulüp', shortName: '—', city: '');
  bool get isUnknown => city.isEmpty && shortName == '—';
  factory Club.fromJson(Map<String, dynamic> j) => Club(
    id: '${j['id']}',
    name: j['display_name'],
    shortName: j['short_name'] ?? '',
    city: j['city'] ?? '',
  );
  String get badge => 'assets/clubs/$id.png';
}

class Player {
  final String id, clubId, name;
  final String? officialName, position, positionGroup, nationality, photo;
  final DateTime? birthDate;
  final num? marketValue;
  const Player({
    required this.id,
    required this.clubId,
    required this.name,
    this.officialName,
    this.position,
    this.positionGroup,
    this.nationality,
    this.photo,
    this.birthDate,
    this.marketValue,
  });
  factory Player.fromJson(Map<String, dynamic> j) => Player(
    id: '${j['id']}',
    clubId: '${j['club_id']}',
    name: j['display_name'],
    officialName: j['official_name'] ?? j['name'],
    position: j['position'],
    positionGroup: j['position_group'],
    nationality: j['nationality'],
    photo: bundledPhoto(j),
    birthDate: DateTime.tryParse(j['birth_date'] ?? ''),
    marketValue: j['market_value_eur'],
  );
  int? ageAt(DateTime now) {
    final birth = birthDate;
    if (birth == null) return null;
    return now.year -
        birth.year -
        ((now.month < birth.month ||
                (now.month == birth.month && now.day < birth.day))
            ? 1
            : 0);
  }

  String get initials => name
      .split(' ')
      .where((s) => s.isNotEmpty)
      .take(2)
      .map((s) => s[0])
      .join();
}

class Standing {
  final String clubId;
  final int rank, played, won, drawn, lost, points;
  Standing.fromJson(Map<String, dynamic> j)
    : clubId = '${j['club_id']}',
      rank = j['rank'],
      played = j['played'],
      won = j['won'],
      drawn = j['drawn'],
      lost = j['lost'],
      points = j['points'];
}

class Stadium {
  final String clubId, name;
  final int? capacity;
  final String? pitch;
  final bool hasPhoto;
  Stadium.fromJson(Map<String, dynamic> j)
    : clubId = '${j['club_id']}',
      name = j['name'],
      capacity = j['capacity'],
      pitch = j['pitch_size'],
      hasPhoto = (j['photos'] as List? ?? []).isNotEmpty;
  String get photo => 'assets/stadiums/$clubId.jpg';
}

class CareerEntry {
  final String playerId, team;
  final DateTime? date;
  CareerEntry.fromJson(Map<String, dynamic> j)
    : playerId = '${j['player_id']}',
      team = j['team'] ?? '',
      date = DateTime.tryParse(j['contract_start'] ?? j['license_date'] ?? '');
}

/// Provenance for the fixture file, including the lineup entries the scraper
/// could not map onto a player record. Surfaced in the UI so a short squad
/// list reads as a known source gap rather than an app bug.
class MatchSourceMeta {
  final String provider, competition, season;
  final int matchCount, unmappedPlayers;
  final DateTime? scrapedAt;
  const MatchSourceMeta({
    this.provider = '',
    this.competition = '',
    this.season = '',
    this.matchCount = 0,
    this.unmappedPlayers = 0,
    this.scrapedAt,
  });
  factory MatchSourceMeta.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const MatchSourceMeta();
    return MatchSourceMeta(
      provider: j['source'] ?? j['provider'] ?? '',
      competition: j['competition'] ?? '',
      season: j['season'] ?? '',
      matchCount: j['match_count'] ?? 0,
      unmappedPlayers: (j['unmapped_players'] as List?)?.length ?? 0,
      scrapedAt: DateTime.tryParse(j['scraped_at'] ?? ''),
    );
  }
  bool get hasGaps => unmappedPlayers > 0;
}

class LeagueMeta {
  final String name, season;
  final DateTime? updated;
  LeagueMeta.fromJson(Map<String, dynamic> j)
    : name = j['league'],
      season = j['season'],
      updated = DateTime.tryParse(j['scraped_at'] ?? '');
}
