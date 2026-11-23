import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'ctc_vocabulary.dart';
import 'recitation_recognizer.dart';

class OnnxRecitationRecognizer implements RecitationRecognizer {
  OnnxRecitationRecognizer({
    this.modelAsset = 'assets/models/warsh_ctc_mobile/model.int8.onnx',
    this.vocabularyAsset = 'assets/models/warsh_ctc_mobile/vocab.json',
  });

  final String modelAsset;
  final String vocabularyAsset;
  final OnnxRuntime _runtime = OnnxRuntime();
  OrtSession? _session;
  CtcVocabulary? _vocabulary;
  Future<void>? _initializing;
  static const _androidChannel = MethodChannel('thabbit/local_ctc');
  bool get _useAndroidEngine =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      final vocabularySource = await rootBundle.loadString(vocabularyAsset);
      final vocabulary = CtcVocabulary.fromJson(vocabularySource);
      if (_useAndroidEngine) {
        await _androidChannel
            .invokeMethod<void>('initialize', {'modelAsset': modelAsset});
        _vocabulary = vocabulary;
        return;
      }
      final session = await _runtime.createSessionFromAsset(
        modelAsset,
        options: OrtSessionOptions(
          intraOpNumThreads: 2,
          interOpNumThreads: 1,
          providers: [OrtProvider.CPU],
          useArena: true,
        ),
      );
      if (session.inputNames.length != 1 || session.outputNames.length != 1) {
        await session.close();
        throw const FormatException(
          'The mobile CTC model must have exactly one input and one output.',
        );
      }
      _vocabulary = vocabulary;
      _session = session;
    } catch (error) {
      _initializing = null;
      throw RecognitionUnavailable(
        'Could not load the offline CTC model: $error',
        code: error is PlatformException ? error.code : null,
      );
    }
  }

  @override
  Future<RecognitionResult> transcribe(Float32List waveform) async {
    await initialize();
    if (waveform.isEmpty) {
      throw const RecognitionUnavailable('Recognition audio is empty.');
    }
    final session = _session;
    final vocabulary = _vocabulary;
    if (_useAndroidEngine && vocabulary != null) {
      try {
        final result = await _androidChannel
            .invokeMapMethod<String, dynamic>('transcribe', {
          'waveform': waveform,
          'vocabularySize': vocabulary.size,
        });
        if (result == null) {
          throw const FormatException('Missing CTC response.');
        }
        return RecognitionResult(
          transcript:
              vocabulary.decodeCtc((result['tokenIds'] as List).cast<int>()),
          inferenceTime: Duration(microseconds: result['microseconds'] as int),
        );
      } catch (error) {
        // A native memory failure releases the session. A subsequent attempt
        // must initialize again instead of trusting the previously cached future.
        _initializing = null;
        _vocabulary = null;
        throw RecognitionUnavailable(
          'Offline CTC inference failed: $error',
          code: error is PlatformException ? error.code : null,
        );
      }
    }
    if (session == null || vocabulary == null) {
      throw const RecognitionUnavailable(
        'The offline CTC model did not finish initializing.',
      );
    }
    final stopwatch = Stopwatch()..start();
    OrtValue? input;
    Map<String, OrtValue>? outputs;
    try {
      input = await OrtValue.fromList(
        waveform,
        [1, waveform.length],
      );
      outputs = await session.run({session.inputNames.single: input});
      final output = outputs[session.outputNames.single];
      if (output == null ||
          output.shape.length != 3 ||
          output.shape.first != 1) {
        throw const FormatException('Unexpected CTC output tensor shape.');
      }
      final vocabularySize = output.shape.last;
      final frames = output.shape[1];
      if (vocabularySize != vocabulary.size) {
        throw FormatException(
          'CTC model has $vocabularySize outputs but the vocabulary has '
          '${vocabulary.size} tokens.',
        );
      }
      final flattened = await output.asFlattenedList();
      if (flattened.length != frames * vocabularySize) {
        throw const FormatException('Unexpected flattened CTC output size.');
      }
      final tokenIds = List<int>.filled(frames, 0);
      for (var frame = 0; frame < frames; frame++) {
        final offset = frame * vocabularySize;
        var bestId = 0;
        var bestValue = (flattened[offset] as num).toDouble();
        for (var token = 1; token < vocabularySize; token++) {
          final value = (flattened[offset + token] as num).toDouble();
          if (value > bestValue) {
            bestValue = value;
            bestId = token;
          }
        }
        tokenIds[frame] = bestId;
      }
      stopwatch.stop();
      return RecognitionResult(
        transcript: vocabulary.decodeCtc(tokenIds),
        inferenceTime: stopwatch.elapsed,
      );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        RecognitionUnavailable('Offline CTC inference failed: $error'),
        stackTrace,
      );
    } finally {
      if (outputs != null) {
        for (final output in outputs.values) {
          try {
            await output.dispose();
          } catch (error, stackTrace) {
            debugPrint(
              'Could not dispose an ONNX output tensor: $error\n$stackTrace',
            );
          }
        }
      }
      if (input != null) {
        try {
          await input.dispose();
        } catch (error, stackTrace) {
          debugPrint(
            'Could not dispose the ONNX input tensor: $error\n$stackTrace',
          );
        }
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_useAndroidEngine) {
      await _initializing?.catchError((Object _) {});
      await _androidChannel.invokeMethod<void>('dispose');
    }
    final session = _session;
    _session = null;
    _vocabulary = null;
    _initializing = null;
    if (session != null) await session.close();
  }
}
