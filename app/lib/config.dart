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

  /// Harita parçaları. Üretimde kendi tile sunucunuzu veya ücretli bir sağlayıcıyı
  /// kullanın: OpenStreetMap'in ücretsiz sunucuları yoğun uygulama trafiği için değildir.
  static const tileUrl = String.fromEnvironment(
    'TILE_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );

  static const tileAttribution = String.fromEnvironment(
    'TILE_ATTRIBUTION',
    defaultValue: 'OpenStreetMap katkıcıları',
  );

  static const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

  // Firebase (bildirimler). Boşsa bildirimler yalnızca uygulama açıkken yoklama ile gelir.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseAndroidAppId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const firebaseIosAppId = String.fromEnvironment('FIREBASE_IOS_APP_ID');

  static bool get firebaseConfigured =>
      firebaseApiKey.isNotEmpty && firebaseProjectId.isNotEmpty && firebaseSenderId.isNotEmpty;

  /// Konum gönderim ayarları
  static const distanceFilterMeters = 30;
  static const heartbeatMinutes = 10;
  static const pollSeconds = 15;
}
