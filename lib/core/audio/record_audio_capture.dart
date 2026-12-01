import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import 'audio_capture.dart';
import 'audio_frame.dart';

class RecordAudioCapture implements AudioCapture {
  RecordAudioCapture({AudioRecorder? recorder})
      : _recorder = recorder ?? AudioRecorder();

  static const sampleRateHz = 16000;
  static const channels = 1;
  static const frameDurationMs = 20;

  AudioRecorder _recorder;
  final Pcm16FrameChunker _chunker = Pcm16FrameChunker(
    sampleRateHz: sampleRateHz,
    channels: channels,
    frameDurationMs: frameDurationMs,
  );
  final StreamController<AudioFrame> _frames =
      StreamController<AudioFrame>.broadcast();

  StreamSubscription<Uint8List>? _subscription;
  bool _capturing = false;
  bool _disposed = false;
  bool _recorderNeedsReplacement = false;
  AndroidAudioSource _androidAudioSource = AndroidAudioSource.mic;

  @override
  Stream<AudioFrame> get frames => _frames.stream;

  @override
  Future<void> start() async {
    if (_disposed) {
      throw const MicrophoneUnavailable('Microphone capture is disposed.');
    }
    if (_capturing) return;
    if (_recorderNeedsReplacement) {
      await _replaceRecorder();
    }
    if (!await _recorder.hasPermission()) {
      throw const MicrophonePermissionDenied();
    }

    _chunker.reset();
    late final Stream<Uint8List> source;
    try {
      source = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRateHz,
          numChannels: channels,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
          androidConfig: AndroidRecordConfig(
            // The app always uses the handset microphone. Avoiding Bluetooth
            // SCO removes an OEM-specific startup failure seen on older
            // Huawei devices after a page jump or recorder interruption.
            manageBluetooth: false,
            audioSource: _androidAudioSource,
          ),
          iosConfig: const IosRecordConfig(
            // Same policy on iPhone: no Bluetooth hands-free input, so the
            // built-in microphone is used while A2DP headphones keep playing.
            categoryOptions: [
              IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetoothA2DP,
            ],
            // iOS mutes haptics while recording by default, which would
            // silence the mistake vibration during recitation.
            allowHapticsAndSystemSoundsDuringRecording: true,
          ),
        ),
      );
    } catch (error, stackTrace) {
      // A failed Android start can leave this recorder ID backed by a
      // half-created native AudioRecord. A retry on the same Dart object then
      // fails identically, so replace the native recorder before surfacing the
      // error to the screen-level one-shot retry.
      _advanceAndroidAudioSource();
      await _replaceRecorder();
      Error.throwWithStackTrace(error, stackTrace);
    }
    _capturing = true;
    _subscription = source.listen(
      (bytes) {
        for (final frame in _chunker.add(bytes)) {
          _frames.add(frame);
        }
      },
      onError: (Object error, [StackTrace? stackTrace]) {
        _capturing = false;
        _recorderNeedsReplacement = true;
        _advanceAndroidAudioSource();
        _frames.addError(error, stackTrace ?? StackTrace.current);
      },
      onDone: () {
        final interrupted = _capturing && !_disposed;
        _capturing = false;
        if (interrupted) {
          _recorderNeedsReplacement = true;
          _frames.addError(const MicrophoneUnavailable(
              'The microphone stream was interrupted.'));
        }
      },
    );
  }

  @override
  Future<void> stop() async {
    _capturing = false;
    await _subscription?.cancel();
    _subscription = null;
    try {
      // Also stop after a failed startStream call: the Android recorder can
      // own a partially-created native stream even though `_capturing` was
      // never set to true.
      await _recorder.stop();
    } finally {
      _chunker.reset();
    }
    if (_recorderNeedsReplacement && !_disposed) {
      await _replaceRecorder();
    }
  }

  void _advanceAndroidAudioSource() {
    _androidAudioSource = switch (_androidAudioSource) {
      // MIC is the normal handset path. VOICE_RECOGNITION uses an OEM audio
      // route intended for speech recognition and is a useful compatibility
      // fallback on older Android devices. DEFAULT is retained as the final
      // platform-selected option.
      AndroidAudioSource.mic => AndroidAudioSource.voiceRecognition,
      AndroidAudioSource.voiceRecognition => AndroidAudioSource.defaultSource,
      _ => AndroidAudioSource.defaultSource,
    };
  }

  Future<void> _replaceRecorder() async {
    final failedRecorder = _recorder;
    _recorderNeedsReplacement = false;
    try {
      await failedRecorder.stop();
    } catch (_) {
      // The failed native recorder may no longer have a valid stop path.
    }
    try {
      await failedRecorder.dispose();
    } catch (_) {
      // A fresh recorder is still safer than reusing a poisoned recorder ID.
    }
    if (!_disposed) {
      _recorder = AudioRecorder();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    await stop();
    _disposed = true;
    await _frames.close();
    await _recorder.dispose();
  }
}
