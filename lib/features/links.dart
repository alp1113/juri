import 'package:flutter/material.dart';
import '../app/scope.dart';
import '../shared/widgets.dart';
import 'matches.dart';
import 'performance.dart';

String? communityPath(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  final candidate = uri.fragment.startsWith('/')
      ? uri.fragment
      : uri.scheme == 'juri'
      ? '/${uri.host}${uri.path}'
      : uri.path;
  final parts = Uri.tryParse(candidate)?.pathSegments ?? [];
  if (parts.length != 2 ||
      !['match', 'appearance'].contains(parts.first) ||
      parts.last.isEmpty) {
    return null;
  }
  return '/${parts.first}/${Uri.encodeComponent(parts.last)}';
}

class SharedDestination extends StatelessWidget {
  final String path;
  const SharedDestination({super.key, required this.path});
  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final parts = Uri.parse(path).pathSegments;
    if (parts.first == 'match') {
      final match = repo.match(parts.last);
      if (match != null) return MatchScreen(match: match);
    } else {
      final appearance = repo.appearance(parts.last);
      if (appearance != null) return PerformanceScreen(appearance: appearance);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Paylaşılan bağlantı')),
      body: const EmptyView(
        title: 'Bu içerik bulunamadı',
        body: 'Uygulamanı güncelleyip tekrar dene.',
      ),
    );
  }
}
