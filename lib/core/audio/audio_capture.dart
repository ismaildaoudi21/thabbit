import 'audio_frame.dart';

abstract interface class AudioCapture {
  Stream<AudioFrame> get frames;

  Future<void> start();

  Future<void> stop();

  Future<void> dispose();
}

class MicrophonePermissionDenied implements Exception {
  const MicrophonePermissionDenied();

  @override
  String toString() => 'Microphone permission was denied.';
}

class MicrophoneUnavailable implements Exception {
  const MicrophoneUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}
