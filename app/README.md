# Ailem Nerede? (Flutter)

Android, iOS ve web uygulaması. Derleme ayarları `--dart-define` ile verilir (`lib/config.dart`), CI bunları GitHub Secrets/Variables'tan üretir.

```bash
flutter pub get
flutter run --dart-define=API_BASE=http://10.0.2.2:8080/api/v1
flutter analyze && flutter test
```

Kurulum ve imzalama: [../docs/KURULUM.md](../docs/KURULUM.md)

## Simgeler ve açılış ekranı

Uygulama simgeleri sitedeki logodan (`server/public/assets/logo.svg`) üretilir. Logo veya renk değişirse:

```bash
node tool/simgeler.js
```

Node.js, Playwright ve Python Pillow gerekir. Android (uyarlanabilir, temalı ve bildirim simgesi), iOS ve web simgelerini ve tüm açılış ekranı görsellerini yeniden yazar.
