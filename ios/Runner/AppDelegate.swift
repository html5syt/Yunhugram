import AVFoundation
import Flutter
import Photos
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var cameraPlugin: IosCameraPreviewPlugin?
  private var incomingCallPlugin: IosIncomingCallPlugin?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    let registry = engineBridge.pluginRegistry
    GeneratedPluginRegistrant.register(with: registry)

    if let registrar = registry.registrar(forPlugin: "YunhugramGallery") {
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

    if let camRegistrar = registry.registrar(forPlugin: "YunhugramCamera") {
      let plugin = IosCameraPreviewPlugin(textures: camRegistrar.textures())
      cameraPlugin = plugin
      FlutterMethodChannel(name: "yunhugram/camera", binaryMessenger: camRegistrar.messenger())
        .setMethodCallHandler { [weak plugin] call, result in
          plugin?.handle(call: call, result: result)
        }
    }

    if let callRegistrar = registry.registrar(forPlugin: "YunhugramIncomingCall") {
      let callChannel = FlutterMethodChannel(
        name: "yunhugram/incoming_call",
        binaryMessenger: callRegistrar.messenger()
      )
      let plugin = IosIncomingCallPlugin(channel: callChannel)
      incomingCallPlugin = plugin
      callChannel.setMethodCallHandler { [weak plugin] call, result in
        plugin?.handle(call: call, result: result)
      }
    }
  }
}

/// iOS 附件面板实时相机预览与拍照插件，自动申请相机权限并通过纹理输出画面。
final class IosCameraPreviewPlugin: NSObject,
  FlutterTexture,
  AVCaptureVideoDataOutputSampleBufferDelegate,
  AVCapturePhotoCaptureDelegate
{
  private let textures: FlutterTextureRegistry
  private let sessionQueue = DispatchQueue(label: "com.html5syt.yunhugram.camera")
  private let bufferLock = NSLock()

  private var session: AVCaptureSession?
  private var photoOutput: AVCapturePhotoOutput?
  private var textureId: Int64 = -1
  private var latestPixelBuffer: CVPixelBuffer?
  private var pendingCaptureResult: FlutterResult?

  init(textures: FlutterTextureRegistry) {
    self.textures = textures
    super.init()
  }

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      let args = call.arguments as? [String: Any]
      let deviceIndex = args?["deviceIndex"] as? Int ?? 0
      startWithPermission(deviceIndex: deviceIndex, result: result)
    case "capturePhoto":
      capturePhoto(result: result)
    case "stop":
      stopSession()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startWithPermission(deviceIndex: Int, result: @escaping FlutterResult) {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      startSession(deviceIndex: deviceIndex, result: result)
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        DispatchQueue.main.async {
          guard let self = self else {
            result(["ok": false])
            return
          }
          if granted {
            self.startSession(deviceIndex: deviceIndex, result: result)
          } else {
            result(["ok": false, "denied": true])
          }
        }
      }
    default:
      result(["ok": false, "denied": true])
    }
  }

  private func startSession(deviceIndex: Int, result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self else { return }
      self.stopSessionLocked()

      let preferredPosition: AVCaptureDevice.Position = deviceIndex == 1 ? .front : .back
      let discovery = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInWideAngleCamera],
        mediaType: .video,
        position: .unspecified
      )
      let devices = discovery.devices
      guard let device = devices.first(where: { $0.position == preferredPosition }) ?? devices.first,
        let input = try? AVCaptureDeviceInput(device: device)
      else {
        DispatchQueue.main.async { result(["ok": false]) }
        return
      }

      let captureSession = AVCaptureSession()
      captureSession.beginConfiguration()
      captureSession.sessionPreset = captureSession.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
      guard captureSession.canAddInput(input) else {
        captureSession.commitConfiguration()
        DispatchQueue.main.async { result(["ok": false]) }
        return
      }
      captureSession.addInput(input)

      let videoOutput = AVCaptureVideoDataOutput()
      videoOutput.videoSettings = [
        kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
      ]
      videoOutput.alwaysDiscardsLateVideoFrames = true
      videoOutput.setSampleBufferDelegate(self, queue: self.sessionQueue)
      guard captureSession.canAddOutput(videoOutput) else {
        captureSession.commitConfiguration()
        DispatchQueue.main.async { result(["ok": false]) }
        return
      }
      captureSession.addOutput(videoOutput)
      if let conn = videoOutput.connection(with: .video), conn.isVideoOrientationSupported {
        conn.videoOrientation = .portrait
        if device.position == .front, conn.isVideoMirroringSupported {
          conn.isVideoMirrored = true
        }
      }

      let photoOut = AVCapturePhotoOutput()
      if captureSession.canAddOutput(photoOut) {
        captureSession.addOutput(photoOut)
        self.photoOutput = photoOut
      }
      captureSession.commitConfiguration()

      let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
      let outW = Int(min(dims.width, dims.height))
      let outH = Int(max(dims.width, dims.height))

      let registeredId = self.textures.register(self)
      self.textureId = registeredId
      self.session = captureSession
      captureSession.startRunning()

      DispatchQueue.main.async {
        result([
          "ok": true,
          "textureId": registeredId,
          "width": outW > 0 ? outW : 720,
          "height": outH > 0 ? outH : 1280,
          "deviceCount": devices.count,
        ])
      }
    }
  }

  private func capturePhoto(result: @escaping FlutterResult) {
    sessionQueue.async { [weak self] in
      guard let self = self, let photoOut = self.photoOutput else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      if let existing = self.pendingCaptureResult {
        DispatchQueue.main.async { existing(nil) }
      }
      self.pendingCaptureResult = result
      let settings = AVCapturePhotoSettings()
      photoOut.capturePhoto(with: settings, delegate: self)
    }
  }

  private func stopSession() {
    sessionQueue.async { [weak self] in
      self?.stopSessionLocked()
    }
  }

  private func stopSessionLocked() {
    if let pending = pendingCaptureResult {
      pendingCaptureResult = nil
      DispatchQueue.main.async { pending(nil) }
    }
    session?.stopRunning()
    session = nil
    photoOutput = nil
    if textureId >= 0 {
      let id = textureId
      textureId = -1
      DispatchQueue.main.async { [textures] in
        textures.unregisterTexture(id)
      }
    }
    bufferLock.lock()
    latestPixelBuffer = nil
    bufferLock.unlock()
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer), textureId >= 0 else { return }
    bufferLock.lock()
    latestPixelBuffer = pixelBuffer
    bufferLock.unlock()
    textures.textureFrameAvailable(textureId)
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    bufferLock.lock()
    defer { bufferLock.unlock() }
    guard let buffer = latestPixelBuffer else { return nil }
    return Unmanaged.passRetained(buffer)
  }

  func photoOutput(
    _ output: AVCapturePhotoOutput,
    didFinishProcessingPhoto photo: AVCapturePhoto,
    error: Error?
  ) {
    let callback = pendingCaptureResult
    pendingCaptureResult = nil
    guard error == nil, let data = photo.fileDataRepresentation() else {
      DispatchQueue.main.async { callback?(nil) }
      return
    }
    let fileURL = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("yunhugram_cam_\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
    do {
      try data.write(to: fileURL)
      DispatchQueue.main.async { callback?(fileURL.path) }
    } catch {
      DispatchQueue.main.async { callback?(nil) }
    }
  }
}


/// iOS 系统通话优先级通知与接听/拒绝回调桥接（iOS 15+ 使用 timeSensitive 通道）。
final class IosIncomingCallPlugin: NSObject, UNUserNotificationCenterDelegate {
  private let channel: FlutterMethodChannel
  private let categoryId = "YUNHUGRAM_INCOMING_CALL"
  private let notifId = "yunhugram_incoming_call_active"
  private var pendingAction: [String: Any]?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    let center = UNUserNotificationCenter.current()
    center.delegate = self
    let accept = UNNotificationAction(
      identifier: "ACCEPT_CALL",
      title: "接听",
      options: [.foreground]
    )
    let decline = UNNotificationAction(
      identifier: "DECLINE_CALL",
      title: "拒绝",
      options: [.destructive]
    )
    let cat = UNNotificationCategory(
      identifier: categoryId,
      actions: [accept, decline],
      intentIdentifiers: [],
      options: [.customDismissAction]
    )
    center.setNotificationCategories([cat])
  }

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "showIncomingCall":
      guard let args = call.arguments as? [String: Any] else {
        result(nil)
        return
      }
      showCallNotification(args: args)
      result(nil)
    case "dismissIncomingCall":
      UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notifId])
      UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notifId])
      result(nil)
    case "consumePendingAction":
      let act = pendingAction
      pendingAction = nil
      result(act)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func showCallNotification(args: [String: Any]) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
      guard granted, let self = self else { return }
      let content = UNMutableNotificationContent()
      let caller = (args["callerName"] as? String) ?? ""
      let title = (args["title"] as? String) ?? ""
      let isVideo = (args["isVideo"] as? Bool) ?? false
      content.title = caller.isEmpty ? title : caller
      content.body = isVideo ? "邀请你加入视频通话" : "邀请你加入语音通话"
      content.categoryIdentifier = self.categoryId
      content.userInfo = args
      if #available(iOS 15.0, *) {
        content.interruptionLevel = .timeSensitive
      }
      if #available(iOS 15.2, *) {
        content.sound = UNNotificationSound.defaultRingtone
      } else {
        content.sound = UNNotificationSound.default
      }
      let req = UNNotificationRequest(identifier: self.notifId, content: content, trigger: nil)
      center.add(req, withCompletionHandler: nil)
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .list])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.notification.request.identifier == notifId {
      var payload = response.notification.request.content.userInfo as? [String: Any] ?? [:]
      let act: String
      switch response.actionIdentifier {
      case "ACCEPT_CALL": act = "accept"
      case "DECLINE_CALL": act = "decline"
      default: act = "open"
      }
      payload["action"] = act
      pendingAction = payload
      DispatchQueue.main.async { [weak self] in
        self?.channel.invokeMethod("onIncomingCallAction", arguments: payload)
      }
    }
    completionHandler()
  }
}
