import CoreMotion
import Flutter
import Foundation

/// Kaza algılamanın yerel örnekleyicisi (CMMotionManager ivmeölçeri, ana kuyruk dışında). İvmeölçer
/// yalnızca `baslat` ile `durdur` arasında açıktır (Dart yalnızca sürüşte başlatır). ~4 sn'lik
/// tampon tutar; ön tetikte (yerçekimi çıkarılmış ≥ esikG) öncesi/sonrası pencereyi olay kanalına
/// gönderir. Ham veri telefondan çıkmaz. Ham ivmeölçer için hareket izni gerekmez.
final class KazaOrnekleyici: NSObject, FlutterStreamHandler {
  static let g = 9.80665

  private let yonetici = CMMotionManager()
  private let kuyruk: OperationQueue = {
    let k = OperationQueue()
    k.name = "net.balkay.hareket_algilama.kaza"
    k.maxConcurrentOperationCount = 1
    k.qualityOfService = .userInitiated
    return k
  }()
  // Aşağıdakiler yalnızca ana iş parçacığında değişir
  private var akis: FlutterEventSink?
  private var calisiyor = false
  private var oturum = 0

  static func kaydol(with registrar: FlutterPluginRegistrar) {
    let ornekleyici = KazaOrnekleyici()
    let kanal = FlutterMethodChannel(
      name: "net.balkay/hareket_algilama/kaza", binaryMessenger: registrar.messenger())
    kanal.setMethodCallHandler { call, result in
      ornekleyici.handle(call, result: result)
    }
    let olayKanali = FlutterEventChannel(
      name: "net.balkay/hareket_algilama/kaza_pencereleri", binaryMessenger: registrar.messenger())
    olayKanali.setStreamHandler(ornekleyici)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "destekleniyor":
      result(yonetici.isAccelerometerAvailable)
    case "baslat":
      let a = call.arguments as? [String: Any]
      baslat(
        esikG: (a?["esikG"] as? NSNumber)?.doubleValue ?? 2.5,
        oncesiMs: (a?["oncesiMs"] as? NSNumber)?.intValue ?? 2000,
        sonrasiMs: (a?["sonrasiMs"] as? NSNumber)?.intValue ?? 2000,
        hz: (a?["hz"] as? NSNumber)?.intValue ?? 100)
      result(nil)
    case "durdur":
      durdur()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func baslat(esikG: Double, oncesiMs: Int, sonrasiMs: Int, hz: Int) {
    guard !calisiyor, yonetici.isAccelerometerAvailable else { return }
    calisiyor = true
    oturum += 1
    let bu = oturum
    let g = KazaOrnekleyici.g
    // Her başlatmada yeni tampon: yalnızca kuyruktaki işleyici kullanır
    let tampon = KazaTamponu(
      esik: max(esikG, 0.5) * g,
      oncesi: Double(max(oncesiMs, 0)) / 1000,
      sonrasi: Double(max(sonrasiMs, 0)) / 1000)
    yonetici.accelerometerUpdateInterval = 1.0 / Double(min(max(hz, 10), 200))
    yonetici.startAccelerometerUpdates(to: kuyruk) { [weak self] veri, _ in
      guard let veri = veri,
        let p = tampon.ekle(
          zaman: veri.timestamp,
          ax: veri.acceleration.x * g, ay: veri.acceleration.y * g, az: veri.acceleration.z * g)
      else { return }
      // Zaman damgası açılıştan bu yana sn (systemUptime ile aynı saat)
      let tetikMs = (Date().timeIntervalSince1970 - (ProcessInfo.processInfo.systemUptime - p.tetik)) * 1000
      let veriler = p.ornekler.withUnsafeBufferPointer { Data(buffer: $0) }
      let olay: [String: Any] = [
        "tetik": NSNumber(value: Int64(tetikMs.rounded())),
        "ornekler": FlutterStandardTypedData(float64: veriler),
      ]
      DispatchQueue.main.async {
        guard let self = self, self.calisiyor, self.oturum == bu else { return }
        self.akis?(olay)
      }
    }
  }

  private func durdur() {
    guard calisiyor else { return }
    yonetici.stopAccelerometerUpdates()
    calisiyor = false
    // Kuyrukta bekleyen pencere artık gönderilmez
    oturum += 1
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    akis = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    akis = nil
    return nil
  }
}

/// Ön tetik tamponu (Android'deki KazaTamponu.kt'nin eşi). Zamanlar sn; ivme m/sn², yerçekimi dahil.
/// Yerçekimi alçak geçiren süzgeçle (~1 sn) kestirilip vektörel çıkarılır.
final class KazaTamponu {
  struct Pencere {
    let tetik: TimeInterval
    /// [dtMs, ax, ay, az, ...]; dtMs tetiğe göre
    let ornekler: [Double]
  }

  private struct Ornek {
    let zaman: TimeInterval
    let ax: Double
    let ay: Double
    let az: Double
  }

  private let esik: Double
  private let oncesi: TimeInterval
  private let sonrasi: TimeInterval
  private var ornekler: [Ornek] = []
  private var bas = 0
  private var yercekimi: (Double, Double, Double)?
  private var sonZaman: TimeInterval?
  private var tetik: TimeInterval?

  init(esik: Double, oncesi: TimeInterval, sonrasi: TimeInterval) {
    self.esik = esik
    self.oncesi = oncesi
    self.sonrasi = sonrasi
  }

  /// Örneği ekler; bir pencere tamamlandıysa onu döner
  func ekle(zaman: TimeInterval, ax: Double, ay: Double, az: Double) -> Pencere? {
    if let son = sonZaman, zaman <= son { return nil }
    let bosluk = sonZaman.map { zaman - $0 } ?? .infinity
    sonZaman = zaman

    // Yerçekimi kestirimi bu örnekten önceki haliyle çıkarılır (darbe kestirime karışmasın)
    var tetikledi = false
    if let y = yercekimi, bosluk <= 1 {
      let dx = ax - y.0, dy = ay - y.1, dz = az - y.2
      tetikledi = (dx * dx + dy * dy + dz * dz).squareRoot() >= esik
      let a = bosluk / (1 + bosluk)
      yercekimi = (y.0 + a * dx, y.1 + a * dy, y.2 + a * dz)
    } else {
      yercekimi = (ax, ay, az)
    }

    ornekler.append(Ornek(zaman: zaman, ax: ax, ay: ay, az: az))
    let enEski = zaman - oncesi - sonrasi - 0.5
    while bas < ornekler.count && ornekler[bas].zaman < enEski { bas += 1 }
    if bas > 512 && bas * 2 > ornekler.count {
      ornekler.removeFirst(bas)
      bas = 0
    }

    var cikan: Pencere?
    if let t = tetik, zaman >= t + sonrasi {
      cikan = pencere(t)
      tetik = nil
    }
    // Toplanırken gelen ön tetik aynı pencereye katılır
    if tetikledi && tetik == nil { tetik = zaman }
    return cikan
  }

  private func pencere(_ t: TimeInterval) -> Pencere {
    var duz: [Double] = []
    for o in ornekler[bas...] where o.zaman >= t - oncesi && o.zaman <= t + sonrasi {
      duz.append((o.zaman - t) * 1000)
      duz.append(o.ax)
      duz.append(o.ay)
      duz.append(o.az)
    }
    return Pencere(tetik: t, ornekler: duz)
  }
}
