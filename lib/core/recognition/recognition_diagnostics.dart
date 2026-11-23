import 'package:flutter/services.dart';

/// Read on request only. This channel never uploads the report.
class RecognitionDiagnostics {
  static const _channel = MethodChannel('thabbit/local_ctc');

  static Future<String> read() async {
    try {
      return await _channel
              .invokeMethod<String>('getDiagnostics')
              .timeout(const Duration(seconds: 5)) ??
          'Diagnostic report unavailable.';
    } catch (_) {
      return 'Diagnostic report unavailable. Use the Android vitals crash report.';
    }
  }
}
