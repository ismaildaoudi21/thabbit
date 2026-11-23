import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/audio_frame.dart';

class RollingAudioBuffer {
  RollingAudioBuffer({
    this.sampleRateHz = 16000,
    this.windowSeconds = 6,
    this.minimumSeconds = 1,
  })  : assert(sampleRateHz > 0),
        assert(windowSeconds > 0),
        assert(minimumSeconds > 0 && minimumSeconds <= windowSeconds),
        _samples = Float32List(sampleRateHz * windowSeconds);

  final int sampleRateHz;
  final int windowSeconds;
  final int minimumSeconds;
  final Float32List _samples;
  int _length = 0;
  int _writeIndex = 0;

  int get length => _length;
  bool get isReady => _length >= sampleRateHz * minimumSeconds;

  void add(AudioFrame frame) {
    if (frame.sampleRateHz != sampleRateHz || frame.channels != 1) {
      throw ArgumentError(
        'Recognition requires mono PCM16 at $sampleRateHz Hz.',
      );
    }
    final data = ByteData.sublistView(frame.pcm16Bytes);
    for (var offset = 0; offset + 1 < data.lengthInBytes; offset += 2) {
      _samples[_writeIndex] =
          data.getInt16(offset, Endian.little).toDouble() / 32768.0;
      _writeIndex = (_writeIndex + 1) % _samples.length;
      _length = math.min(_length + 1, _samples.length);
    }
  }

  Float32List? snapshot({int? maximumSamples}) {
    if (!isReady) return null;
    final count =
        maximumSamples == null ? _length : math.min(_length, maximumSamples);
    if (count <= 0) throw ArgumentError.value(maximumSamples, 'maximumSamples');
    final result = Float32List(count);
    final start = (_writeIndex - count) % _samples.length;
    final firstLength = math.min(count, _samples.length - start);
    result.setRange(0, firstLength, _samples, start);
    if (firstLength < count) result.setRange(firstLength, count, _samples);
    return result;
  }

  void reset() {
    _samples.fillRange(0, _samples.length, 0);
    _length = 0;
    _writeIndex = 0;
  }
}
