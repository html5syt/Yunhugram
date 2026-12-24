import Cocoa
import CoreMedia
import CoreVideo
import Darwin
import FlutterMacOS
import VideoToolbox

class MainFlutterWindow: NSWindow {
  private var rtmpBridge: AppleRtmpBridge?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let bridge = AppleRtmpBridge()
    rtmpBridge = bridge
    FlutterMethodChannel(
      name: "yunhugram/live_native",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    ).setMethodCallHandler { [weak bridge] call, result in
      bridge?.handle(call: call, result: result)
    }

    super.awakeFromNib()
  }

  override func close() {
    rtmpBridge?.stop()
    super.close()
  }
}

/// Apple 平台（macOS / iOS）原生 RTMP 硬件解码与 WebRTC 自定义轨道直通桥接器：
/// - 经回环 TCP 分离接收 Rust 转发的 Annex-B 视频（H.264 / HEVC）与 48kHz PCM 音频；
/// - 使用 VideoToolbox 硬件解码为 NV12 CVPixelBuffer，直接推入 RTCVideoSource，无需劫持摄像头或采集窗口；
/// - 音频直接经 AudioManager.capturePostProcessingAdapter 混入上行 WebRTC 音轨。
final class AppleRtmpBridge: NSObject {
  private static let audioRate = 48000
  private static let ringCapacity = 16384
  private static let prebufferSamples = 960
  private static let maxBufferedSamples = 4800

  private let stateLock = NSLock()
  private let audioLock = NSLock()

  private var running = false
  private var wantVideo = true
  private var suppressMic = false
  private var targetSampleRate = 48000

  private var audioFd: Int32 = -1
  private var videoFd: Int32 = -1
  private var audioThread: Thread?
  private var videoThread: Thread?

  private var audioRing = [Int16](repeating: 0, count: ringCapacity)
  private var readPos = 0
  private var writePos = 0
  private var ringCount = 0
  private var primed = false
  private var lastSample: Float = 0

  private var activeStreamId = ""
  private var activeVideoTrackId = ""
  private var activeAudioTrackId = ""
  private var activeVideoSource: NSObject?
  private var audioAdapter: NSObject?

  private var vtSession: VTDecompressionSession?
  private var formatDesc: CMVideoFormatDescription?
  private var activeCodecKind: UInt8 = 0
  private var cachedVps: Data?
  private var cachedSps: Data?
  private var cachedPps: Data?

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startRtmpBridge":
      let args = call.arguments as? [String: Any] ?? [:]
      let port = (args["port"] as? NSNumber)?.intValue ?? 0
      let chatId = args["chatId"] as? String ?? ""
      let audioOnly = args["audioOnly"] as? Bool ?? false
      let wv = (args["wantVideo"] as? Bool) ?? !audioOnly
      let wa = (args["wantAudio"] as? Bool) ?? true
      let muteMic = args["suppressMic"] as? Bool ?? false
      result(start(port: port, chatId: chatId, enableVideo: wv, enableAudio: wa, muteMic: muteMic))
    case "setRtmpSuppressMic":
      let args = call.arguments as? [String: Any] ?? [:]
      suppressMic = args["suppress"] as? Bool ?? false
      result(nil)
    case "stopRtmpBridge":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func start(
    port: Int,
    chatId: String,
    enableVideo: Bool,
    enableAudio: Bool,
    muteMic: Bool
  ) -> [String: String] {
    guard port > 0, port <= 65535, !chatId.isEmpty, (enableVideo || enableAudio) else {
      return [:]
    }
    stop()
    stateLock.lock()
    running = true
    wantVideo = enableVideo
    suppressMic = muteMic
    stateLock.unlock()

    resetAudioRing()

    let info = createDirectWebRtcStream(port: port, enableVideo: enableVideo, enableAudio: enableAudio)
    if info.isEmpty {
      stateLock.lock()
      running = false
      stateLock.unlock()
      return [:]
    }

    if enableAudio {
      attachAudioProcessor()
      let t = Thread { [weak self] in
        self?.runAudioLoop(port: UInt16(port), chatId: chatId)
      }
      t.name = "YunhugramRtmpAudio"
      audioThread = t
      t.start()
    }

    if enableVideo && activeVideoSource != nil {
      let t = Thread { [weak self] in
        self?.runVideoLoop(port: UInt16(port), chatId: chatId)
      }
      t.name = "YunhugramRtmpVideo"
      videoThread = t
      t.start()
    }
    return info
  }

  func stop() {
    stateLock.lock()
    running = false
    let aFd = audioFd
    let vFd = videoFd
    audioFd = -1
    videoFd = -1
    stateLock.unlock()

    if aFd >= 0 {
      _ = Darwin.shutdown(aFd, SHUT_RDWR)
      _ = Darwin.close(aFd)
    }
    if vFd >= 0 {
      _ = Darwin.shutdown(vFd, SHUT_RDWR)
      _ = Darwin.close(vFd)
    }
    audioThread = nil
    videoThread = nil

    detachAudioProcessor()
    releaseDecoder()
    releaseDirectWebRtcStream()
    resetAudioRing()
  }

  private func isRunning() -> Bool {
    stateLock.lock()
    let r = running
    stateLock.unlock()
    return r
  }

  private func resetAudioRing() {
    audioLock.lock()
    readPos = 0
    writePos = 0
    ringCount = 0
    primed = false
    lastSample = 0
    audioLock.unlock()
  }

  private static func resolveObjcClass(_ names: [String]) -> NSObject.Type? {
    for n in names {
      if let cls = NSClassFromString(n) as? NSObject.Type {
        return cls
      }
    }
    return nil
  }

  private func createDirectWebRtcStream(
    port: Int,
    enableVideo: Bool,
    enableAudio: Bool
  ) -> [String: String] {
    guard let pluginCls = Self.resolveObjcClass(["FlutterWebRTCPlugin"]),
          let sharedSel = Optional(NSSelectorFromString("sharedSingleton")),
          pluginCls.responds(to: sharedSel),
          let pluginObj = pluginCls.perform(sharedSel)?.takeUnretainedValue() as? NSObject,
          let factory = pluginObj.value(forKey: "peerConnectionFactory") as? NSObject,
          let localStreams = pluginObj.value(forKey: "localStreams") as? NSMutableDictionary,
          let localTracks = pluginObj.value(forKey: "localTracks") as? NSMutableDictionary
    else {
      return [:]
    }

    let suffix = "\(Int64(Date().timeIntervalSince1970 * 1000))_\(port)"
    let streamId = "rtmp_stream_\(suffix)"
    let streamSel = NSSelectorFromString("mediaStreamWithStreamId:")
    guard factory.responds(to: streamSel),
          let stream = factory.perform(streamSel, with: streamId as NSString)?.takeUnretainedValue() as? NSObject
    else {
      return [:]
    }

    var vTrackId = ""
    var aTrackId = ""

    if enableVideo {
      let vsSel = NSSelectorFromString("videoSource")
      let vtSel = NSSelectorFromString("videoTrackWithSource:trackId:")
      let addVSel = NSSelectorFromString("addVideoTrack:")
      if factory.responds(to: vsSel),
         factory.responds(to: vtSel),
         stream.responds(to: addVSel),
         let videoSource = factory.perform(vsSel)?.takeUnretainedValue() as? NSObject
      {
        let tid = "rtmp_video_\(suffix)"
        if let vTrack = factory.perform(vtSel, with: videoSource, with: tid as NSString)?.takeUnretainedValue() as? NSObject {
          vTrack.setValue(true, forKey: "isEnabled")
          _ = stream.perform(addVSel, with: vTrack)
          if let lvtCls = Self.resolveObjcClass(["LocalVideoTrack"]) {
            let allocSel = NSSelectorFromString("alloc")
            let initSel = NSSelectorFromString("initWithTrack:")
            if let raw = lvtCls.perform(allocSel)?.takeRetainedValue() as? NSObject,
               raw.responds(to: initSel),
               let localTrack = raw.perform(initSel, with: vTrack)?.takeRetainedValue() as? NSObject
            {
              localTracks.setObject(localTrack, forKey: tid as NSString)
              activeVideoSource = videoSource
              vTrackId = tid
            }
          }
        }
      }
    }

    if enableAudio {
      let asSel = NSSelectorFromString("audioSourceWithConstraints:")
      let atSel = NSSelectorFromString("audioTrackWithSource:trackId:")
      let addASel = NSSelectorFromString("addAudioTrack:")
      if factory.responds(to: asSel),
         factory.responds(to: atSel),
         stream.responds(to: addASel),
         let mcCls = Self.resolveObjcClass(["RTCMediaConstraints", "LKRTCMediaConstraints"])
      {
        let allocSel = NSSelectorFromString("alloc")
        let initSel = NSSelectorFromString("initWithMandatoryConstraints:optionalConstraints:")
        if let rawMc = mcCls.perform(allocSel)?.takeRetainedValue() as? NSObject,
           rawMc.responds(to: initSel),
           let mc = rawMc.perform(initSel, with: nil, with: nil)?.takeRetainedValue() as? NSObject,
           let audioSource = factory.perform(asSel, with: mc)?.takeUnretainedValue() as? NSObject
        {
          let tid = "rtmp_audio_\(suffix)"
          if let aTrack = factory.perform(atSel, with: audioSource, with: tid as NSString)?.takeUnretainedValue() as? NSObject {
            aTrack.setValue(true, forKey: "isEnabled")
            _ = stream.perform(addASel, with: aTrack)
            if let latCls = Self.resolveObjcClass(["LocalAudioTrack"]) {
              let latInitSel = NSSelectorFromString("initWithTrack:")
              if let rawLat = latCls.perform(allocSel)?.takeRetainedValue() as? NSObject,
                 rawLat.responds(to: latInitSel),
                 let localTrack = rawLat.perform(latInitSel, with: aTrack)?.takeRetainedValue() as? NSObject
              {
                localTracks.setObject(localTrack, forKey: tid as NSString)
                aTrackId = tid
              }
            }
          }
        }
      }
    }

    if vTrackId.isEmpty && aTrackId.isEmpty {
      return [:]
    }

    localStreams.setObject(stream, forKey: streamId as NSString)
    activeStreamId = streamId
    activeVideoTrackId = vTrackId
    activeAudioTrackId = aTrackId
    return [
      "streamId": streamId,
      "videoTrackId": vTrackId,
      "audioTrackId": aTrackId,
    ]
  }

  private func releaseDirectWebRtcStream() {
    let streamId = activeStreamId
    let vId = activeVideoTrackId
    let aId = activeAudioTrackId
    activeStreamId = ""
    activeVideoTrackId = ""
    activeAudioTrackId = ""
    activeVideoSource = nil

    guard let pluginCls = Self.resolveObjcClass(["FlutterWebRTCPlugin"]),
          let sharedSel = Optional(NSSelectorFromString("sharedSingleton")),
          pluginCls.responds(to: sharedSel),
          let pluginObj = pluginCls.perform(sharedSel)?.takeUnretainedValue() as? NSObject
    else {
      return
    }
    if let localStreams = pluginObj.value(forKey: "localStreams") as? NSMutableDictionary,
       !streamId.isEmpty
    {
      localStreams.removeObject(forKey: streamId as NSString)
    }
    if let localTracks = pluginObj.value(forKey: "localTracks") as? NSMutableDictionary {
      if !vId.isEmpty { localTracks.removeObject(forKey: vId as NSString) }
      if !aId.isEmpty { localTracks.removeObject(forKey: aId as NSString) }
    }
  }

  private func connectLoopback(port: UInt16, hello: String, rcvBuf: Int32) -> Int32 {
    let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0 { return -1 }

    var nodelay: Int32 = 1
    _ = Darwin.setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &nodelay, socklen_t(MemoryLayout<Int32>.size))
    var bufSize = rcvBuf
    _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &bufSize, socklen_t(MemoryLayout<Int32>.size))

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = port.bigEndian
    _ = "127.0.0.1".withCString { inet_pton(AF_INET, $0, &addr.sin_addr) }

    let connected = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if connected != 0 {
      _ = Darwin.close(fd)
      return -1
    }
    let helloBytes = Array(hello.utf8)
    let sent = helloBytes.withUnsafeBytes { ptr in
      Darwin.send(fd, ptr.baseAddress, ptr.count, 0)
    }
    if sent < 0 {
      _ = Darwin.close(fd)
      return -1
    }
    return fd
  }

  private func recvExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
    if buffer.count < count {
      buffer = [UInt8](repeating: 0, count: count)
    }
    var got = 0
    return buffer.withUnsafeMutableBytes { raw in
      guard let base = raw.baseAddress else { return false }
      while got < count {
        let n = Darwin.recv(fd, base.advanced(by: got), count - got, 0)
        if n <= 0 { return false }
        got += n
      }
      return true
    }
  }

  private func readU32LE(_ buf: [UInt8], _ off: Int) -> UInt32 {
    UInt32(buf[off]) |
      (UInt32(buf[off + 1]) << 8) |
      (UInt32(buf[off + 2]) << 16) |
      (UInt32(buf[off + 3]) << 24)
  }

  private func runAudioLoop(port: UInt16, chatId: String) {
    let fd = connectLoopback(port: port, hello: "\(chatId) audio\n", rcvBuf: 1024 * 1024)
    if fd < 0 { return }
    stateLock.lock()
    audioFd = fd
    stateLock.unlock()

    var hdr = [UInt8](repeating: 0, count: 14)
    var body = [UInt8]()
    while isRunning() {
      guard recvExact(fd: fd, into: &hdr, count: 14), hdr[0] == 0x59 else { break }
      let kind = hdr[1]
      let ch = Int(readU32LE(hdr, 6))
      let len = Int(readU32LE(hdr, 10))
      if len <= 0 || len > 8 * 1024 * 1024 { break }
      guard recvExact(fd: fd, into: &body, count: len) else { break }
      if kind == 2 {
        pushAudioPcm(body, len: len, channels: ch == 1 ? 1 : 2)
      }
    }

    stateLock.lock()
    if audioFd == fd { audioFd = -1 }
    stateLock.unlock()
    _ = Darwin.close(fd)
  }

  private func runVideoLoop(port: UInt16, chatId: String) {
    let fd = connectLoopback(port: port, hello: "\(chatId) video\n", rcvBuf: 4 * 1024 * 1024)
    if fd < 0 { return }
    stateLock.lock()
    videoFd = fd
    stateLock.unlock()

    var hdr = [UInt8](repeating: 0, count: 14)
    var body = [UInt8]()
    while isRunning() {
      guard recvExact(fd: fd, into: &hdr, count: 14), hdr[0] == 0x59 else { break }
      let kind = hdr[1]
      let len = Int(readU32LE(hdr, 10))
      if len <= 0 || len > 32 * 1024 * 1024 { break }
      guard recvExact(fd: fd, into: &body, count: len) else { break }
      if (kind == 3 || kind == 4) && wantVideo {
        decodeAnnexB(codecKind: kind, data: body, length: len)
      }
    }

    releaseDecoder()
    stateLock.lock()
    if videoFd == fd { videoFd = -1 }
    stateLock.unlock()
    _ = Darwin.close(fd)
  }

  private func splitAnnexBNals(_ data: [UInt8], length: Int) -> [Data] {
    var nals: [Data] = []
    var i = 0
    var nalStart = -1
    while i < length {
      var scLen = 0
      if i + 3 < length && data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 0 && data[i + 3] == 1 {
        scLen = 4
      } else if i + 2 < length && data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
        scLen = 3
      }
      if scLen > 0 {
        if nalStart >= 0 && i > nalStart {
          nals.append(Data(data[nalStart..<i]))
        }
        i += scLen
        nalStart = i
      } else {
        i += 1
      }
    }
    if nalStart >= 0 && length > nalStart {
      nals.append(Data(data[nalStart..<length]))
    }
    return nals
  }

  private func decodeAnnexB(codecKind: UInt8, data: [UInt8], length: Int) {
    if codecKind != activeCodecKind {
      releaseDecoder()
      activeCodecKind = codecKind
    }
    let nals = splitAnnexBNals(data, length: length)
    var slices: [Data] = []
    var paramsChanged = false

    for nal in nals {
      guard !nal.isEmpty else { continue }
      if codecKind == 4 {
        let t = (nal[0] >> 1) & 0x3f
        if t == 32 {
          if cachedVps != nal { cachedVps = nal; paramsChanged = true }
        } else if t == 33 {
          if cachedSps != nal { cachedSps = nal; paramsChanged = true }
        } else if t == 34 {
          if cachedPps != nal { cachedPps = nal; paramsChanged = true }
        } else if t <= 31 {
          slices.append(nal)
        }
      } else {
        let t = nal[0] & 0x1f
        if t == 7 {
          if cachedSps != nal { cachedSps = nal; paramsChanged = true }
        } else if t == 8 {
          if cachedPps != nal { cachedPps = nal; paramsChanged = true }
        } else if t >= 1 && t <= 5 {
          slices.append(nal)
        }
      }
    }

    if paramsChanged || vtSession == nil {
      rebuildVtSession(codecKind: codecKind)
    }
    guard let session = vtSession, let desc = formatDesc, !slices.isEmpty else { return }

    var avcc = Data()
    for s in slices {
      var lenBE = UInt32(s.count).bigEndian
      withUnsafeBytes(of: &lenBE) { avcc.append(contentsOf: $0) }
      avcc.append(s)
    }

    var blockBuf: CMBlockBuffer?
    let status = avcc.withUnsafeBytes { raw -> OSStatus in
      guard let base = raw.baseAddress else { return -1 }
      var bb: CMBlockBuffer?
      let st = CMBlockBufferCreateWithMemoryBlock(
        allocator: kCFAllocatorDefault,
        memoryBlock: nil,
        blockLength: avcc.count,
        blockAllocator: kCFAllocatorDefault,
        customBlockSource: nil,
        offsetToData: 0,
        dataLength: avcc.count,
        flags: 0,
        blockBufferOut: &bb
      )
      guard st == kCMBlockBufferNoErr, let outBb = bb else { return st }
      let rep = CMBlockBufferReplaceDataBytes(
        with: base,
        blockBuffer: outBb,
        offsetIntoDestination: 0,
        dataLength: avcc.count
      )
      if rep == kCMBlockBufferNoErr {
        blockBuf = outBb
      }
      return rep
    }
    guard status == kCMBlockBufferNoErr, let bb = blockBuf else { return }

    var sampleSize = avcc.count
    var timing = CMSampleTimingInfo(
      duration: .invalid,
      presentationTimeStamp: CMTime(value: Int64(DispatchTime.now().uptimeNanoseconds / 1000), timescale: 1_000_000),
      decodeTimeStamp: .invalid
    )
    var sampleBuf: CMSampleBuffer?
    let sStatus = CMSampleBufferCreateReady(
      allocator: kCFAllocatorDefault,
      dataBuffer: bb,
      formatDescription: desc,
      sampleCount: 1,
      sampleTimingEntryCount: 1,
      sampleTimingArray: &timing,
      sampleSizeEntryCount: 1,
      sampleSizeArray: &sampleSize,
      sampleBufferOut: &sampleBuf
    )
    guard sStatus == noErr, let sb = sampleBuf else { return }

    var infoFlags = VTDecodeInfoFlags()
    _ = VTDecompressionSessionDecodeFrame(
      session,
      sampleBuffer: sb,
      flags: [._EnableAsynchronousDecompression],
      frameRefcon: nil,
      infoFlagsOut: &infoFlags
    )
  }

  private func rebuildVtSession(codecKind: UInt8) {
    if let old = vtSession {
      VTDecompressionSessionInvalidate(old)
      vtSession = nil
    }
    formatDesc = nil

    var newDesc: CMVideoFormatDescription?
    if codecKind == 4 {
      guard let vps = cachedVps, let sps = cachedSps, let pps = cachedPps else { return }
      let sets = [vps, sps, pps]
      let sizes = sets.map { $0.count }
      _ = vps.withUnsafeBytes { vp in
        sps.withUnsafeBytes { sp in
          pps.withUnsafeBytes { pp in
            var ptrs: [UnsafePointer<UInt8>] = [
              vp.baseAddress!.assumingMemoryBound(to: UInt8.self),
              sp.baseAddress!.assumingMemoryBound(to: UInt8.self),
              pp.baseAddress!.assumingMemoryBound(to: UInt8.self),
            ]
            return sizes.withUnsafeBufferPointer { sz in
              CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: 3,
                parameterSetPointers: &ptrs,
                parameterSetSizes: sz.baseAddress!,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &newDesc
              )
            }
          }
        }
      }
    } else {
      guard let sps = cachedSps, let pps = cachedPps else { return }
      let sizes = [sps.count, pps.count]
      _ = sps.withUnsafeBytes { sp in
        pps.withUnsafeBytes { pp in
          var ptrs: [UnsafePointer<UInt8>] = [
            sp.baseAddress!.assumingMemoryBound(to: UInt8.self),
            pp.baseAddress!.assumingMemoryBound(to: UInt8.self),
          ]
          return sizes.withUnsafeBufferPointer { sz in
            CMVideoFormatDescriptionCreateFromH264ParameterSets(
              allocator: kCFAllocatorDefault,
              parameterSetCount: 2,
              parameterSetPointers: &ptrs,
              parameterSetSizes: sz.baseAddress!,
              nalUnitHeaderLength: 4,
              formatDescriptionOut: &newDesc
            )
          }
        }
      }
    }

    guard let desc = newDesc else { return }
    formatDesc = desc

    let attrs: [CFString: Any] = [
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    ]
    var cbRecord = VTDecompressionOutputCallbackRecord(
      decompressionOutputCallback: { refcon, _, status, _, imageBuffer, _, _ in
        guard status == noErr, let refcon = refcon, let pixelBuf = imageBuffer else { return }
        let bridge = Unmanaged<AppleRtmpBridge>.fromOpaque(refcon).takeUnretainedValue()
        bridge.pushDecodedPixelBuffer(pixelBuf)
      },
      decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
    )

    var session: VTDecompressionSession?
    let st = VTDecompressionSessionCreate(
      allocator: kCFAllocatorDefault,
      formatDescription: desc,
      decoderSpecification: nil,
      imageBufferAttributes: attrs as CFDictionary,
      outputCallback: &cbRecord,
      decompressionSessionOut: &session
    )
    if st == noErr, let s = session {
      VTSessionSetProperty(s, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
      vtSession = s
    }
  }

  private func releaseDecoder() {
    if let s = vtSession {
      VTDecompressionSessionInvalidate(s)
      vtSession = nil
    }
    formatDesc = nil
    cachedVps = nil
    cachedSps = nil
    cachedPps = nil
    activeCodecKind = 0
  }

  private func pushDecodedPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
    guard isRunning(), let videoSource = activeVideoSource else { return }
    guard let cvBufCls = Self.resolveObjcClass(["RTCCVPixelBuffer", "LKRTCCVPixelBuffer"]),
          let frameCls = Self.resolveObjcClass(["RTCVideoFrame", "LKRTCVideoFrame"])
    else {
      return
    }
    let allocSel = NSSelectorFromString("alloc")
    let initPixSel = NSSelectorFromString("initWithPixelBuffer:")
    guard let rawBuf = cvBufCls.perform(allocSel)?.takeRetainedValue() as? NSObject,
          rawBuf.responds(to: initPixSel)
    else { return }

    typealias InitPixelFn = @convention(c) (AnyObject, Selector, CVPixelBuffer) -> AnyObject?
    let impPix = rawBuf.method(for: initPixSel)
    let fnPix = unsafeBitCast(impPix, to: InitPixelFn.self)
    guard let rtcBuf = fnPix(rawBuf, initPixSel, pixelBuffer) else { return }

    let initFrameSel = NSSelectorFromString("initWithBuffer:rotation:timeStampNs:")
    guard let rawFrame = frameCls.perform(allocSel)?.takeRetainedValue() as? NSObject,
          rawFrame.responds(to: initFrameSel)
    else { return }

    typealias InitFrameFn = @convention(c) (AnyObject, Selector, AnyObject, Int, Int64) -> AnyObject?
    let impFrame = rawFrame.method(for: initFrameSel)
    let fnFrame = unsafeBitCast(impFrame, to: InitFrameFn.self)
    let tsNs = Int64(DispatchTime.now().uptimeNanoseconds)
    guard let rtcFrame = fnFrame(rawFrame, initFrameSel, rtcBuf, 0, tsNs) else { return }

    let capSel = NSSelectorFromString("capturer:didCaptureVideoFrame:")
    if videoSource.responds(to: capSel) {
      _ = videoSource.perform(capSel, with: nil, with: rtcFrame)
    }
  }

  private func attachAudioProcessor() {
    guard let amCls = Self.resolveObjcClass(["AudioManager"]),
          let sharedSel = Optional(NSSelectorFromString("sharedInstance")),
          amCls.responds(to: sharedSel),
          let am = amCls.perform(sharedSel)?.takeUnretainedValue() as? NSObject,
          let adapter = am.value(forKey: "capturePostProcessingAdapter") as? NSObject
    else { return }
    let addSel = NSSelectorFromString("addProcessing:")
    if adapter.responds(to: addSel) {
      _ = adapter.perform(addSel, with: self)
      audioAdapter = adapter
    }
  }

  private func detachAudioProcessor() {
    guard let adapter = audioAdapter else { return }
    audioAdapter = nil
    let remSel = NSSelectorFromString("removeProcessing:")
    if adapter.responds(to: remSel) {
      _ = adapter.perform(remSel, with: self)
    }
  }

  @objc func audioProcessingInitializeWithSampleRate(_ sampleRateHz: Int, channels: Int) {
    if sampleRateHz >= 8000 {
      targetSampleRate = sampleRateHz
    }
  }

  @objc func audioProcessingRelease() {}

  @objc func audioProcessingProcess(_ audioBuffer: AnyObject) {
    guard isRunning(), let obj = audioBuffer as? NSObject else { return }
    let frames = (obj.value(forKey: "frames") as? NSNumber)?.intValue ?? 0
    let channels = (obj.value(forKey: "channels") as? NSNumber)?.intValue ?? 0
    guard frames > 0, channels > 0 else { return }
    let rawSel = NSSelectorFromString("rawBufferForChannel:")
    guard obj.responds(to: rawSel) else { return }

    typealias RawBufFn = @convention(c) (AnyObject, Selector, Int) -> UnsafeMutablePointer<Float>?
    let fn = unsafeBitCast(obj.method(for: rawSel), to: RawBufFn.self)
    let rtmpPcm = popResampledAudio(outFrames: frames, outRate: targetSampleRate)
    let muteMic = suppressMic

    for ch in 0..<channels {
      guard let ptr = fn(obj, rawSel, ch) else { continue }
      for i in 0..<frames {
        let mic: Float = muteMic ? 0 : ptr[i]
        let mixed = max(-32768.0, min(32767.0, mic + Float(rtmpPcm[i])))
        ptr[i] = mixed
      }
    }
  }

  private func pushAudioPcm(_ bytes: [UInt8], len: Int, channels: Int) {
    let frames = len / (2 * channels)
    if frames <= 0 { return }
    audioLock.lock()
    defer { audioLock.unlock() }
    for i in 0..<frames {
      let off = i * 2 * channels
      let s0 = Int16(bitPattern: UInt16(bytes[off]) | (UInt16(bytes[off + 1]) << 8))
      let sample: Int16
      if channels == 1 {
        sample = s0
      } else {
        let s1 = Int16(bitPattern: UInt16(bytes[off + 2]) | (UInt16(bytes[off + 3]) << 8))
        sample = Int16((Int(s0) + Int(s1)) >> 1)
      }
      if ringCount == Self.ringCapacity {
        readPos = (readPos + 1) % Self.ringCapacity
        ringCount -= 1
      }
      audioRing[writePos] = sample
      writePos = (writePos + 1) % Self.ringCapacity
      ringCount += 1
    }
    if ringCount > Self.maxBufferedSamples {
      let drop = ringCount - Self.prebufferSamples
      readPos = (readPos + drop) % Self.ringCapacity
      ringCount -= drop
    }
    if !primed && ringCount >= Self.prebufferSamples {
      primed = true
    }
  }

  private func popResampledAudio(outFrames: Int, outRate: Int) -> [Int16] {
    var out = [Int16](repeating: 0, count: outFrames)
    let safeRate = outRate >= 8000 ? outRate : Self.audioRate
    let srcFrames = max(1, (outFrames * Self.audioRate) / safeRate)
    var src = [Int16](repeating: 0, count: srcFrames)
    var available = 0

    audioLock.lock()
    if !primed {
      audioLock.unlock()
      return out
    }
    if ringCount < srcFrames {
      available = ringCount
      primed = false
    } else {
      available = srcFrames
    }
    for i in 0..<available {
      src[i] = audioRing[readPos]
      readPos = (readPos + 1) % Self.ringCapacity
    }
    ringCount -= available
    audioLock.unlock()

    if available == 0 {
      var tail = lastSample
      for i in 0..<min(outFrames, 24) {
        tail *= 0.85
        out[i] = Int16(tail.rounded())
      }
      lastSample = 0
      return out
    }

    if safeRate == Self.audioRate {
      let copy = min(available, outFrames)
      for i in 0..<copy { out[i] = src[i] }
      lastSample = Float(out[outFrames - 1])
      return out
    }

    let step = Double(Self.audioRate) / Double(safeRate)
    for i in 0..<outFrames {
      let pos = Double(i) * step
      let idx = Int(pos)
      if idx >= available { break }
      let next = min(idx + 1, available - 1)
      let frac = pos - Double(idx)
      let val = Double(src[idx]) * (1.0 - frac) + Double(src[next]) * frac
      out[i] = Int16(max(-32768.0, min(32767.0, val.rounded())))
    }
    lastSample = Float(out[outFrames - 1])
    return out
  }
}
