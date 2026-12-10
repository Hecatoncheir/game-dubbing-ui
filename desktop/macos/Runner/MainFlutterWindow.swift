import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var player: AVAudioPlayer?

  override func awakeFromNib() {
    let controller = FlutterViewController()
    let windowFrame = frame
    contentViewController = controller
    setFrame(windowFrame, display: true)
    title = "Студия озвучки"
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = NSColor(srgbRed: 29.0 / 255, green: 32.0 / 255, blue: 33.0 / 255, alpha: 1)
    titlebarAppearsTransparent = true

    RegisterGeneratedPlugins(registry: controller)
    let channel = FlutterMethodChannel(
      name: "game_dubbing_studio/audio", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self else { reply(FlutterMethodNotImplemented); return }
      self.handleAudio(call, reply)
    }
    super.awakeFromNib()
  }

  private func handleAudio(_ call: FlutterMethodCall, _ reply: FlutterResult) {
    switch call.method {
    case "open":
      guard let path = call.arguments as? String else {
        reply(FlutterError(code: "audio", message: "Нужен путь к WAV", details: nil))
        return
      }
      do {
        let next = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
        next.prepareToPlay()
        player?.stop()
        player = next
      } catch {
        reply(FlutterError(code: "audio", message: error.localizedDescription, details: nil))
        return
      }
    case "play":
      if let milliseconds = call.arguments as? NSNumber {
        player?.currentTime = milliseconds.doubleValue / 1000
      }
      guard player?.play() == true else {
        reply(FlutterError(code: "audio", message: "Не удалось воспроизвести WAV", details: nil))
        return
      }
    case "pause":
      player?.pause()
    case "stop":
      player?.stop()
      player = nil
    case "status":
      reply([
        "playing": player?.isPlaying ?? false,
        "duration": Int((player?.duration ?? 0) * 1000),
        "position": Int((player?.currentTime ?? 0) * 1000),
      ])
      return
    default:
      reply(FlutterMethodNotImplemented)
      return
    }
    reply(nil)
  }
}
