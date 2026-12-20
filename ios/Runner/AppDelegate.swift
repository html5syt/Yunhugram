import AVFoundation
import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var cameraPlugin: IosCameraPreviewPlugin?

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
