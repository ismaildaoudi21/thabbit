import AVFoundation
import Flutter
import UIKit

/// iOS counterpart of the method channels registered in `MainActivity.kt`.
///
/// `thabbit/local_ctc` is intentionally not registered: on iOS the recogniser
/// runs through the flutter_onnxruntime plugin (see
/// `lib/core/recognition/onnx_recitation_recognizer.dart`), and the
/// Android-only diagnostics entry is hidden in Settings.
final class ThabbitNativeChannels {
  private static let privacyPolicyURL = URL(string: "https://appthabbit.com/privacy-policy/")!
  private static let creditsURL = URL(string: "https://appthabbit.com/credits/")!

  private let ayahAudio = AyahAudioPlayer()
  private let channels: [FlutterMethodChannel]

  init(messenger: FlutterBinaryMessenger) {
    let audioChannel = FlutterMethodChannel(name: "thabbit/ayah_audio", binaryMessenger: messenger)
    let feedbackChannel = FlutterMethodChannel(
      name: "thabbit/device_feedback", binaryMessenger: messenger)
    let linksChannel = FlutterMethodChannel(
      name: "thabbit/external_links", binaryMessenger: messenger)
    channels = [audioChannel, feedbackChannel, linksChannel]

    let player = ayahAudio
    audioChannel.setMethodCallHandler { call, result in
      player.handle(call, result: result)
    }
    feedbackChannel.setMethodCallHandler { call, result in
      guard call.method == "vibrateMistake" else {
        result(FlutterMethodNotImplemented)
        return
      }
      ThabbitNativeChannels.vibrateMistake()
      result(true)
    }
    linksChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "openPrivacyPolicy":
        ThabbitNativeChannels.open(ThabbitNativeChannels.privacyPolicyURL, result: result)
      case "openCredits":
        ThabbitNativeChannels.open(ThabbitNativeChannels.creditsURL, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Android plays a two-pulse waveform; the closest system haptic on iPhone
  /// is the notification "error" pattern.
  private static func vibrateMistake() {
    // Mistakes are reported while the microphone is open, and iOS mutes
    // haptics during recording unless the session allows them.
    try? AVAudioSession.sharedInstance().setAllowHapticsAndSystemSoundsDuringRecording(true)
    let generator = UINotificationFeedbackGenerator()
    generator.prepare()
    generator.notificationOccurred(.error)
  }

  private static func open(_ url: URL, result: @escaping FlutterResult) {
    UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
  }
}
