import 'package:flutter/services.dart';

/// An Arabic voice of the phone's text-to-speech.
class VoiceOption {
  const VoiceOption({required this.id, required this.gender, this.name});

  final String id;

  /// 'male', 'female' or 'unknown' (Google's voices do not say).
  final String gender;
  final String? name;

  bool get isMale => gender == 'male';
  bool get isFemale => gender == 'female';
}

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

  /// The Arabic voices installed on the phone, best first.
  Future<List<VoiceOption>> voices() async {
    try {
      final raw =
          await _channel.invokeListMethod<Object?>('listVoiceCues') ?? const [];
      return [
        for (final item in raw)
          if (item is Map)
            VoiceOption(
              id: '${item['id']}',
              gender: '${item['gender'] ?? 'unknown'}',
              name: item['name'] as String?,
            ),
      ];
    } catch (_) {
      return const [];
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

  /// Says [text] in [voiceId], or in a man's voice chosen by the phone;
  /// false when the phone has no Arabic voice.
  Future<bool> speak(String text, {String? voiceId}) async {
    try {
      return await _channel.invokeMethod<bool>('speakVoiceCue', {
            'text': text,
            if (voiceId != null) 'voice': voiceId,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
