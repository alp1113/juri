class AttributeDef {
  final String key, label, prompt, tooltip;
  const AttributeDef(this.key, this.label, this.prompt, this.tooltip);
}

class AttributeTemplate {
  final String id;
  final List<AttributeDef> attributes;
  const AttributeTemplate(this.id, this.attributes);
  AttributeDef? byKey(String key) =>
      attributes.where((a) => a.key == key).firstOrNull;
}

abstract final class AttributeCatalog {
  static const outfieldId = 'outfield.v1';
  static const goalkeeperId = 'goalkeeper.v1';
  static const coachId = 'coach.v1';
  static const presidentId = 'president.v1';
  static const roleHint = 'Oyuncuyu bu maçtaki görevine göre değerlendir.';
  static const coachHint =
      'Hocayı yalnızca sonuca göre değil, elindeki kadro ve maç içindeki kararlarıyla değerlendir.';
  static const presidentHint =
      'Başkanı bu sezonki kararları, kulübün imkânları ve görevde olduğu dönem üzerinden değerlendir.';

  static const outfield = AttributeTemplate(outfieldId, [
    AttributeDef(
      'teknik',
      'Teknik',
      'Topu ne kadar iyi kontrol etti ve kullandı?',
      'Genel kontrol ve uygulama. Pas dağıtımı ayrı puanlanır.',
    ),
    AttributeDef(
      'pas',
      'Pas',
      'Pasları ne kadar isabetli, zamanında ve faydalıydı?',
      'Pasın uygulanışı ve faydası. Doğru tercih olup olmadığı Karar Verme’dedir.',
    ),
    AttributeDef(
      'hucum_katkisi',
      'Hücum Katkısı',
      'Takımının hücumlarına ne kadar katkı sağladı?',
      'Kurulum, taşıma, koşu, şans veya bitiricilik. Her oyuncunun gol atması gerekmez.',
    ),
    AttributeDef(
      'savunma_katkisi',
      'Savunma Katkısı',
      'Takımının savunmasına ne kadar katkı sağladı?',
      'Markaj, pres, takip, top kapma ve örtme etkinliği. Efor yalnızca çabayı ölçer.',
    ),
    AttributeDef(
      'topsuz_oyun',
      'Topsuz Oyun',
      'Top kendisinde değilken ne kadar doğru konumlandı ve hareket etti?',
      'Hareket ve konum. Aksiyon tercihleri Karar Verme’dedir.',
    ),
    AttributeDef(
      'ikili_mucadele',
      'İkili Mücadele',
      'Yerde ve havada girdiği mücadelelerde ne kadar etkiliydi?',
      'Yer ve hava ikili mücadelelerinin etkinliği.',
    ),
    AttributeDef(
      'karar_verme',
      'Karar Verme',
      'Doğru anda doğru tercihleri yaptı mı?',
      'Pas, taşıma, şut, pres veya yerinde kalma seçimleri. Pasın kalitesi ayrıdır.',
    ),
    AttributeDef(
      'efor',
      'Efor',
      'Sahada ne kadar çaba gösterdi?',
      'Koşma, toparlanma ve ısrar. Savunma etkinliği Savunma Katkısı’ndadır.',
    ),
    AttributeDef(
      'sogukkanlilik',
      'Soğukkanlılık',
      'Baskı altında ve zor anlarda ne kadar sakin kaldı?',
      'Maçta gözlenen duruş. Karakter varsayımı değil.',
    ),
    AttributeDef(
      'takim_oyunu',
      'Takım Oyunu',
      'Takım arkadaşlarıyla ne kadar uyumlu ve takım yararına oynadı?',
      'Koordinasyon ve kolektif sorumluluk. Efor yalnızca eforu ölçer.',
    ),
  ]);

  static const goalkeeper = AttributeTemplate(goalkeeperId, [
    AttributeDef(
      'teknik',
      'Teknik',
      'Top kontrolü ve top tutuşu ne kadar güvenliydi?',
      'Tutuş güvenliği, top kontrolü ve temiz uygulama.',
    ),
    AttributeDef(
      'pas',
      'Pas',
      'Topu takım arkadaşlarına ne kadar doğru ve etkili dağıttı?',
      'Kısa ve uzun dağıtımın isabeti, zamanlaması ve faydası.',
    ),
    AttributeDef(
      'karar_verme',
      'Karar Verme',
      'Pozisyonlarda doğru tercihleri yaptı mı?',
      'Çıkma, yerinde kalma, yakalama, yumruklama veya dağıtma tercihleri.',
    ),
    AttributeDef(
      'efor',
      'Efor',
      'Pozisyonları ne kadar takip etti ve mücadeleyi sürdürdü?',
      'Hazır oluş ve takip. Kat edilen mesafe değildir.',
    ),
    AttributeDef(
      'sogukkanlilik',
      'Soğukkanlılık',
      'Baskı altında ve hata sonrasında ne kadar sakin kaldı?',
      'Baskı ve gol sonrası duruş. Karakter varsayımı değil.',
    ),
    AttributeDef(
      'takim_oyunu',
      'Takım Oyunu',
      'Savunmasıyla ve takımıyla ne kadar uyumlu oynadı?',
      'İletişim ve savunmayla koordinasyon.',
    ),
    AttributeDef(
      'sut_kurtarma',
      'Şut Kurtarma',
      'Karşılaştığı şutlarda, zorluklarını da düşünerek, ne kadar başarılıydı?',
      'Şut yoksa boş bırakılabilir; bu düşük veya yüksek puan değildir.',
    ),
    AttributeDef(
      'hava_toplari',
      'Hava Topları',
      'Ortalar ve hava toplarında ne kadar etkiliydi?',
      'Orta ve hava toplarına müdahale.',
    ),
    AttributeDef(
      'bire_bir',
      'Bire Bir',
      'Karşı karşıya pozisyonlarda ne kadar başarılıydı?',
      'Karşı karşıya yoksa boş bırakılabilir; otomatik puan yoktur.',
    ),
    AttributeDef(
      'alan_kontrolu',
      'Alan Kontrolü',
      'Savunma arkasındaki alanı ve kalesinden çıkışlarını ne kadar iyi yönetti?',
      'Savunma arkası alan ve çizgiden çıkışlar.',
    ),
  ]);

  static const coach = AttributeTemplate(coachId, [
    AttributeDef(
      'mac_plani',
      'Maç Planı',
      'İlk yaklaşım rakibe ve takımın güçlü yanlarına ne kadar uygundu?',
      'Açılış fikri. Maç içinde yapılan düzeltmeler Taktiksel Esneklik’tedir.',
    ),
    AttributeDef(
      'kadro_tercihi',
      'Kadro Tercihi',
      'İlk 11 tercihleri, eldeki kadro, sakatlık ve cezalar düşünülerek ne kadar doğruydu?',
      'Kimlerin başladığı. Oyuncu değişiklikleri ayrı puanlanır.',
    ),
    AttributeDef(
      'hucum_organizasyonu',
      'Hücum Organizasyonu',
      'Takım topu ilerletmek ve pozisyon üretmek için ne kadar etkili yollara sahipti?',
      'Hücumun yapısı. Geçiş anları Geçiş Oyunu’ndadır.',
    ),
    AttributeDef(
      'savunma_organizasyonu',
      'Savunma Organizasyonu',
      'Savunma dizilişi, eşgüdüm ve alan kontrolü şansları ne kadar sınırladı?',
      'Savunmanın şekli ve uyumu. Bireysel efor değil.',
    ),
    AttributeDef(
      'gecis_oyunu',
      'Geçiş Oyunu',
      'Takım topu kazandığında ve kaybettiğinde ne kadar düzenliydi?',
      'Kazanılan ve kaybedilen topların hemen sonrası.',
    ),
    AttributeDef(
      'duran_top_organizasyonu',
      'Duran Top Organizasyonu',
      'Hücum ve savunma duran topları ne kadar örgütlüydü?',
      'Korner, serbest vuruş ve benzeri duran topların düzeni.',
    ),
    AttributeDef(
      'oyuncu_degisiklikleri',
      'Oyuncu Değişiklikleri',
      'Değişikliklerin zamanı ve isabeti nasıldı — yedekten gelen gol attı diye değil?',
      'Kimin, ne zaman girdiği. Diziliş değişmeden yapılan hamleler Taktiksel Esneklik’tedir.',
    ),
    AttributeDef(
      'taktiksel_esneklik',
      'Taktiksel Esneklik',
      'Sorunları görüp maç içinde diziliş, görev veya yaklaşımı ne kadar doğru değiştirdi?',
      'Oyuncu değişmeden de olabilir. Yalnızca değişiklikler ayrı puanlanır.',
    ),
    AttributeDef(
      'takimi_hazirlama',
      'Takımı Hazırlama',
      'Takım ilk düdükten itibaren ne kadar hazır, konsantre ve uyumlu göründü?',
      'Sahada görünen hazırlık. Soyunma odasında ne olduğunu iddia etmez.',
    ),
    AttributeDef(
      'oyunculardan_verim',
      'Oyunculardan Verim Alma',
      'Verilen görevler oyuncuların katkı vermesini ne kadar kolaylaştırdı?',
      'Rolün oyuncuya uyumu. Tek tek oyuncu puanları burada tekrarlanmaz.',
    ),
  ]);

  static const president = AttributeTemplate(presidentId, [
    AttributeDef(
      'sportif_planlama',
      'Sportif Planlama',
      'Tutarlı bir futbol stratejisi var mıydı ve kulüp ona doğru mu kuruluyordu?',
      'Futbol fikri. Altyapı ve tesis gibi kalıcı yatırımlar Uzun Vadeli Gelişim’dedir.',
    ),
    AttributeDef(
      'kadro_yapilanmasi',
      'Kadro Yapılanması',
      'Kadro ihtiyaçları karşılandı mı, dengeli bir takım kuruldu mu?',
      'Dengeli kadro. Pahalı veya ünlü transfer tek başına yüksek puan değildir.',
    ),
    AttributeDef(
      'teknik_ekip_yonetimi',
      'Teknik Ekip Yönetimi',
      'Hoca atamaları, destek, süreklilik ve değişikliklerin zamanlaması nasıldı?',
      'Teknik ekibin yönetimi. Sahadaki maç planı hocanın puanındadır.',
    ),
    AttributeDef(
      'mali_yonetim',
      'Mali Yönetim',
      'Kaynaklar, ulaşılabilen mali bilgiye göre ne kadar sorumlu kullanıldı?',
      'Bilgi yoksa Değerlendiremiyorum bırakılır. Tahmin puanı değildir.',
    ),
    AttributeDef(
      'kurumsal_yonetim',
      'Kurumsal Yönetim',
      'Sorumluluklar açık mıydı, atamalar ehil miydi, örgüt sürekliliği var mıydı?',
      'Kulübün işleyişi. Sahadaki temsil Kulübü Temsil’dedir.',
    ),
    AttributeDef(
      'seffaflik',
      'Şeffaflık',
      'Kararlar anlatıldı mı, ilerleme raporlandı mı, sorumluluk alındı mı?',
      'Hesap verme. Taraftarla üslup Taraftar İletişimi’ndedir.',
    ),
    AttributeDef(
      'taraftar_iletisimi',
      'Taraftar İletişimi',
      'Taraftar dinlendi mi, iletişim açık ve saygılı mıydı?',
      'Dinleme ve üslup. Rakiple bağırma Kulübü Temsil değildir.',
    ),
    AttributeDef(
      'kulubu_temsil',
      'Kulübü Temsil',
      'Kulüp, kurumuna yakışır bir duruş ve inandırıcılıkla temsil edildi mi?',
      'Kuruma yakışır temsil. Rakiple en yüksek sesle tartışan kazanmaz.',
    ),
    AttributeDef(
      'uzun_vadeli_gelisim',
      'Uzun Vadeli Gelişim',
      'Altyapı, tesis, scouting ve kalıcı kabiliyetlere yatırım var mıydı?',
      'Kulübün kalıcı altyapısı. Sezonluk futbol stratejisi Sportif Planlama’dadır.',
    ),
    AttributeDef(
      'kriz_yonetimi',
      'Kriz Yönetimi',
      'Sportif, mali veya kurumsal sarsıntılar zamanında ve ölçülü karşılandı mı?',
      'Sarsıntıya verilen yanıt. Kriz yoksa boş bırakılabilir.',
    ),
  ]);

  static AttributeTemplate byId(String id) => switch (id) {
    goalkeeperId => goalkeeper,
    coachId => coach,
    presidentId => president,
    _ => outfield,
  };
}
