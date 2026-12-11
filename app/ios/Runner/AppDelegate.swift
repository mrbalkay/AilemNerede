import AVFoundation
import CoreLocation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// Konum paylaşımı açıkken uygulama sonlansa da iOS'un onu yeniden başlatması için
  private let arkaPlanKonum = ArkaPlanKonum()

  /// Deprem düdüğü: sessiz modda da çalan yüksek sesli düdük
  private let duduk = DudukCalar()

  /// Sahne bağlanmadan arka planda başlatılırsa (konum olayı) Dart'ı çalıştıran motor
  private var arkaPlanMotoru: FlutterEngine?
  private var ortukMotorHazir = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Uygulama açıkken gelen yerel bildirimler de görünsün
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    // Konum olayıyla (önemli konum değişikliği) arka planda yeniden başlatıldıysa izleme hemen
    // yeniden kurulmalı (Apple: yeni yönetici + startMonitoringSignificantLocationChanges).
    let konumlaAcildi = launchOptions?[.location] != nil
    arkaPlanKonum.baslat(konumOlayiylaAcildi: konumlaAcildi)
    let sonuc = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    if konumlaAcildi {
      // iOS arka plan başlatmasında sahneyi (ve onunla Flutter motorunu) bağlamayabilir.
      // Kısa süre içinde örtük motor kurulmadıysa Dart'ın arka plan giriş noktasını (arkaPlanMain:
      // arayüzsüz bootstrap → konum akışı; izin/pencere yok) başsız bir motorda çalıştır.
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
        self?.gerekirseArkaPlanMotoruBaslat()
      }
    }
    return sonuc
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    arkaPlanKonum.kanalKur(engineBridge.applicationRegistrar.messenger())
    duduk.kanalKur(engineBridge.applicationRegistrar.messenger())
    ortukMotorHazir = true
    // Arayüz geldi: başsız motoru kapat (iki Dart örneği aynı anda konum göndermesin)
    arkaPlanMotorunuKapat()
  }

  /// Başsız motordaki Dart'a önce konum akışını ve zamanlayıcıları durdurmasını söyler
  /// ("arkaPlanKapat"), yanıtı (en çok [kapatmaBeklemesi]) bekleyip motoru yok eder. Yerel önemli
  /// konum izlemesi açık kalır; arayüz motorunun Dart'ı akışı kendisi yeniden kurar.
  private func arkaPlanMotorunuKapat() {
    guard let motor = arkaPlanMotoru else { return }
    arkaPlanMotoru = nil
    var bitti = false
    let yokEt = {
      guard !bitti else { return }
      bitti = true
      motor.destroyContext()
    }
    let kanal = FlutterMethodChannel(name: "ailemnerede/arkaplan", binaryMessenger: motor.binaryMessenger)
    kanal.invokeMethod("arkaPlanKapat", arguments: nil) { _ in
      // Motorun kendi yanıt geri çağrısının içinde yok etme: bir sonraki turda
      DispatchQueue.main.async { yokEt() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + AppDelegate.kapatmaBeklemesi) { yokEt() }
  }

  private static let kapatmaBeklemesi: TimeInterval = 2

  private func gerekirseArkaPlanMotoruBaslat() {
    guard !ortukMotorHazir, arkaPlanMotoru == nil,
      UIApplication.shared.applicationState == .background
    else { return }
    let motor = FlutterEngine(name: "ailemnerede.arkaplan", project: nil, allowHeadlessExecution: true)
    // main() değil: arayüzü (runApp, izin pencereleri) çalıştırmayan ayrı giriş noktası (lib/main.dart)
    guard motor.run(withEntrypoint: "arkaPlanMain") else { return }
    GeneratedPluginRegistrant.register(with: motor)
    arkaPlanKonum.kanalKur(motor.binaryMessenger)
    arkaPlanMotoru = motor
  }
}

/// Önemli konum değişikliği izlemesi. Standart konum akışı (geolocator) sonlanan uygulamayı geri
/// getirmez; bu izleme getirir (yeniden başlatma, bellek nedeniyle kapatma, güncelleme sonrası).
///
/// * Dart, paylaşım başlayınca "arkaPlanIzlemeyiBaslat", durunca "arkaPlanIzlemeyiDurdur" çağırır.
///   Bayrak UserDefaults'ta saklanır; arka planda yeniden başlatmada Flutter hazır olmadan okunur.
/// * İzleme yalnızca bayrak açık VE "Her zaman" izni varken çalışır (izin değişince yeniden denetlenir).
/// * Köprü: konum olayıyla uyanınca Dart akışı kurulana dek (en çok [kopruSuresi]) standart güncellemeler
///   açılır; böylece iOS süreci ~10 sn sonra askıya almaz. Dart "arkaPlanIzlemeyiBaslat" deyince kapanır.
final class ArkaPlanKonum: NSObject, CLLocationManagerDelegate {
  private static let acikAnahtari = "an_arka_plan_konum_izleme"
  private static let kopruSuresi: TimeInterval = 180

  private let yonetici = CLLocationManager()
  private var kanal: FlutterMethodChannel?
  private var dartAkisiAcik = false
  private var kopruAcik = false
  private var kopruZamanlayici: Timer?

  private var izlemeAcik: Bool {
    get { UserDefaults.standard.bool(forKey: Self.acikAnahtari) }
    set { UserDefaults.standard.set(newValue, forKey: Self.acikAnahtari) }
  }

  private var herZamanIzni: Bool { yonetici.authorizationStatus == .authorizedAlways }

  override init() {
    super.init()
    yonetici.delegate = self
    yonetici.desiredAccuracy = kCLLocationAccuracyHundredMeters
    yonetici.distanceFilter = 100
    yonetici.pausesLocationUpdatesAutomatically = false
    yonetici.allowsBackgroundLocationUpdates = true
    yonetici.showsBackgroundLocationIndicator = false
  }

  func baslat(konumOlayiylaAcildi: Bool) {
    uygula()
    if konumOlayiylaAcildi { kopruyuAc() }
  }

  func kanalKur(_ messenger: FlutterBinaryMessenger) {
    // Yeni motor = henüz akışını bildirmemiş yeni Dart örneği
    dartAkisiAcik = false
    let k = FlutterMethodChannel(name: "ailemnerede/konum", binaryMessenger: messenger)
    k.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "arkaPlanIzlemeyiBaslat":
        self.izlemeAcik = true
        self.dartAkisiAcik = true
        self.kopruyuKapat()
        self.uygula()
        result(self.herZamanIzni)
      case "arkaPlanIzlemeyiDurdur":
        self.izlemeAcik = false
        self.dartAkisiAcik = false
        self.kopruyuKapat()
        self.uygula()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    kanal = k
  }

  /// İzlemeyi bayrağa ve izne göre aç/kapat (tekrar çağrılabilir)
  private func uygula() {
    if izlemeAcik && herZamanIzni && CLLocationManager.significantLocationChangeMonitoringAvailable() {
      yonetici.startMonitoringSignificantLocationChanges()
    } else {
      yonetici.stopMonitoringSignificantLocationChanges()
      kopruyuKapat()
    }
  }

  private func kopruyuAc() {
    guard izlemeAcik, herZamanIzni, !dartAkisiAcik, !kopruAcik else { return }
    kopruAcik = true
    yonetici.startUpdatingLocation()
    kopruZamanlayici?.invalidate()
    kopruZamanlayici = Timer.scheduledTimer(withTimeInterval: Self.kopruSuresi, repeats: false) { [weak self] _ in
      self?.kopruyuKapat()
    }
  }

  private func kopruyuKapat() {
    kopruZamanlayici?.invalidate()
    kopruZamanlayici = nil
    guard kopruAcik else { return }
    kopruAcik = false
    yonetici.stopUpdatingLocation()
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    uygula()
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    // Askıdayken önemli değişiklikle uyandırıldı ve Dart akışı çalışmıyor: Dart'a zaman tanı
    if !dartAkisiAcik { kopruyuAc() }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // Geçici hatalar (kCLErrorLocationUnknown) yok sayılır; izin reddi yetki değişikliğiyle gelir
  }
}

/// Deprem düdüğü (lib/services/deprem_dudugu.dart): Dart'ın ürettiği düdük sesini (WAV) "playback"
/// ses oturumunda döngüyle çalar: sessiz modda da duyulur, telefon kilitlenince de sürer
/// (UIBackgroundModes: audio). Ses düzeyi kullanıcının medya ses düzeyidir (uygulama değiştiremez).
/// [sure] sonra kendiliğinden susar; ekran açıkken Dart "uzat" ile yeniler.
/// "ekran": düdük ekranı açıkken ekran kararmaz ve parlaklık en yüksek olur; kapanınca eski hâline döner.
final class DudukCalar: NSObject {
  private static let sure: TimeInterval = 10 * 60

  private var calar: AVAudioPlayer?
  private var wav: Data?
  private var zamanlayici: Timer?
  private var eskiParlaklik: CGFloat?
  private var ekranAcik = false
  /// Arama, alarm gibi bir kesinti sürüyor: ses oturumu şimdi açılamaz, bitince yeniden çalınır
  private var kesintide = false

  override init() {
    super.init()
    let m = NotificationCenter.default
    let oturum = AVAudioSession.sharedInstance()
    // Arama, alarm, Siri sesi duraklatır; bitince düdük kendiliğinden sürmez: yeniden başlatılır
    m.addObserver(self, selector: #selector(kesinti(_:)), name: AVAudioSession.interruptionNotification, object: oturum)
    // Ses hizmetleri sıfırlanırsa oynatıcı geçersiz olur: yeniden kurulur
    m.addObserver(self, selector: #selector(sifirlandi), name: AVAudioSession.mediaServicesWereResetNotification, object: oturum)
    // Kilit ya da arka plan sonrası iOS parlaklığı sistem değerine döndürür
    m.addObserver(self, selector: #selector(etkinlesti), name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  func kanalKur(_ messenger: FlutterBinaryMessenger) {
    let k = FlutterMethodChannel(name: "ailemnerede/duduk", binaryMessenger: messenger)
    k.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      let arg = call.arguments as? [String: Any]
      switch call.method {
      case "cal":
        guard let veri = arg?["wav"] as? FlutterStandardTypedData else {
          result(false)
          return
        }
        result(self.cal(veri.data))
      case "uzat":
        // Bir kesinti sonrası susmuşsa yeniden çalmayı dener; çalmıyorsa Dart bildirime düşer
        let caliyor = self.calmayaDevam()
        if caliyor { self.sureyiKur() }
        result(caliyor)
      case "durdur":
        self.durdur()
        result(nil)
      case "ekran":
        self.ekran(acik: (arg?["acik"] as? Bool) ?? false)
        result(nil)
      case "hoparlor":
        result(self.hoparlordenMi())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func cal(_ veri: Data) -> Bool {
    durdur()
    wav = veri
    guard oynat() else {
      durdur()
      return false
    }
    sureyiKur()
    return true
  }

  /// Saklanan sesle oturumu açar ve döngüyle çalar.
  private func oynat() -> Bool {
    guard let veri = wav else { return false }
    calar?.stop()
    calar = nil
    do {
      let oturum = AVAudioSession.sharedInstance()
      try oturum.setCategory(.playback, mode: .default, options: [])
      try oturum.setActive(true)
      let p = try AVAudioPlayer(data: veri)
      p.numberOfLoops = -1
      p.volume = 1
      p.prepareToPlay()
      guard p.play() else { return false }
      calar = p
      return true
    } catch {
      return false
    }
  }

  private func calmayaDevam() -> Bool {
    guard wav != nil else { return false }
    if let p = calar, p.isPlaying { return true }
    // Kesinti sürerken çalınamaz; düdük bırakılmaz, kesinti bitince [kesinti] yeniden başlatır
    if kesintide { return true }
    if let p = calar, (try? AVAudioSession.sharedInstance().setActive(true)) != nil, p.play() { return true }
    return oynat()
  }

  /// Ses dâhili hoparlörden mi çıkıyor (kulaklık, Bluetooth hoparlör ya da araç bağlıysa düdük oradan çalar).
  private func hoparlordenMi() -> Bool {
    let cikislar = AVAudioSession.sharedInstance().currentRoute.outputs
    return cikislar.isEmpty || cikislar.contains { $0.portType == .builtInSpeaker }
  }

  @objc private func kesinti(_ n: Notification) {
    guard let deger = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
          let tur = AVAudioSession.InterruptionType(rawValue: deger) else { return }
    switch tur {
    case .began:
      kesintide = wav != nil
    case .ended:
      kesintide = false
      // Acil durum sesi: "sürdürülebilir" bilgisi gelmese de yeniden başlatılır
      if wav != nil { _ = calmayaDevam() }
    @unknown default:
      break
    }
  }

  @objc private func sifirlandi() {
    guard wav != nil else { return }
    calar = nil
    _ = oynat()
  }

  @objc private func etkinlesti() {
    if ekranAcik { UIScreen.main.brightness = 1 }
  }

  private func sureyiKur() {
    zamanlayici?.invalidate()
    zamanlayici = Timer.scheduledTimer(withTimeInterval: Self.sure, repeats: false) { [weak self] _ in
      self?.durdur()
    }
  }

  func durdur() {
    zamanlayici?.invalidate()
    zamanlayici = nil
    let vardi = calar != nil || wav != nil
    calar?.stop()
    calar = nil
    wav = nil
    kesintide = false
    if vardi {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  private func ekran(acik: Bool) {
    ekranAcik = acik
    UIApplication.shared.isIdleTimerDisabled = acik
    if acik {
      if eskiParlaklik == nil { eskiParlaklik = UIScreen.main.brightness }
      UIScreen.main.brightness = 1
    } else if let eski = eskiParlaklik {
      // Kişi bu arada parlaklığı kendisi değiştirdiyse ona dokunulmaz
      if UIScreen.main.brightness > 0.99 { UIScreen.main.brightness = eski }
      eskiParlaklik = nil
    }
  }
}
