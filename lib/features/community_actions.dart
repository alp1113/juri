import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../shared/widgets.dart';
import 'auth.dart';

Future<void> reportContent(BuildContext context, String id, String kind) async {
  if (!await ensureContributor(context) || !context.mounted) return;
  final reason = await showModalBottomSheet<String>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Neden bildiriyorsun?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
          ),
          for (final reason in [
            'Hakaret veya taciz',
            'Nefret söylemi veya tehdit',
            'Spam veya yanıltıcı içerik',
            'Kişisel bilgilerin paylaşılması',
          ])
            ListTile(
              title: Text(reason),
              onTap: () => Navigator.pop(sheet, reason),
            ),
        ],
      ),
    ),
  );
  if (reason == null || !context.mounted) return;
  try {
    await AppScope.of(context).community!.report(id, kind, reason);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Raporun inceleme kuyruğuna alındı.')),
      );
    }
  } catch (_) {
    if (context.mounted) showSaveError(context);
  }
}
