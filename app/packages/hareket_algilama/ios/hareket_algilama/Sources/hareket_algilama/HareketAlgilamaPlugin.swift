import CoreMotion
import Flutter
import UIKit

/// Telefonun hareket algılaması (Core Motion). Konum akışı arka planda açık olduğu için uygulama
/// uyanıkken son etkinlik güncel kalır.
public final class HareketAlgilamaPlugin: NSObject, FlutterPlugin {
  private let yonetici = CMMotionActivityManager()
  private var sonDurum: String?
  private var sonZaman: Date?
  private var calisiyor = false

  /// Araç ve duruş dışındaki durumlar bu süreden sonra güvenilmez sayılır
  private let gecerlilik: TimeInterval = 10 * 60

  public static func register(with registrar: FlutterPluginRegistrar) {
    let kanal = FlutterMethodChannel(name: "net.balkay/hareket_algilama", binaryMessenger: registrar.messenger())
    let eklenti = HareketAlgilamaPlugin()
    registrar.addMethodCallDelegate(eklenti, channel: kanal)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "destekleniyor":
      result(CMMotionActivityManager.isActivityAvailable())
    case "izinVar":
      result(CMMotionActivityManager.authorizationStatus() == .authorized)
    case "izinIste":
      izinIste(result)
    case "baslat":
      baslat()
      result(nil)
    case "durdur":
      durdur()
      result(nil)
    case "son":
      result(son())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Geçmiş bir sorgu sistemin izin penceresini açar
  private func izinIste(_ result: @escaping FlutterResult) {
    guard CMMotionActivityManager.isActivityAvailable() else {
      result(false)
      return
    }
    guard CMMotionActivityManager.authorizationStatus() == .notDetermined else {
      result(CMMotionActivityManager.authorizationStatus() == .authorized)
      return
    }
    let simdi = Date()
    yonetici.queryActivityStarting(from: simdi.addingTimeInterval(-60), to: simdi, to: .main) { _, _ in
      result(CMMotionActivityManager.authorizationStatus() == .authorized)
    }
  }

  private func baslat() {
    guard !calisiyor, CMMotionActivityManager.isActivityAvailable(),
      CMMotionActivityManager.authorizationStatus() == .authorized
    else { return }
    calisiyor = true
    yonetici.startActivityUpdates(to: .main) { [weak self] etkinlik in
      guard let self = self, let e = etkinlik, e.confidence != .low else { return }
      let ad: String?
      if e.automotive {
        ad = "driving"
      } else if e.cycling {
        ad = "cycling"
      } else if e.running {
        ad = "running"
      } else if e.walking {
        ad = "walking"
      } else if e.stationary {
        ad = "still"
      } else {
        ad = nil
      }
      if let ad = ad {
        self.sonDurum = ad
        self.sonZaman = e.startDate
      }
    }
  }

  private func durdur() {
    yonetici.stopActivityUpdates()
    calisiyor = false
    sonDurum = nil
    sonZaman = nil
  }

  private func son() -> String? {
    guard let durum = sonDurum, let zaman = sonZaman else { return nil }
    if durum != "driving" && durum != "still" && Date().timeIntervalSince(zaman) > gecerlilik {
      return nil
    }
    return durum
  }
}
