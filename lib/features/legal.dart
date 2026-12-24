import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../shared/widgets.dart';

/// Where privacy and content complaints go. Set at build time so nobody's
/// address sits in a public repository; the deploy script insists on it.
const _contact = String.fromEnvironment('CONTACT_EMAIL');

/// Terms and the KVKK notice, in the app so they are readable offline and
/// before an account exists.
///
/// This describes what the software does. It has not been reviewed by a
/// lawyer; do that before a public launch.
class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key});

  static const _sections = [
    (
      'Kullanım koşulları',
      'Jüri, taraftarların futbol hakkındaki görüşlerini paylaştığı bir '
          'topluluktur. Puanlar ve sözler onları yazan taraftarlara aittir; '
          'kulüplerin veya Jüri\'nin görüşü değildir.\n\n'
          'Hakaret, tehdit, nefret söylemi, ayrımcılık, taciz, başkasının '
          'kişisel bilgilerini paylaşma, başkasının kimliğine bürünme ve spam '
          'yasaktır. Bu tür içeriğe tolerans gösterilmez: bildirilen içerik '
          'incelenir, kurallara aykırıysa gizlenir.\n\n'
          'Her sözü bildirebilir, dilediğin taraftarı engelleyebilirsin.',
    ),
    (
      'KVKK aydınlatma metni',
      'İşlenen veriler: e-posta adresin, kullanıcı adın, şifrenin geri '
          'döndürülemez özeti, desteklediğin takım, puanların, sözlerin, '
          'yanıtların, oyların, bildirimlerin ve engellediklerin. Hatalı giriş '
          'denemelerinde kullanıcı adı ve IP adresi, hesapları korumak için '
          'kısa süreyle tutulur.\n\n'
          'Amaç: hesabını açmak, görüşlerini kimliğinle yayınlamak, topluluk '
          'puanlarını hesaplamak ve topluluğu güvende tutmak.\n\n'
          'Herkese açık olanlar: kullanıcı adın, takımın, puanların ve '
          'yazdıkların. E-posta adresin hiçbir zaman gösterilmez.\n\n'
          'Saklama yeri: veriler, hizmet sağlayıcımız Supabase\'in Avrupa '
          'Birliği\'ndeki (İrlanda) sunucularında tutulur.\n\n'
          'Hakların: KVKK madde 11 uyarınca verilerine erişmeyi, '
          'düzeltilmesini ve silinmesini isteyebilirsin.',
    ),
    (
      'Hesabını silmek',
      'Profil sayfasındaki "Hesabımı sil" düğmesi hesabını, puanlarını, '
          'sözlerini, yanıtlarını ve oylarını sunucudan kalıcı olarak siler. '
          'Bu işlem geri alınamaz.',
    ),
    if (_contact != '') ('İletişim', _contact),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Koşullar ve gizlilik')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
      children: [
        for (final (title, body) in _sections) ...[
          SectionHeading(title),
          SelectableText(
            body,
            style: const TextStyle(
              color: JuriTheme.muted,
              fontSize: 13,
              height: 1.6,
            ),
          ),
        ],
      ],
    ),
  );
}
