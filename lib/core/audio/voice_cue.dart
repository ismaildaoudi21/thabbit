import 'package:flutter/services.dart';

/// Short spoken cues in Arabic, said by the phone's own voice
/// (Android text-to-speech, the iPhone's Arabic voices), in a man's voice.
class VoiceCue {
  const VoiceCue();

  static const _channel = MethodChannel('thabbit/device_feedback');

  /// What a teacher says when the student has recited enough, as said at a
  /// pause: «حَسْبُكْ», not «حَسْبُكَ».
  static const hasbuk = 'حَسْبُكْ';

  /// Warms up the speech engine; true when an Arabic voice is available.
  Future<bool> prepare() async {
    try {
      return await _channel.invokeMethod<bool>('prepareVoiceCue') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the phone's settings to add an Arabic voice (Android).
  Future<bool> openVoiceSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openVoiceSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Says [text] in a man's voice; false when the phone has no Arabic
  /// voice.
  Future<bool> speak(String text) async {
    try {
      return await _channel
              .invokeMethod<bool>('speakVoiceCue', {'text': text}) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
