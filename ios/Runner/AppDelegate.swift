import Flutter
import UIKit

// NO VERIFICADO: no se puede compilar iOS en esta Mac (Xcode 14.2 máx.). Revisar en un Mac con Xcode
// reciente antes de publicar.
@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  /// Capa opaca de marca que tapa la vista previa de la app en el selector de apps (privacidad).
  private var capaPrivacidad: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // Canal `dentapp/respaldo`: excluye un directorio de los respaldos de iCloud y del iPhone.
    if let controller = window?.rootViewController as? FlutterViewController {
      let canal = FlutterMethodChannel(name: "dentapp/respaldo", binaryMessenger: controller.binaryMessenger)
      canal.setMethodCallHandler { (call, result) in
        guard call.method == "excluir",
              let args = call.arguments as? [String: Any],
              let ruta = args["ruta"] as? String else {
          result(FlutterMethodNotImplemented)
          return
        }
        var url = URL(fileURLWithPath: ruta)
        var valores = URLResourceValues()
        valores.isExcludedFromBackup = true
        do {
          try url.setResourceValues(valores)
          result(true)
        } catch {
          result(false)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    if capaPrivacidad == nil, let ventana = window {
      let capa = UIView(frame: ventana.bounds)
      // Fondo de marca #F4F8F8.
      capa.backgroundColor = UIColor(red: 244.0 / 255.0, green: 248.0 / 255.0, blue: 248.0 / 255.0, alpha: 1.0)
      capa.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      ventana.addSubview(capa)
      capaPrivacidad = capa
    }
    super.applicationWillResignActive(application)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    capaPrivacidad?.removeFromSuperview()
    capaPrivacidad = nil
    super.applicationDidBecomeActive(application)
  }
}
