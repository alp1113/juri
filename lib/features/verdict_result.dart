import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/theme.dart';
import '../data/models.dart';
import '../data/thresholds.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'matches.dart';
import 'performance.dart';
import 'take.dart';
import 'sharing.dart';

void showVerdictResult(
  BuildContext context, {
  required String matchId,
  String? appearanceId,
}) {
  Navigator.of(context).pushReplacement(
    MaterialPageRoute(
      builder: (_) =>
          VerdictResultScreen(matchId: matchId, appearanceId: appearanceId),
    ),
  );
}

class VerdictResultScreen extends StatelessWidget {
  final String matchId;
  final String? appearanceId;
  const VerdictResultScreen({
    super.key,
    required this.matchId,
    this.appearanceId,
  });
  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context), repo = scope.repository;
    final match = repo.match(matchId);
    if (match == null) return const Scaffold(body: SizedBox.shrink());
    final appearance = appearanceId == null
        ? null
        : repo.appearance(appearanceId!);
    final player = appearance == null ? null : repo.player(appearance.playerId);
    final own = appearance == null
        ? scope.user.matchRatingFor(matchId)?.score
        : scope.user.reviewFor(appearance.id)?.genelPuan;
    final score = appearance == null
        ? repo.matchScores(matchId).genel
        : repo.appearanceScores(appearance).genel;
    final clubScore = appearance == null
        ? repo.matchScores(matchId).club(scope.user.clubId!)
        : repo.appearanceScores(appearance).club;
    final title =
        player?.name ??
        '${repo.club(match.homeClubId).shortName} – ${repo.club(match.awayClubId).shortName}';
    final remaining = (Thresholds.publish - score.count).clamp(
      0,
      Thresholds.publish,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Puanın kaydedildi')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Headline(title, size: 36),
          const SizedBox(height: 12),
          Text(
            '${formatMatchDateLong(match.kickoff)} · ${match.result}',
            style: const TextStyle(color: JuriTheme.muted),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 24,
            runSpacing: 20,
            children: [
              _score('Sen', own == null ? '—' : formatScore(own)),
              _score(
                'Tüm tribünler',
                score.published ? score.displayAverage : '—',
              ),
              _score(
                'Kulüp taraftarları',
                clubScore.published ? clubScore.displayAverage : '—',
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (score.published) ...[
            Text('${score.count} değerlendirme · ${populationCaption(score)}'),
            RatingDistribution(score: score),
          ] else
            Text(
              'Topluluk puanı için $remaining değerlendirme daha gerekiyor. Puanın kaydedildi; bağlantı varsa topluluğa gönderiliyor.',
              style: const TextStyle(height: 1.6, color: JuriTheme.muted),
            ),
          if (scope.remote?.failureKey != null)
            const Text(
              'Topluluk bağlantısı kurulamadı. Puanın bu cihazda güvende.',
              style: TextStyle(color: JuriTheme.gold),
            ),
          const SizedBox(height: 24),
          if (appearance != null)
            FilledButton(
              onPressed: () => openTakeComposer(context, appearance),
              child: const Text('Puanını bir sözle açıkla'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => showVerdictShare(
              context,
              title: title,
              subtitle:
                  '${formatMatchDateLong(match.kickoff)} · ${match.result}',
              path: appearance == null
                  ? '/match/$matchId'
                  : '/appearance/${appearance.id}',
              verdict:
                  '${own == null ? '—' : formatScore(own)} / 10 · Benim puanım',
              supporter: '${repo.club(scope.user.clubId!).name} tribünü',
            ),
            icon: const Icon(Icons.ios_share),
            label: const Text('Puanını paylaş'),
          ),
          if (appearance != null)
            TextButton(
              key: const Key('resultPerformance'),
              onPressed: () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => PerformanceScreen(appearance: appearance),
                ),
              ),
              child: const Text('Performansı incele veya puanını düzenle'),
            ),
          TextButton(
            onPressed: () => Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => MatchScreen(match: match)),
            ),
            child: const Text('Maça ve diğer puanlara dön'),
          ),
        ],
      ),
    );
  }

  Widget _score(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: JuriTheme.muted)),
      const SizedBox(height: 8),
      Headline(value, size: 52, color: JuriTheme.gold),
    ],
  );
}
