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
  private let voiceCue = VoiceCue()
  private let channels: [FlutterMethodChannel]

  init(messenger: FlutterBinaryMessenger) {
    let audioChannel = FlutterMethodChannel(name: "thabbit/ayah_audio", binaryMessenger: messenger)
    let feedbackChannel = FlutterMethodChannel(
      name: "thabbit/device_feedback", binaryMessenger: messenger)
    let linksChannel = FlutterMethodChannel(
      name: "thabbit/external_links", binaryMessenger: messenger)
    channels = [audioChannel, feedbackChannel, linksChannel]

    let player = ayahAudio
    let cue = voiceCue
    audioChannel.setMethodCallHandler { call, result in
      player.handle(call, result: result)
    }
    feedbackChannel.setMethodCallHandler { call, result in
      switch call.method {
      case "vibrateMistake":
        ThabbitNativeChannels.vibrateMistake()
        result(true)
      case "prepareVoiceCue":
        result(!VoiceCue.arabicVoices.isEmpty)
      case "listVoiceCues":
        result(VoiceCue.arabicVoices.map {
          ["id": $0.identifier, "gender": VoiceCue.gender(of: $0), "name": $0.name]
        })
      case "speakVoiceCue":
        let arguments = call.arguments as? [String: Any]
        let text = arguments?["text"] as? String ?? "حَسْبُكْ"
        result(cue.speak(text, voiceId: arguments?["voice"] as? String))
      case "openVoiceSettings":
        // Arabic voices ship with iOS; there is nothing to install.
        result(false)
      default:
        result(FlutterMethodNotImplemented)
      }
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

/// Speaks short Arabic cues (حَسْبُكْ at the end of a mini-test round) with
/// the iPhone's built-in Arabic voices, in a man's voice (Majed) unless the
/// reader picked another one.
final class VoiceCue {
  private let synthesizer = AVSpeechSynthesizer()

  /// Arabic voices, best quality first.
  static var arabicVoices: [AVSpeechSynthesisVoice] {
    AVSpeechSynthesisVoice.speechVoices()
      .filter { $0.language.hasPrefix("ar") }
      .sorted { left, right in
        if left.quality != right.quality {
          return left.quality.rawValue > right.quality.rawValue
        }
        return left.name < right.name
      }
  }

  static func gender(of voice: AVSpeechSynthesisVoice) -> String {
    switch voice.gender {
    case .male: return "male"
    case .female: return "female"
    default: return "unknown"
    }
  }

  func speak(_ text: String, voiceId: String?) -> Bool {
    let voices = VoiceCue.arabicVoices
    let picked = voices.first { $0.identifier == voiceId }
    guard let voice = picked ?? voices.first(where: { $0.gender == .male }) ?? voices.first
    else { return false }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
    // A man's voice; a voice of unknown gender is lowered a little.
    utterance.pitchMultiplier = voice.gender == .male ? 0.95 : (picked != nil ? 0.9 : 0.78)
    // The microphone has just stopped: switch to playback so the cue comes
    // out of the speaker even with the silent switch on. The recorder sets
    // its own category again when the next round starts.
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    try? session.setActive(true)
    synthesizer.stopSpeaking(at: .immediate)
    synthesizer.speak(utterance)
    return true
  }
}
