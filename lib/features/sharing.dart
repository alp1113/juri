import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../core/theme.dart';
import '../shared/widgets.dart';

String verdictLink(String path) {
  const configured = String.fromEnvironment('PUBLIC_APP_URL');
  if (configured.isNotEmpty) {
    return '${configured.replaceFirst(RegExp(r'/+$'), '')}/#$path';
  }
  if (kIsWeb) return Uri.base.replace(fragment: path, query: '').toString();
  return 'https://alp1113.github.io/juri/#$path';
}

void showVerdictShare(
  BuildContext context, {
  required String title,
  required String subtitle,
  required String path,
  required String verdict,
  String? body,
  String? supporter,
}) => openPage(
  context,
  VerdictShareScreen(
    title: title,
    subtitle: subtitle,
    path: path,
    verdict: verdict,
    body: body,
    supporter: supporter,
  ),
);

class VerdictShareScreen extends StatefulWidget {
  final String title, subtitle, path, verdict;
  final String? body, supporter;
  const VerdictShareScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.path,
    required this.verdict,
    this.body,
    this.supporter,
  });
  @override
  State<VerdictShareScreen> createState() => _VerdictShareScreenState();
}

class _VerdictShareScreenState extends State<VerdictShareScreen> {
  final capture = GlobalKey();
  bool busy = false;
  Future<void> share() async {
    setState(() => busy = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          capture.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final picture = await boundary.toImage(pixelRatio: 3);
      final data = await picture.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      if (!mounted || data == null) return;
      final box = context.findRenderObject()! as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          subject: 'Jüri · ${widget.title}',
          text:
              '${widget.title}\n${widget.subtitle}\n${widget.verdict}\n${verdictLink(widget.path)}',
          files: [
            XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png'),
          ],
          fileNameOverrides: ['juri-verdict.png'],
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) showSaveError(context);
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Kartını paylaş')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: RepaintBoundary(
              key: capture,
              child: Container(
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: JuriTheme.background,
                  border: Border.all(
                    color: JuriTheme.gold.withValues(alpha: .6),
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'jüri',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (widget.supporter != null)
                      Eyebrow(widget.supporter!, color: JuriTheme.gold),
                    const SizedBox(height: 12),
                    Headline(widget.title, size: 36),
                    const SizedBox(height: 8),
                    Text(
                      widget.subtitle,
                      style: const TextStyle(
                        color: JuriTheme.muted,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      widget.verdict,
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: JuriTheme.gold,
                      ),
                    ),
                    if (widget.body?.isNotEmpty == true) ...[
                      const SizedBox(height: 20),
                      Text(
                        widget.body!,
                        style: const TextStyle(fontSize: 16, height: 1.6),
                      ),
                    ],
                    const SizedBox(height: 28),
                    const Text(
                      'Futbolun sözü sende.',
                      style: TextStyle(color: JuriTheme.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: busy ? null : share,
          icon: const Icon(Icons.ios_share),
          label: Text(busy ? 'Kart hazırlanıyor…' : 'Kartı paylaş'),
        ),
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: verdictLink(widget.path)),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Bağlantı kopyalandı')),
              );
            }
          },
          icon: const Icon(Icons.link),
          label: const Text('Bağlantıyı kopyala'),
        ),
      ],
    ),
  );
}
