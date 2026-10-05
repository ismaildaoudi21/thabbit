import 'dart:math' as math;
import 'dart:typed_data';

class AudioFrame {
  const AudioFrame({
    required this.pcm16Bytes,
    required this.sampleRateHz,
    required this.channels,
    required this.elapsed,
  });

  final Uint8List pcm16Bytes;
  final int sampleRateHz;
  final int channels;
  final Duration elapsed;

  int get sampleCount => pcm16Bytes.lengthInBytes ~/ (2 * channels);

  double get normalizedRms {
    if (pcm16Bytes.lengthInBytes < 2) return 0;
    var sumSquares = 0.0;
    var samples = 0;
    for (var offset = 0; offset + 1 < pcm16Bytes.lengthInBytes; offset += 2) {
      var sample = pcm16Bytes[offset] | (pcm16Bytes[offset + 1] << 8);
      if (sample >= 0x8000) sample -= 0x10000;
      sumSquares += sample * sample;
      samples++;
    }
    return math.sqrt(sumSquares / samples) / 32768.0;
  }
}

class Pcm16FrameChunker {
  Pcm16FrameChunker({
    this.sampleRateHz = 16000,
    this.channels = 1,
    this.frameDurationMs = 20,
  }) {
    if (sampleRateHz <= 0 || channels <= 0 || frameDurationMs <= 0) {
      throw ArgumentError('Audio framing values must be positive.');
    }
    final samples = sampleRateHz * frameDurationMs;
    if (samples % 1000 != 0) {
      throw ArgumentError(
          'Frame duration must contain a whole number of samples.');
    }
  }

  final int sampleRateHz;
  final int channels;
  final int frameDurationMs;

  List<int> _pending = <int>[];
  int _emittedSamples = 0;

  int get samplesPerFrame => sampleRateHz * frameDurationMs ~/ 1000;
  int get bytesPerFrame => samplesPerFrame * channels * 2;

  List<AudioFrame> add(Uint8List chunk) {
    if (chunk.isEmpty) return const [];
    _pending.addAll(chunk);
    final frames = <AudioFrame>[];
    var offset = 0;
    while (_pending.length - offset >= bytesPerFrame) {
      final bytes = Uint8List.fromList(
        _pending.sublist(offset, offset + bytesPerFrame),
      );
      frames.add(
        AudioFrame(
          pcm16Bytes: bytes,
          sampleRateHz: sampleRateHz,
          channels: channels,
          elapsed: Duration(
            microseconds: _emittedSamples *
                Duration.microsecondsPerSecond ~/
                sampleRateHz,
          ),
        ),
      );
      _emittedSamples += samplesPerFrame;
      offset += bytesPerFrame;
    }
    if (offset > 0) _pending = _pending.sublist(offset);
    return frames;
  }

  void reset() {
    _pending = <int>[];
    _emittedSamples = 0;
  }
}
