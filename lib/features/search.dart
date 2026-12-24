import 'dart:async';
import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/accounts.dart';
import '../data/models.dart';
import '../data/match_models.dart';
import '../data/staff_models.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'clubs.dart';
import 'coaches.dart';
import 'matches.dart';
import 'players.dart';
import 'presidents.dart';
import 'supporter.dart';

/// How long a profile query waits for the next keystroke. Local football
/// search is instant; usernames live on the server and should not fire a
/// request per letter.
const searchDebounce = Duration(milliseconds: 280);

/// Which slice of the directory the reader is looking at.
///
/// Instagram keeps one bar and lets the tabs change what it means. The same
/// shape lives here: one field, six slices of the directory to find through it.
enum SearchKind { all, profiles, players, staff, matches, clubs }

List<Player> searchPlayers(
  FootballRepository repo,
  String query, {
  int limit = 40,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return repo.search(q).take(limit).toList();
}

List<Coach> searchCoaches(
  FootballRepository repo,
  String query, {
  int limit = 40,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return repo.searchCoaches(q).take(limit).toList();
}

List<President> searchPresidents(
  FootballRepository repo,
  String query, {
  int limit = 40,
}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return repo.searchPresidents(q).take(limit).toList();
}

List<Club> searchClubs(
  FootballRepository repo,
  String query, {
  int limit = 18,
}) {
  final q = normalizeSearch(query.trim());
  if (q.isEmpty) return const [];
  return [
    for (final club in repo.clubs)
      if (normalizeSearch(
        '${club.name} ${club.shortName} ${club.city}',
      ).contains(q))
        club,
  ].take(limit).toList();
}

List<Match> searchMatches(
  FootballRepository repo,
  String query, {
  int limit = 40,
}) {
  final q = normalizeSearch(query.trim());
  if (q.isEmpty) return const [];
  final out = [
    for (final match in repo.matches)
      if (_matchHaystack(repo, match).contains(q)) match,
  ];
  out.sort((a, b) => b.kickoff.compareTo(a.kickoff));
  return out.take(limit).toList();
}

String _matchHaystack(FootballRepository repo, Match match) {
  final home = repo.club(match.homeClubId);
  final away = repo.club(match.awayClubId);
  return normalizeSearch(
    '${home.name} ${home.shortName} ${away.name} ${away.shortName}',
  );
}

/// Instagram-style lookup sitting on top of Sözler.
///
/// The bar is always there. Focusing it hides the posts and brings up the
/// tabs; cancelling puts the words back. Local football answers on the same
/// frame; usernames wait for the debounce.
class ExploreSearch extends StatefulWidget {
  final Widget idle;
  const ExploreSearch({super.key, required this.idle});
  @override
  State<ExploreSearch> createState() => _ExploreSearchState();
}

class _ExploreSearchState extends State<ExploreSearch> {
  final _field = TextEditingController();
  final _focus = FocusNode();
  SearchKind kind = SearchKind.all;
  bool searching = false;
  List<SupporterProfile> profiles = const [];
  bool profilesLoading = false;
  String? profileError;
  Timer? _debounce;
  int _profileGen = 0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _field.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus && !searching) setState(() => searching = true);
  }

  String get query => _field.text;

  void _onQuery(String value) {
    setState(() {});
    _debounce?.cancel();
    if (kind == SearchKind.profiles || kind == SearchKind.all) {
      _debounce = Timer(searchDebounce, _loadProfiles);
    }
  }

  void _cancel() {
    _debounce?.cancel();
    _focus.unfocus();
    _field.clear();
    setState(() {
      searching = false;
      kind = SearchKind.all;
      profiles = const [];
      profilesLoading = false;
      profileError = null;
    });
  }

  void _choose(SearchKind next) {
    AppScope.of(context).tick();
    setState(() => kind = next);
    if (next == SearchKind.profiles || next == SearchKind.all) {
      _loadProfiles();
    }
  }

  Future<void> _loadProfiles() async {
    final gen = ++_profileGen;
    final directory = AppScope.of(context).profiles;
    final term = query.trim();
    if (term.isEmpty) {
      if (mounted && gen == _profileGen) {
        setState(() {
          profiles = const [];
          profilesLoading = false;
          profileError = directory == null ? 'profileLocalOnly' : null;
        });
      }
      return;
    }
    if (directory == null) {
      if (mounted && gen == _profileGen) {
        setState(() {
          profiles = const [];
          profilesLoading = false;
          profileError = 'profileLocalOnly';
        });
      }
      return;
    }
    setState(() {
      profilesLoading = true;
      profileError = null;
    });
    try {
      final found = await directory.search(term);
      if (!mounted || gen != _profileGen) return;
      setState(() {
        profiles = found;
        profilesLoading = false;
      });
    } on AccountFailure catch (e) {
      if (!mounted || gen != _profileGen) return;
      setState(() {
        profileError = e.messageKey;
        profilesLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final q = query.trim();
    final players = searchPlayers(repo, q);
    final coaches = searchCoaches(repo, q);
    final presidents = searchPresidents(repo, q);
    final clubs = searchClubs(repo, q);
    final matches = searchMatches(repo, q);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: _bar(),
        ),
        if (searching) ...[
          _tabs(),
          Container(height: 1, color: JuriTheme.line),
          Expanded(
            child: _results(
              players: players,
              coaches: coaches,
              presidents: presidents,
              clubs: clubs,
              matches: matches,
            ),
          ),
        ] else
          Expanded(child: widget.idle),
      ],
    );
  }

  Widget _bar() {
    final cancel = searching
        ? TextButton(
            key: const Key('searchCancel'),
            onPressed: () {
              AppScope.of(context).tick();
              _cancel();
            },
            child: Text(
              Tr.t('searchCancel'),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: JuriTheme.ink,
              ),
            ),
          )
        : null;
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('postsSearch'),
            controller: _field,
            focusNode: _focus,
            onChanged: _onQuery,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: Tr.t('searchHint'),
              hintStyle: const TextStyle(color: JuriTheme.muted, fontSize: 14),
              prefixIcon: const Icon(
                Icons.search,
                size: 20,
                color: JuriTheme.muted,
              ),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('searchClear'),
                      tooltip: Tr.t('searchCancel'),
                      onPressed: () {
                        _field.clear();
                        _onQuery('');
                        _loadProfiles();
                      },
                      icon: const Icon(Icons.close, size: 18),
                    ),
              filled: true,
              fillColor: JuriTheme.elevated,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        if (cancel != null) ...[const SizedBox(width: 4), cancel],
      ],
    );
  }

  Widget _tabs() {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return SizedBox(
      height: 42 * scale,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final option in SearchKind.values)
              _tab(option, switch (option) {
                SearchKind.all => Tr.t('searchAll'),
                SearchKind.profiles => Tr.t('searchProfiles'),
                SearchKind.players => Tr.t('searchPlayers'),
                SearchKind.staff => Tr.t('searchStaff'),
                SearchKind.matches => Tr.t('searchMatches'),
                SearchKind.clubs => Tr.t('searchClubs'),
              }),
          ],
        ),
      ),
    );
  }

  Widget _tab(SearchKind option, String label) {
    final selected = kind == option;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        key: Key('searchKind-${option.name}'),
        onTap: () => _choose(option),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? JuriTheme.gold : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? JuriTheme.ink : JuriTheme.muted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _results({
    required List<Player> players,
    required List<Coach> coaches,
    required List<President> presidents,
    required List<Club> clubs,
    required List<Match> matches,
  }) {
    final q = query.trim();
    if (q.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 32),
        children: [
          EmptyView(title: Tr.t('searchEmpty'), body: Tr.t('searchEmptyBody')),
        ],
      );
    }

    final repo = AppScope.of(context).repository;
    final showProfiles = kind == SearchKind.all || kind == SearchKind.profiles;
    final showPlayers = kind == SearchKind.all || kind == SearchKind.players;
    final showCoaches = kind == SearchKind.all || kind == SearchKind.staff;
    final showPresidents = kind == SearchKind.all || kind == SearchKind.staff;
    final showMatches = kind == SearchKind.all || kind == SearchKind.matches;
    final showClubs = kind == SearchKind.all || kind == SearchKind.clubs;
    final preview = kind == SearchKind.all;
    final profileSlice = preview ? profiles.take(4).toList() : profiles;
    final playerSlice = preview ? players.take(4).toList() : players;
    final coachSlice = preview ? coaches.take(4).toList() : coaches;
    final presidentSlice = preview ? presidents.take(4).toList() : presidents;
    final matchSlice = preview ? matches.take(4).toList() : matches;
    final clubSlice = preview ? clubs.take(4).toList() : clubs;

    final empty =
        (!showProfiles ||
            (profileSlice.isEmpty &&
                !profilesLoading &&
                profileError == null)) &&
        (!showPlayers || playerSlice.isEmpty) &&
        (!showCoaches || coachSlice.isEmpty) &&
        (!showPresidents || presidentSlice.isEmpty) &&
        (!showMatches || matchSlice.isEmpty) &&
        (!showClubs || clubSlice.isEmpty) &&
        !(showProfiles && (profilesLoading || profileError != null));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (showProfiles) ...[
          if (kind == SearchKind.all &&
              (profileSlice.isNotEmpty ||
                  profilesLoading ||
                  profileError != null))
            _section(
              Tr.t('searchProfiles'),
              onSeeAll: profiles.length > 4
                  ? () => _choose(SearchKind.profiles)
                  : null,
            ),
          if (profileError != null && profileSlice.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
              child: Text(
                Tr.t(profileError!),
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: JuriTheme.gold,
                ),
              ),
            ),
          if (profilesLoading && profileSlice.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: JuriTheme.gold,
                  ),
                ),
              ),
            ),
          for (final profile in profileSlice)
            _ProfileRow(
              key: Key('search-profile-${profile.id}'),
              profile: profile,
            ),
        ],
        if (showPlayers && playerSlice.isNotEmpty) ...[
          if (kind == SearchKind.all)
            _section(
              Tr.t('searchPlayers'),
              onSeeAll: players.length > 4
                  ? () => _choose(SearchKind.players)
                  : null,
            ),
          for (final player in playerSlice)
            PlayerRow(
              key: Key('search-player-${player.id}'),
              player: player,
              club: repo.club(player.clubId),
              onTap: () => openPlayer(context, player),
            ),
        ],
        if (showCoaches && coachSlice.isNotEmpty) ...[
          if (kind == SearchKind.all)
            _section(
              Tr.t('searchCoaches'),
              onSeeAll: coaches.length > 4
                  ? () => _choose(SearchKind.staff)
                  : null,
            ),
          for (final coach in coachSlice)
            _StaffRow(
              key: Key('search-coach-${coach.id}'),
              name: coach.name,
              kind: Tr.t('searchKindCoach'),
              club: repo.club(
                repo.assignmentsForCoach(coach.id).firstOrNull?.clubId ?? '',
              ),
              leading: Hero(
                tag: 'coach-${coach.id}',
                child: Portrait.coach(
                  coach,
                  clubId:
                      repo.assignmentsForCoach(coach.id).firstOrNull?.clubId ??
                      '',
                  width: 52,
                  height: 60,
                ),
              ),
              onTap: () => openCoach(context, coach),
            ),
        ],
        if (showPresidents && presidentSlice.isNotEmpty) ...[
          if (kind == SearchKind.all)
            _section(
              Tr.t('searchPresidents'),
              onSeeAll: presidents.length > 4
                  ? () => _choose(SearchKind.staff)
                  : null,
            ),
          for (final president in presidentSlice)
            _StaffRow(
              key: Key('search-president-${president.id}'),
              name: president.name,
              kind: Tr.t('searchKindPresident'),
              club: repo.club(
                repo.termsForPresident(president.id).firstOrNull?.clubId ?? '',
              ),
              leading: Hero(
                tag: 'president-${president.id}',
                child: Portrait.president(
                  president,
                  clubId:
                      repo
                          .termsForPresident(president.id)
                          .firstOrNull
                          ?.clubId ??
                      '',
                  width: 52,
                  height: 60,
                ),
              ),
              onTap: () => openPresident(context, president),
            ),
        ],
        if (showMatches && matchSlice.isNotEmpty) ...[
          if (kind == SearchKind.all)
            _section(
              Tr.t('searchMatches'),
              onSeeAll: matches.length > 4
                  ? () => _choose(SearchKind.matches)
                  : null,
            ),
          for (final match in matchSlice)
            _MatchRow(key: Key('search-match-${match.id}'), match: match),
        ],
        if (showClubs && clubSlice.isNotEmpty) ...[
          if (kind == SearchKind.all)
            _section(
              Tr.t('searchClubs'),
              onSeeAll: clubs.length > 4
                  ? () => _choose(SearchKind.clubs)
                  : null,
            ),
          for (final club in clubSlice)
            _ClubRow(key: Key('search-club-${club.id}'), club: club),
        ],
        if (empty)
          EmptyView(
            title: kind == SearchKind.profiles
                ? Tr.t('noSupporters')
                : Tr.t('noResults'),
            body: kind == SearchKind.profiles
                ? Tr.t('noSupportersBody')
                : Tr.t('noResultsBody'),
          ),
      ],
    );
  }

  Widget _section(String title, {VoidCallback? onSeeAll}) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: -.2,
            ),
          ),
        ),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            child: Text(Tr.t('seeAll'), style: const TextStyle(fontSize: 11)),
          ),
      ],
    ),
  );
}

class _StaffRow extends StatelessWidget {
  final String name, kind;
  final Club club;
  final Widget leading;
  final VoidCallback onTap;
  const _StaffRow({
    super.key,
    required this.name,
    required this.kind,
    required this.club,
    required this.leading,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: leading),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  club.isUnknown ? kind : '$kind · ${club.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: JuriTheme.muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: JuriTheme.muted, size: 18),
        ],
      ),
    ),
  );
}

class _ProfileRow extends StatelessWidget {
  final SupporterProfile profile;
  const _ProfileRow({super.key, required this.profile});
  @override
  Widget build(BuildContext context) {
    final club = AppScope.of(context).repository.club(profile.clubId ?? '');
    return Pressable(
      onTap: () => openSupporter(
        context,
        userId: profile.id,
        username: profile.username,
        clubId: profile.clubId,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            ClubBadge(club, size: 44, linked: false),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    club.isUnknown
                        ? Tr.t('searchKindProfile')
                        : '${Tr.t('searchKindProfile')} · ${club.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: JuriTheme.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: JuriTheme.muted, size: 18),
          ],
        ),
      ),
    );
  }
}

class _MatchRow extends StatelessWidget {
  final Match match;
  const _MatchRow({super.key, required this.match});
  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final home = repo.club(match.homeClubId);
    final away = repo.club(match.awayClubId);
    return Pressable(
      onTap: () => openMatch(context, match),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ClubBadge(home, size: 28, linked: false),
                  Positioned(
                    left: 18,
                    child: ClubBadge(away, size: 28, linked: false),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${home.shortName.isEmpty ? home.name : home.shortName} '
                    '${match.result} '
                    '${away.shortName.isEmpty ? away.name : away.shortName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${Tr.t('searchKindMatch')} · ${formatMatchDate(match.kickoff)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: JuriTheme.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: JuriTheme.muted, size: 18),
          ],
        ),
      ),
    );
  }
}

class _ClubRow extends StatelessWidget {
  final Club club;
  const _ClubRow({super.key, required this.club});
  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => openClub(context, club),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          ClubBadge(club, size: 44, linked: false),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  club.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  club.city.isEmpty
                      ? Tr.t('searchKindClub')
                      : '${Tr.t('searchKindClub')} · ${club.city}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: JuriTheme.muted),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: JuriTheme.muted, size: 18),
        ],
      ),
    ),
  );
}
