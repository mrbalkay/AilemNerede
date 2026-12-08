import 'l10n/dil.dart';

/// Derleme zamanı ayarları. GitHub Actions bunları --dart-define ile verir.
class AppConfig {
  static const apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://ailemnerede.balkay.net/api/v1',
  );

  static const siteBase = String.fromEnvironment(
    'SITE_BASE',
    defaultValue: 'https://ailemnerede.balkay.net',
  );

  /// Harita stili (MapLibre vektör haritası). Varsayılan OpenFreeMap: anahtar, kayıt ve çerez
  /// gerektirmez. Kendi sunucunuzdaki bir stil için MAP_STYLE_URL verin.
  static const mapStyleUrl = String.fromEnvironment(
    'MAP_STYLE_URL',
    defaultValue: 'https://tiles.openfreemap.org/styles/liberty',
  );

  /// Harita verisi kaynakları: haritada ⓘ düğmesinin içinde gösterilir
  static const mapAttribution = String.fromEnvironment(
    'MAP_ATTRIBUTION',
    defaultValue: _varsayilanAtif,
  );

  /// Uydu görünümü için Esri (ArcGIS Location Platform) anahtarı. Boşsa uydu düğmesi gizlenir.
  /// Mobil ve web için ayrı, kısıtlı anahtarlar kullanılır (web anahtarı site adresine kısıtlı).
  static const esriApiKey = String.fromEnvironment('ESRI_API_KEY');

  static const esriAttribution = 'Esri, Maxar, Earthstar Geographics';
  static const _varsayilanAtif = 'OpenStreetMap katkıcıları · OpenMapTiles · OpenFreeMap';

  /// Ekranda gösterilecek atıf: varsayılan metin geçerli dile göre, özel metin olduğu gibi.
  static String get mapAttributionText => mapAttribution == _varsayilanAtif
      ? tx(_varsayilanAtif, 'OpenStreetMap contributors · OpenMapTiles · OpenFreeMap')
      : mapAttribution;

  static const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

  /// Google Play paket adı (abonelik yönetimi bağlantısı)
  static const androidPaketAdi = 'net.balkay.ailemnerede';

  // Firebase (bildirimler). Boşsa bildirimler yalnızca uygulama açıkken yoklama ile gelir.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseAndroidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

  static bool get firebaseConfigured =>
      firebaseApiKey.isNotEmpty && firebaseProjectId.isNotEmpty && firebaseSenderId.isNotEmpty;

  /// Konum gönderim ayarları (mesafe süzgeci ve aralık hareket durumuna göre: services/hareket.dart)
  static const heartbeatMinutes = 10;
  static const pollSeconds = 15;

  /// Çemberde hareket eden biri varken harita yoklama aralığı
  static const canliPollSeconds = 5;
}
