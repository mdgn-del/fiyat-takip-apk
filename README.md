# Fiyat Takip (Android APK)

Ürün adını yazarak desteklenen kaynaklarda fiyat takibi yapan, fiyat geçmişini (7 gün / 30 gün en düşük) tutan ve Android local bildirim gönderen Flutter uygulaması.

## Özellikler
- Ürün adını girerek takip ekleme
- Kaynaklarda arama (adapter mimarisi): Trendyol, Hepsiburada, n11, Amazon, Pazarama
- Eşleşme seçimi (yanlış ürünleri eleme)
- Periyodik arka plan kontrol (Workmanager)
- Fiyat geçmişi kaydı (SQLite)
- 7 gün / 30 gün / tüm zaman en düşük hesaplama
- En uygun fiyat değişince veya hedef fiyat altına düşünce bildirim
- Takipten kaldırana kadar aktif izleme

## Önemli not (gerçekçilik ve izinler)
Trendyol, Hepsiburada, n11, Amazon ve Pazarama için herkese açık, ücretsiz ve sınırsız bir fiyat arama API’si genelde bulunmaz. Bu yüzden:
- **Varsayılan olarak adapter'lar "demo/manuel yapılandırma" modundadır.**
- Gerçek canlı arama için ilgili kaynağın **izinli API/partner erişimi** veya size sağlanan uç nokta bilgisi gerekir.
- Her kaynağın kullanım şartlarına uyun. İzinsiz scraping kırılgan olabilir ve engellenebilir.

Uygulama, kaynakları kapatıp açabilmeniz ve her kaynak için endpoint/API key girmeniz için **Ayarlar** ekranı içerir. Böylece izinli erişiminiz olan kaynakları aktif edebilirsiniz.

## Kurulum (yerelde)
```bash
flutter pub get
flutter run
```

## APK derleme
```bash
flutter build apk --release
```
Çıktı: `build/app/outputs/flutter-apk/app-release.apk`

## GitHub Actions ile APK
Repo'yu GitHub'a gönderin. `.github/workflows/build-apk.yml` workflow'u `main` branch'e push veya manuel çalıştırmada APK artifact üretir.

## Ayarlar
Ayarlar ekranından:
- Kontrol sıklığı (dakika)
- Bildirim açık/kapalı
- Hedef fiyat altına düşünce bildir
- En ucuz değişince bildir
- 7/30 gün en düşük yenilenince bildir
- Kaynak bazında: aktif/pasif, arama endpoint URL'si, API key (opsiyonel)

## Endpoint beklenen formatı (opsiyonel, kendi izinli API'niz)
Bir kaynak için `Search Endpoint` ayarlarsanız uygulama şu isteği atar:
`GET <endpoint>?q=<urun_adi>`

Beklenen JSON (esnek):
```json
{
  "results": [
    {"title": "Ürün adı", "price": 8499.90, "currency": "TRY", "url": "https://...", "seller": "Mağaza"}
  ]
}
```
veya doğrudan liste: `[{...}]`

Alan adları esnek okunur: `title/name`, `price/currentPrice`, `currency`, `url/link`, `seller/store`.

## Yasal/etik
- Sadece izinli veri kaynaklarını kullanın.
- Rate limit uygulayın, gereksiz istek atmayın.
- Fiyatlar satıcıya/sepete göre değişebilir; gösterilen fiyat bilgilendirmedir.
