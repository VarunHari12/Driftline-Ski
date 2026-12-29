import CoreBluetooth
import AVFoundation
import Accelerate
import WatchConnectivity
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let cameraRadio = CameraRadio()
  private let movie = RideMovie()
  private let watch = RideWatch()
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // The "nearly at the top" lift warnings are notifications. Without this
    // iOS shows (and buzzes for) none while the app is on screen.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    cameraRadio.start(engineBridge.applicationRegistrar.messenger())
    movie.start(engineBridge.applicationRegistrar.messenger())
    watch.start(engineBridge.applicationRegistrar.messenger())
  }
}

// All mutable state and Flutter callbacks live on the main queue. The Watch
// only gets aggregates. Remote actions are never queued for later delivery.
private final class RideWatch: NSObject, WCSessionDelegate {
  private var bridge: FlutterMethodChannel?
  private var latest: [String:Any]?
  private var ready = false
  private var available: Bool {
    guard WCSession.isSupported() else { return false }
    let s = WCSession.default
    return s.activationState == .activated && s.isPaired && s.isWatchAppInstalled
  }
  private func send() {
    guard available, let value = latest else { return }
    do { try WCSession.default.updateApplicationContext(value) }
    catch { return } // retried on the next fix interval or link change
  }
  private func changed() {
    DispatchQueue.main.async { [self] in
      if ready { bridge?.invokeMethod("paired", arguments: available) }
      send()
    }
  }
  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { changed() }
  func sessionWatchStateDidChange(_ session: WCSession) { changed() }
  func sessionDidBecomeInactive(_ session: WCSession) { changed() }
  func sessionDidDeactivate(_ session: WCSession) { session.activate() }
  func session(_ session: WCSession, didReceiveMessage message: [String:Any], replyHandler: @escaping ([String:Any]) -> Void) {
    DispatchQueue.main.async { [self] in
      let fallback = ["notice":"Check iPhone and refresh"]
      guard ready, available, let channel = bridge else { replyHandler(fallback); return }
      var replied = false
      let finish: ([String:Any]) -> Void = { response in
        if !replied { replied = true; replyHandler(response) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 12) { finish(fallback) }
      channel.invokeMethod("request", arguments: message) { result in
        finish(result as? [String:Any] ?? fallback)
      }
    }
  }
  func start(_ messenger: FlutterBinaryMessenger) {
    guard WCSession.isSupported() else { return }
    let s = WCSession.default
    let channel = FlutterMethodChannel(name: "driftline/watch", binaryMessenger: messenger)
    bridge = channel
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { reply(nil); return }
      switch call.method {
      case "ready": self.ready = true; reply(self.available)
      case "summary": self.latest = call.arguments as? [String:Any]; self.send(); reply(nil)
      case "status":
        if s.activationState != .activated { reply("Watch connection not active. Reopen the app on both devices.") }
        else if !s.isPaired { reply("No Apple Watch paired.") }
        else if !s.isWatchAppInstalled { reply("Paired, but Driftline is not installed on the Watch.") }
        else { reply(s.isReachable ? "Connected. Watch is reachable." : "Companion installed. Open it on the Watch to reconnect.") }
      default: reply(FlutterMethodNotImplemented)
      }
    }
    s.delegate = self
    s.activate()
  }
}

// Serialized bridge. One raw frame in flight; no whole-movie RAM buffer.
private final class RideMovie {
  private let queue = DispatchQueue(label: "org.driftline.encode", qos: .userInitiated)
  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var fps: Int32 = 30
  private var expectedFrames = 0
  private var index = 0
  private let width = 720, height = 1280
  private func reset(_ cancel: Bool) {
    if cancel, let w = writer {
      if w.status == .writing { w.cancelWriting() }
      try? FileManager.default.removeItem(at: w.outputURL)
    }
    writer = nil; input = nil; adaptor = nil; index = 0; expectedFrames = 0
  }
  func start(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "driftline/movie", binaryMessenger: messenger).setMethodCallHandler { [self] call, reply in
      queue.async { [self] in
        let finish: (String?) -> Void = { message in
          DispatchQueue.main.async {
            if let m = message { reply(FlutterError(code: "movie", message: m, details: nil)) }
            else { reply(nil) }
          }
        }
        do {
          switch call.method {
          case "begin", "begin60", "beginRun":
            // Original studio exports and POV highlights still use the 12 s contract.
            let path: String
            let frameRate: Int
            let count: Int
            if call.method == "beginRun" {
              guard let args = call.arguments as? [String: Any],
                    let output = args["path"] as? String,
                    let hz = args["fps"] as? Int, hz == 30 || hz == 60,
                    let frames = args["count"] as? Int, frames > 0 else { throw MovieIssue.invalid }
              path = output; frameRate = hz; count = frames
            } else {
              guard let output = call.arguments as? String else { throw MovieIssue.invalid }
              path = output; frameRate = call.method == "begin60" ? 60 : 30
              count = 12 * frameRate
            }
            let url = URL(fileURLWithPath: path)
            guard url.deletingLastPathComponent().resolvingSymlinksInPath().path == FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].resolvingSymlinksInPath().path, url.pathExtension == "mp4", url.lastPathComponent.hasPrefix("DRIFT-") else { throw MovieIssue.invalid }
            reset(true)
            fps = Int32(frameRate); expectedFrames = count
            let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
            writer = w
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: (fps == 60 ? 12_000_000 : 5_000_000), AVVideoExpectedSourceFrameRateKey: Int(fps)]])
            i.expectsMediaDataInRealTime = false
            let attrs: [String:Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height]
            adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: attrs)
            guard w.canAdd(i) else { throw MovieIssue.invalid }
            input = i; w.add(i)
            guard w.startWriting() else { throw MovieIssue.invalid }
            w.startSession(atSourceTime: .zero)
            finish(nil)
          case "frame":
            guard let bytes = (call.arguments as? FlutterStandardTypedData)?.data,
              bytes.count == width * height * 4, index < expectedFrames, let w = writer, let i = input, let a = adaptor, let pool = a.pixelBufferPool else { throw MovieIssue.invalid }
            let limit = Date().addingTimeInterval(5)
            while !i.isReadyForMoreMediaData {
              guard w.status == .writing, Date() < limit else { throw MovieIssue.invalid }
              Thread.sleep(forTimeInterval: 0.004)
            }
            var target: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &target) == kCVReturnSuccess, let b = target, CVPixelBufferLockBaseAddress(b, []) == kCVReturnSuccess else { throw MovieIssue.invalid }
            let ok = bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
              guard let from = raw.baseAddress, let to = CVPixelBufferGetBaseAddress(b) else { return false }
              var src = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: from), height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4)
              var dst = vImage_Buffer(data: to, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: CVPixelBufferGetBytesPerRow(b))
              return vImagePermuteChannels_ARGB8888(&src, &dst, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags)) == kvImageNoError
            }
            CVPixelBufferUnlockBaseAddress(b, [])
            guard ok, a.append(b, withPresentationTime: CMTime(value: Int64(index), timescale: fps)) else { throw MovieIssue.invalid }
            index += 1; finish(nil)
          case "end":
            guard let w = writer, let i = input, index > 0, index == expectedFrames else { throw MovieIssue.invalid }
            i.markAsFinished(); w.endSession(atSourceTime: CMTime(value: Int64(index), timescale: fps))
            w.finishWriting { [self] in
              queue.async { [self] in
                let success = w.status == .completed
                reset(!success); finish(success ? nil : w.error?.localizedDescription ?? "Movie export failed")
              }
            }
          case "cancel": reset(true); finish(nil)
          default: finish("Unknown export action")
          }
        } catch {
          let detail = writer?.error?.localizedDescription ?? error.localizedDescription
          reset(true); finish(detail)
        }
      }
    }
  }
  private enum MovieIssue: Error { case invalid }
}

// Optional, user-initiated iPhone helper for Open GoPro HERO9–13.
// Only the selected camera, only its advertised control service. The system
// handles pairing. No password reads or writes; user joins in Control Center.
private final class CameraRadio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  private var manager: CBCentralManager?
  private var options = [String: CBPeripheral]()
  private var selected: CBPeripheral?
  private var reply: FlutterResult?
  private var timeout: DispatchWorkItem?
  private var stage = "idle"
  private var table = [CBUUID: CBCharacteristic]()
  private var waiting = Set<CBUUID>()
  private let service = CBUUID(string: "FEA6")
  private func id(_ code: String) -> CBUUID {
    CBUUID(string: "b5f9\(code)-aa8d-11e3-9046-0002a5d5c51b")
  }
  func start(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "driftline/camera-radio", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self = self else { result(nil); return }
        switch call.method {
        case "release": self.stop(); result(nil)
        case "scan":
          self.stop(); self.reply = result; self.stage = "starting"
          self.limit(25)
          if self.manager == nil {
            self.manager = CBCentralManager(delegate: self, queue: .main)
          } else if let radio = self.manager { self.centralManagerDidUpdateState(radio) }
        case "enable":
          guard self.stage == "choose", let key = call.arguments as? String,
                let device = self.options[key], let radio = self.manager, radio.state == .poweredOn
          else { result(FlutterError(code: "STALE", message: "Select your GoPro again.", details: nil)); return }
          self.selected = device; self.stage = "connect"; self.reply = result
          self.limit(35); device.delegate = self; radio.connect(device, options: nil)
        default: result(FlutterMethodNotImplemented)
        }
      }
  }
  private func limit(_ seconds: Double) {
    timeout?.cancel()
    let job = DispatchWorkItem { [weak self] in self?.stop() }
    timeout = job; DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: job)
  }
  private func stop(_ text: String = "Connection ended. Check GoPro pairing mode and try again.") {
    timeout?.cancel(); timeout = nil; stage = "idle"
    if manager?.isScanning == true { manager?.stopScan() }
    if let p = selected { p.delegate = nil; manager?.cancelPeripheralConnection(p) }
    selected = nil; options.removeAll(); table.removeAll(); waiting.removeAll()
    let callback = reply; reply = nil
    callback?(FlutterError(code: "RADIO", message: text, details: nil))
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if central.state == .unknown || central.state == .resetting { return }
    if central.state != .poweredOn { stop("Turn on Bluetooth and allow Driftline to use it."); return }
    guard stage == "starting" else { return }
    stage = "scan"; central.scanForPeripherals(withServices: [service], options: nil)
    timeout?.cancel()
    let done = DispatchWorkItem { [weak self] in
      guard let self = self, self.stage == "scan" else { return }
      self.manager?.stopScan(); self.stage = "choose"
      let list = self.options.map { (key, device) in ["id": key, "name": device.name ?? "GoPro"] }
      let callback = self.reply; self.reply = nil; callback?(list)
    }
    timeout = done; DispatchQueue.main.asyncAfter(deadline: .now()+4, execute: done)
  }
  func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                      advertisementData: [String: Any], rssi RSSI: NSNumber) {
    guard stage == "scan" else { return }
    options[peripheral.identifier.uuidString] = peripheral
  }
  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard peripheral === selected, stage == "connect" else { return }
    stage = "discover"; peripheral.discoverServices([service])
  }
  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    if peripheral === selected { stop() }
  }
  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    if peripheral === selected { stop() }
  }
  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard peripheral === selected else { return }
    guard error == nil, let s = peripheral.services?.first(where: { $0.uuid == service }) else { stop(); return }
    peripheral.discoverCharacteristics(nil, for: s)
  }
  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard peripheral === selected else { return }
    guard error == nil else { stop(); return }
    for c in service.characteristics ?? [] {
      table[c.uuid] = c
      if c.properties.contains(.notify) { waiting.insert(c.uuid) }
    }
    guard table[id("0072")] != nil, table[id("0076")] != nil,
          waiting.contains(id("0073")), waiting.contains(id("0077")) else { stop(); return }
    stage = "subscribe"
    for key in waiting { if let c = table[key] { peripheral.setNotifyValue(true, for: c) } }
  }
  func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
    guard peripheral === selected, stage == "subscribe" else { return }
    guard error == nil, characteristic.isNotifying else { stop(); return }
    waiting.remove(characteristic.uuid)
    if waiting.isEmpty { stage = "ready"; write([1,0x3c]) }
  }
  private func write(_ bytes: [UInt8], query: Bool = false) {
    guard let device = selected, let c = table[id(query ? "0076" : "0072")] else { stop(); return }
    device.writeValue(Data(bytes), for: c, type: .withResponse)
  }
  func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
    if peripheral === selected && error != nil { stop() }
  }
  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    guard peripheral === selected, let data = characteristic.value, error == nil else { return }
    let b = [UInt8](data)
    // Only need the ID + status in the first packet, or a short AP query reply.
    guard let first = b.first, first & 0x80 == 0 else { return }
    let i = 1 + Int(first >> 5)
    guard b.count >= i+2 else { return }
    if characteristic.uuid == id("0073"), stage == "ready", b[i] == 0x3c {
      let ok = b[i+1] == 0
      stage = "settle"
      DispatchQueue.main.asyncAfter(deadline: .now()+0.45) { [weak self] in
        guard let self = self, self.stage == "settle", peripheral === self.selected else { return }
        self.stage = ok ? "enable" : "ready"
        self.write(ok ? [3,0x17,1,1] : [1,0x3c])
      }
    } else if characteristic.uuid == id("0073"), stage == "enable", b[i] == 0x17 {
      guard b[i+1] == 0 else { stop("Camera refused Wi-Fi. Stop recording and try again."); return }
      stage = "check"; write([2,0x13,69], query: true)
    } else if characteristic.uuid == id("0077"), stage == "check", b[i] == 0x13 {
      guard b.count >= i+5, b[i+1] == 0, b[i+2] == 69, b[i+3] == 1 else { stop(); return }
      if b[i+4] == 1 {
        stage = "enabled"; timeout?.cancel(); timeout = nil
        let callback = reply; reply = nil; callback?(true)
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now()+0.65) { [weak self] in
          guard let self = self, self.stage == "check", peripheral === self.selected else { return }
          self.write([2,0x13,69], query: true)
        }
      }
    }
  }
}
