import 'dart:typed_data';

class RecognitionResult {
  const RecognitionResult({
    required this.transcript,
    required this.inferenceTime,
  });

  final String transcript;
  final Duration inferenceTime;
}

abstract interface class RecitationRecognizer {
  Future<void> initialize();

  Future<RecognitionResult> transcribe(Float32List waveform);

  Future<void> dispose();
}

class RecognitionUnavailable implements Exception {
  const RecognitionUnavailable(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}
