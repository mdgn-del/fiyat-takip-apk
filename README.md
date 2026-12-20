# Fiyat Takip (Android APK)

Ürün adını yazarak desteklenen kaynaklarda fiyat takibi yapan, fiyat geçmişini (7 gün / 30 gün en düşük) tutan ve Android local bildirim gönderen Flutter uygulaması.

## Özellikler
- **Link ile takip (önerilen):** Ürün linkini yapıştırın, uygulama siteyi tespit edip fiyatı okumaya çalışır.
- Ürün adıyla kaynaklarda arama (yedek yöntem)
- Kaynaklarda arama (adapter mimarisi): Trendyol, Hepsiburada, n11, Amazon, Pazarama
- Eşleşme seçimi (yanlış ürünleri eleme)
- Periyodik arka plan kontrol (Workmanager)
- Fiyat geçmişi kaydı (SQLite)
- 7 gün / 30 gün / tüm zaman en düşük hesaplama
- En uygun fiyat değişince veya hedef fiyat altına düşünce bildirim
- Takipten kaldırana kadar aktif izleme

## Önemli not (gerçekçilik)
- Uygulama **API anahtarı zorunlu olmadan** çalışır: varsayılan olarak kaynakların arama sayfalarını doğrudan çekip sonuçları ayrıştırmayı dener.
- Trendyol/Hepsiburada/n11/Amazon/Pazarama gibi siteler bot koruması, dinamik içerik veya sayfa yapısı değişikliği uygulayabilir. Bu yüzden doğrudan arama bazı kaynaklarda bazen boş dönebilir.
- En stabil yol (opsiyonel): Ayarlar’dan izinli bir endpoint/API eklerseniz uygulama onu kullanır.
- Manuel link ekleme de desteklenir; eklediğiniz ürün linkleri periyodik kontrol edilip fiyat geçmişi tutulabilir.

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
