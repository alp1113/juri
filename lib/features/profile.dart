import 'auth.dart';
import 'activity.dart';
import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../core/config.dart';
import '../data/accounts.dart';
import '../data/thresholds.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../shared/widgets.dart';
import 'legal.dart';
import 'rating.dart';
import 'supporter.dart';

class ProfileScreen extends StatelessWidget {
  final VoidCallback onExplore;
  const ProfileScreen({super.key, required this.onExplore});

  Future<void> _changeClub(BuildContext context) async {
    final scope = AppScope.of(context);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    Tr.t('changeClub'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    Tr.t('changeClubBody'),
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: JuriTheme.muted,
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in scope.repository.clubs)
                    ListTile(
                      leading: ClubBadge(c, size: 30, linked: false),
                      title: Text(c.name),
                      trailing: c.id == scope.user.clubId
                          ? const Icon(Icons.check, color: JuriTheme.gold)
                          : null,
                      onTap: () => Navigator.pop(context, c.id),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    try {
      final app = AppScope.of(context);
      // A rating is accepted under the club its author supports right now, so
      // anything still waiting has to go up before that changes.
      if ((app.remote?.failedCount ?? 0) > 0 && !await app.retryUploads()) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(Tr.t('uploadsBeforeClub'))));
        }
        return;
      }
      if (app.accounts?.signedIn == true) {
        await app.accounts!.chooseClub(chosen);
      }
      await app.user.changeClub(chosen);
    } catch (_) {
      if (context.mounted) showSaveError(context);
    }
  }

  Future<void> _clearData(BuildContext context) async {
    final scope = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Tr.t('clearData')),
        content: Text(Tr.t('clearDataBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(Tr.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(Tr.t('clearDataConfirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await scope.user.clearAll();
    } catch (_) {
      if (context.mounted) showSaveError(context);
    }
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Tr.t('deleteAccount')),
        content: Text(Tr.t('deleteAccountBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(Tr.t('cancel')),
          ),
          TextButton(
            key: const Key('deleteAccountConfirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(Tr.t('deleteAccountConfirm')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Held now: once the account is gone the scope belongs to the guest.
    final user = scope.user;
    try {
      await scope.accounts!.deleteAccount();
      await user.clearAll();
    } on AccountFailure catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(Tr.t(e.messageKey))));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(Tr.t('saveError'))));
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final scope = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(Tr.t('signOutConfirm')),
        content: Text(Tr.t('signOutBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(Tr.t('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(Tr.t('signOut')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await scope.accounts?.signOut();
    } catch (_) {
      if (context.mounted) showSaveError(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final legacy = scope.user.legacyRatings;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Eyebrow(
                        scope.accounts?.signedIn == true
                            ? 'TARAFTAR PROFİLİ'
                            : 'SENİN FUTBOLUN',
                        color: JuriTheme.gold,
                      ),
                    ),
                    // The way to somebody else's record. A profile people can
                    // read is only half the feature if the only route to one
                    // is stumbling across a take its author happened to write.
                    if (scope.profiles != null)
                      IconButton(
                        key: const Key('openDirectory'),
                        tooltip: Tr.t('supporterDirectory'),
                        onPressed: () =>
                            openPage(context, const SupporterDirectoryScreen()),
                        icon: const Icon(Icons.people_outline, size: 22),
                      ),
                  ],
                ),
                if (scope.accounts != null && !scope.accounts!.signedIn)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: FilledButton(
                      onPressed: () => ensureContributor(context),
                      child: const Text('Giriş yap veya hesap oluştur'),
                    ),
                  ),
                const SizedBox(height: 14),
                Headline(Tr.t('profileTitle'), size: 32),
                const SizedBox(height: 16),
                // The reader's own profile renders through exactly the widget
                // a visitor sees, so the two can never drift apart.
                SupporterProfileBody(
                  activity: localActivity(context),
                  footer: _footer(context),
                ),
                if (scope.community?.moderator == true)
                  ListTile(
                    leading: const Icon(Icons.flag_outlined),
                    title: const Text('Moderasyon'),
                    onTap: () => openPage(context, const ModerationScreen()),
                  ),
                if (scope.user.reviewHistory.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Center(
                      child: FilledButton(
                        onPressed: onExplore,
                        child: Text(Tr.t('explorePlayers')),
                      ),
                    ),
                  ),
                if (legacy.isNotEmpty) ...[
                  SectionHeading(Tr.t('legacyTitle')),
                  Text(
                    Tr.t('legacyBody'),
                    style: const TextStyle(
                      color: JuriTheme.muted,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final item in legacy)
                    if (scope.repository.player(item.playerId) != null)
                      PlayerRow(
                        player: scope.repository.player(item.playerId)!,
                        club: scope.repository.club(
                          scope.repository.player(item.playerId)!.clubId,
                        ),
                        score: item.score,
                        subtitle: Tr.t('legacyBody'),
                        onTap: () => openAppearancePicker(
                          context,
                          scope.repository.player(item.playerId)!,
                        ),
                      ),
                  TextButton(
                    onPressed: onExplore,
                    child: Text(Tr.t('legacyCta')),
                  ),
                ],
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Settings and provenance. Only the owner of a profile sees any of this,
  /// which is why it rides as the body's footer rather than inside it.
  Widget _footer(BuildContext context) {
    final scope = AppScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                Tr.t('identityLocked'),
                style: const TextStyle(color: JuriTheme.muted, fontSize: 11),
              ),
            ),
            TextButton(
              key: const Key('changeClub'),
              onPressed: () => _changeClub(context),
              child: Text(
                Tr.t('changeClub'),
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
        const Divider(),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(Tr.t('haptics'), style: const TextStyle(fontSize: 13)),
          value: scope.user.haptics,
          onChanged: (v) async {
            try {
              await scope.user.setHaptics(v);
            } catch (_) {
              if (context.mounted) showSaveError(context);
            }
          },
        ),
        if (scope.accounts?.signedIn == true) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('signOut'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 52),
              side: const BorderSide(color: JuriTheme.line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => _signOut(context),
            child: Text(Tr.t('signOut')),
          ),
          TextButton(
            key: const Key('deleteAccount'),
            onPressed: () => _deleteAccount(context),
            child: Text(
              Tr.t('deleteAccount'),
              style: const TextStyle(color: JuriTheme.muted, fontSize: 12),
            ),
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('clearData'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(double.infinity, 52),
            side: const BorderSide(color: JuriTheme.line),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: () => _clearData(context),
          child: Text(Tr.t('clearData')),
        ),
        TextButton(
          key: const Key('legal'),
          onPressed: () => openPage(context, const LegalScreen()),
          child: Text(Tr.t('legal'), style: const TextStyle(fontSize: 12)),
        ),
        const SizedBox(height: 10),
        Text(
          '${Tr.t('dataSource')} · ${scope.repository.meta.season}',
          style: const TextStyle(color: JuriTheme.muted, fontSize: 11),
        ),
        if (scope.repository.matchMeta.provider.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${Tr.t('sourceLine')}: ${scope.repository.matchMeta.provider} · '
            '${scope.repository.matchMeta.matchCount} ${Tr.t('seasonMatches').toLowerCase()}',
            style: const TextStyle(color: JuriTheme.muted, fontSize: 11),
          ),
        ],
        const SizedBox(height: 8),
        Text(
          Tr.t('offline'),
          style: const TextStyle(color: JuriTheme.muted, fontSize: 11),
        ),
        if (Thresholds.pilot) ...[
          const SizedBox(height: 8),
          Text(
            Tr.fill('pilotThresholds', {
              'n': '${Thresholds.publish}',
              'prod': '5',
            }),
            style: const TextStyle(
              color: JuriTheme.gold,
              fontSize: 11,
              height: 1.45,
            ),
          ),
        ],
        if (scope.repository.hasDemoContent) ...[
          const SizedBox(height: 8),
          Text(
            Tr.t('demoNote'),
            style: const TextStyle(color: JuriTheme.muted, fontSize: 11),
          ),
        ],
        const SizedBox(height: 22),
        Eyebrow(
          Backend.buildStamp.isEmpty
              ? 'JÜRİ · 0.1.0'
              : 'JÜRİ · 0.1.0 · ${Backend.buildStamp}',
        ),
      ],
    );
  }
}
