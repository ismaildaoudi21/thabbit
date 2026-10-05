import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/audio/audio_frame.dart';

void main() {
  test('chunks arbitrary PCM input into fixed 20 ms frames', () {
    final chunker = Pcm16FrameChunker();

    expect(chunker.add(Uint8List(100)), isEmpty);
    final frames = chunker.add(Uint8List(1180));

    expect(frames, hasLength(2));
    expect(frames[0].pcm16Bytes, hasLength(640));
    expect(frames[0].elapsed, Duration.zero);
    expect(frames[1].elapsed, const Duration(milliseconds: 20));
  });

  test('reports normalized RMS for signed little-endian PCM16', () {
    final bytes = Uint8List.fromList([0x00, 0x40, 0x00, 0x40]);
    final frame = AudioFrame(
      pcm16Bytes: bytes,
      sampleRateHz: 16000,
      channels: 1,
      elapsed: Duration.zero,
    );

    expect(frame.sampleCount, 2);
    expect(frame.normalizedRms, closeTo(0.5, 0.001));
  });

  test('reset restarts sample-derived timestamps', () {
    final chunker = Pcm16FrameChunker();
    chunker.add(Uint8List(640));
    chunker.reset();

    expect(chunker.add(Uint8List(640)).single.elapsed, Duration.zero);
  });
}
