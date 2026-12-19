Bu workflow GitHub Actions üzerinde Android APK üretir.

- `main`/`master` push'unda veya manuel (`workflow_dispatch`) çalışır.
- Flutter Android iskeletini CI'da `flutter create` ile üretir, sonra proje dosyalarını geri yükler.
- Çıktı: `fiyat-takip-apk` artifact (app-release.apk).
