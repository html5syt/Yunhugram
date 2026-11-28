import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)
    guard let registrar = registry.registrar(forPlugin: "YunhugramGallery") else { return }
    FlutterMethodChannel(name: "yunhugram/gallery", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "savePng", let png = call.arguments as? FlutterStandardTypedData else {
          result(FlutterMethodNotImplemented)
          return
        }
        PHPhotoLibrary.shared().performChanges({
          PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png.data, options: nil)
        }) { saved, _ in
          DispatchQueue.main.async {
            result(saved ? nil : FlutterError(code: "save", message: nil, details: nil))
          }
        }
      }
  }
}
