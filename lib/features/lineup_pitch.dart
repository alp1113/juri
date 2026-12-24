import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/match_models.dart';
import '../data/models.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';

/// A starting eleven where the source placed it, attacking up the screen.
///
/// One side at a time: twenty-two names do not fit across a phone. A starter
/// our player list does not know still takes their place, greyed out, because
/// a formation with a hole in it would be a wrong one.
class LineupPitch extends StatelessWidget {
  final Match match;
  final String clubId;

  /// Prefix of each player's key, so the two screens stay distinguishable.
  final String keyPrefix;
  final ValueChanged<PlayerAppearance> onTap;
  const LineupPitch({
    super.key,
    required this.match,
    required this.clubId,
    required this.keyPrefix,
    required this.onTap,
  });

  static const _height = 600.0, _markerHeight = 76.0;

  /// Depths the source uses for a keeper and for a lone striker.
  static const _keeper = 12, _striker = 90;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final appearances = {
      for (final a in repo.appearancesForMatch(match.id))
        if (a.clubId == clubId) a.playerId: a,
    };
    // The spots are fixed, so very large text would run players together.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: CustomPaint(
          painter: const _PitchPainter(),
          child: SizedBox(
            height: _height,
            child: LayoutBuilder(
              builder: (context, box) {
                final width = math.min(92.0, box.maxWidth * .225);
                return Stack(
                  children: [
                    for (final (spot, at) in _place(box.maxWidth, width))
                      Positioned(
                        left: at.dx,
                        top: at.dy,
                        width: width,
                        height: _markerHeight,
                        child: _marker(context, spot, appearances),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Every spot's top-left corner, from the keeper forward. The source puts a
  /// wing-back almost on top of a back three; whoever is further forward is
  /// moved up until both names can be read.
  List<(LineupSpot, Offset)> _place(double pitchWidth, double width) {
    final placed = <(LineupSpot, Offset)>[];
    final spots = match.lineupFor(clubId)..sort((a, b) => a.x.compareTo(b.x));
    for (final spot in spots) {
      final left = (spot.y / 100 * pitchWidth - width / 2).clamp(
        0.0,
        pitchWidth - width,
      );
      final depth = (_striker - spot.x) / (_striker - _keeper);
      var top = 18 + depth.clamp(0.0, 1.0) * (_height - _markerHeight - 30);
      for (final (other, at) in placed) {
        if (other.x < spot.x && (at.dx - left).abs() < width - 4) {
          top = math.min(top, at.dy - _markerHeight);
        }
      }
      placed.add((spot, Offset(left, top)));
    }
    return placed;
  }

  Widget _marker(
    BuildContext context,
    LineupSpot spot,
    Map<String, PlayerAppearance> appearances,
  ) {
    final appearance = appearances[spot.playerId];
    return _Marker(
      key: appearance == null ? null : Key('$keyPrefix-${appearance.id}'),
      match: match,
      spot: spot,
      appearance: appearance,
      onTap: appearance == null ? null : () => onTap(appearance),
    );
  }
}

class _Marker extends StatelessWidget {
  final Match match;
  final LineupSpot spot;
  final PlayerAppearance? appearance;
  final VoidCallback? onTap;
  const _Marker({
    super.key,
    required this.match,
    required this.spot,
    required this.appearance,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final a = appearance;
    final score = a == null ? null : shownScore(scope, a);
    final id = spot.playerId;
    final goals = id == null ? 0 : match.goalsFor(id);
    final events = id == null ? const <MatchEvent>[] : match.eventsFor(id);
    final yellow = events.any((e) => e.isYellow);
    final red = events.any((e) => e.isRed);
    return Semantics(
      label: [
        if (spot.shirt != null) '${spot.shirt}',
        spot.name,
        if (goals > 0) '$goals ${Tr.t('goal')}',
        if (yellow) Tr.t('yellow'),
        if (red) Tr.t('red'),
        if (spot.subbedOff) Tr.t('subbedOff'),
        if (score != null) '${Tr.t('genelPuan')} ${formatScore(score)}',
      ].join(', '),
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: a == null
                        ? const Color(0xFF7C837A)
                        : JuriTheme.clubColor(a.clubId),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Text(
                    '${spot.shirt ?? ''}',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: JuriTheme.background,
                    ),
                  ),
                ),
                if (score != null)
                  Positioned(
                    left: 28,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: JuriTheme.background,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        formatScore(score),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: JuriTheme.gold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              spot.shortName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.3,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                shadows: [Shadow(blurRadius: 3, color: Colors.black87)],
              ),
            ),
            // Shrinks rather than spills when one player did everything.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    for (var i = 0; i < goals; i++)
                      const Icon(
                        Icons.sports_soccer,
                        size: 14,
                        color: Colors.white,
                      ),
                    if (yellow) const _Card(Color(0xFFE7D56E)),
                    if (red) const _Card(Color(0xFFD05A4E)),
                    if (spot.subbedOff)
                      const Icon(
                        Icons.arrow_downward,
                        size: 15,
                        color: Color(0xFFFF6B5E),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Color color;
  const _Card(this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 13,
    margin: const EdgeInsets.symmetric(horizontal: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(2),
    ),
  );
}

/// The community's number once it is published, the reader's own until then.
double? shownScore(AppScope scope, PlayerAppearance appearance) {
  final genel = scope.repository.appearanceScores(appearance).genel;
  return genel.published
      ? genel.mean
      : scope.user.reviewFor(appearance.id)?.genelPuan;
}

class _PitchPainter extends CustomPainter {
  const _PitchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF35593B),
    );
    final line = Paint()
      ..color = Colors.white.withValues(alpha: .28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final field = (Offset.zero & size).deflate(10);
    final centre = field.center;
    canvas.drawRect(field, line);
    canvas.drawLine(field.centerLeft, field.centerRight, line);
    canvas.drawCircle(centre, field.width * .15, line);
    for (final top in [true, false]) {
      for (final (w, h) in [(.6, .15), (.28, .055)]) {
        final depth = field.height * h;
        canvas.drawRect(
          Rect.fromLTWH(
            centre.dx - field.width * w / 2,
            top ? field.top : field.bottom - depth,
            field.width * w,
            depth,
          ),
          line,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PitchPainter oldDelegate) => false;
}

class TeamSwitch extends StatelessWidget {
  final Club home, away;
  final String selected;
  final ValueChanged<String> onSelect;
  const TeamSwitch({
    super.key,
    required this.home,
    required this.away,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: _tab(context, home)),
      const SizedBox(width: 10),
      Expanded(child: _tab(context, away)),
    ],
  );

  Widget _tab(BuildContext context, Club club) {
    final active = club.id == selected;
    final accent = JuriTheme.clubColor(club.id);
    return Semantics(
      button: true,
      selected: active,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(club.id),
        child: AnimatedContainer(
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 180,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: active
                ? accent.withValues(alpha: .13)
                : JuriTheme.surface.withValues(alpha: .6),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? accent : JuriTheme.line.withValues(alpha: .7),
            ),
          ),
          child: Row(
            children: [
              // The tap here picks a side; the badge must not navigate away.
              ClubBadge(club, size: 26, linked: false),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  club.shortName.isEmpty ? club.name : club.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: active ? JuriTheme.ink : JuriTheme.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
