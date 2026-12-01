import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/recognition/ctc_vocabulary.dart';
import 'package:quran_warsh_hifdh/core/recognition/onnx_recitation_recognizer.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_recognizer.dart';
import 'package:quran_warsh_hifdh/core/recognition/recognition_diagnostics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('thabbit/local_ctc');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('Android bridge sends typed audio and receives compact typed CTC IDs',
      () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'transcribe') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        expect(args['waveform'], isA<Float32List>());
        expect(args['vocabularySize'], 1025);
        return {
          'tokenIds': Int32List.fromList([1, 1024, 2]),
          'microseconds': 12000
        };
      }
      return true;
    });
    final recognizer = OnnxRecitationRecognizer();
    final vocabulary = CtcVocabulary.fromJson(await rootBundle
        .loadString('assets/models/warsh_ctc_mobile/vocab.json'));
    final result = await recognizer.transcribe(Float32List(16000));
    expect(result.transcript, vocabulary.decodeCtc([1, 1024, 2]));
    expect(result.inferenceTime, const Duration(milliseconds: 12));
    await recognizer.initialize();
    await recognizer.dispose();
    expect(calls, ['initialize', 'transcribe', 'dispose']);
  });

  test('failed native initialization can be retried', () async {
    var attempts = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'initialize' && attempts++ == 0) {
        throw PlatformException(code: 'native-runtime', message: 'Unavailable');
      }
      return true;
    });
    final recognizer = OnnxRecitationRecognizer();
    await expectLater(
        recognizer.initialize(), throwsA(isA<RecognitionUnavailable>()));
    await recognizer.initialize();
    expect(attempts, 2);
    await recognizer.dispose();
  });

  test('memory failure preserves its code and reloads the released session',
      () async {
    final calls = <String>[];
    var failed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'transcribe') {
        if (!failed) {
          failed = true;
          throw PlatformException(
              code: 'recognition-memory', message: 'Memory');
        }
        return {
          'tokenIds': Int32List.fromList([1024]),
          'microseconds': 15000
        };
      }
      return true;
    });
    final recognizer = OnnxRecitationRecognizer();
    await expectLater(
      recognizer.transcribe(Float32List(16000)),
      throwsA(isA<RecognitionUnavailable>()
          .having((error) => error.code, 'code', 'recognition-memory')),
    );
    await recognizer.transcribe(Float32List(16000));
    await recognizer.dispose();
    expect(calls,
        ['initialize', 'transcribe', 'initialize', 'transcribe', 'dispose']);
  });

  test('diagnostics reads metadata only without initializing recognition',
      () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return 'process64=false\nlast_stage=session-create';
    });
    expect(await RecognitionDiagnostics.read(), contains('session-create'));
    expect(calls, ['getDiagnostics']);
  });

  test('diagnostic errors do not crash the settings screen', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'unavailable');
    });
    expect(await RecognitionDiagnostics.read(), contains('unavailable'));
  });
}
