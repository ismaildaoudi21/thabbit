import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/audio/audio_capture.dart';
import 'package:quran_warsh_hifdh/core/audio/audio_frame.dart';
import 'package:quran_warsh_hifdh/core/progress/user_progress.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_navigation.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_recognizer.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_progress_tracker.dart';
import 'package:quran_warsh_hifdh/core/recognition/tajwid_context.dart';
import 'package:quran_warsh_hifdh/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class FakeAudioCapture implements AudioCapture {
  FakeAudioCapture({
    this.remainingStartFailures = 0,
    this.permanentStartError,
  });

  final StreamController<AudioFrame> _controller =
      StreamController<AudioFrame>.broadcast();
  bool isRunning = false;
  int remainingStartFailures;
  final Object? permanentStartError;
  int startAttempts = 0;

  @override
  Stream<AudioFrame> get frames => _controller.stream;

  @override
  Future<void> start() async {
    startAttempts++;
    if (permanentStartError case final error?) throw error;
    if (remainingStartFailures > 0) {
      remainingStartFailures--;
      throw const MicrophoneUnavailable('Transient native recorder failure.');
    }
    isRunning = true;
  }

  @override
  Future<void> stop() async => isRunning = false;

  void emit(AudioFrame frame) => _controller.add(frame);

  @override
  Future<void> dispose() async {
    isRunning = false;
    await _controller.close();
  }
}

Object _sampleTypeError() {
  try {
    final dynamic genericBytes = <int>[0, 1];
    genericBytes as Uint8List;
  } catch (error) {
    return error;
  }
  throw StateError('Expected the sample cast to fail.');
}

class FakeRecognizer implements RecitationRecognizer {
  FakeRecognizer({this.transcript = 'الحمد لله'});

  final String transcript;
  bool initialized = false;

  @override
  Future<void> initialize() async => initialized = true;

  @override
  Future<RecognitionResult> transcribe(Float32List normalizedWaveform) async =>
      RecognitionResult(
        transcript: transcript,
        inferenceTime: const Duration(milliseconds: 10),
      );

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final fontData = await rootBundle.load('assets/fonts/warsh.10.ttf');
    final fontLoader = FontLoader('KFGQPCWarsh')
      ..addFont(Future<ByteData>.value(fontData));
    await fontLoader.load();
  });

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
      'onboarding.recitation_help.v1': true,
    });
  });

  Future<void> pumpQuranLoaded(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();
  }

  Future<void> emitInference(
    WidgetTester tester,
    FakeAudioCapture audio, {
    int frameCount = 100,
  }) async {
    final pcm = Uint8List(640);
    pcm[0] = 0xff;
    pcm[1] = 0x3f;
    final frame = AudioFrame(
      pcm16Bytes: pcm,
      sampleRateHz: 16000,
      channels: 1,
      elapsed: Duration.zero,
    );
    for (var index = 0; index < frameCount; index++) {
      audio.emit(frame);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 35)),
    );
    await tester.pump();
  }

  test('full Warsh pack is source-locked and structurally complete', () async {
    final quran = await WarshQuranPack.loadAsset();

    expect(
        quran.sourceStatus, 'official_source_pending_qualified_in_app_review');
    expect(quran.normalizationStatus, 'preliminary_model_form_pending_review');
    expect(quran.surahs, hasLength(114));
    expect(quran.ayahCount, 6214);
    expect(quran.wordCount, 77427);
    expect(quran.basmalaWords, hasLength(4));
    expect(quran.surahs.first.ayahCount, 7);
    expect(quran.surahs[1].ayahCount, 285);
    expect(quran.surahs[8].hasBasmala, isFalse);
    expect(quran.surahs[9].hasBasmala, isTrue);

    final sourcePageLabels = quran.surahs
        .expand((surah) => surah.ayahs)
        .map((ayah) => ayah.page)
        .toList(growable: false);
    expect(
      sourcePageLabels.where((label) => label.contains('-')),
      hasLength(4),
    );
    expect(
      sourcePageLabels.map(canonicalWarshPageLabel).toSet(),
      hasLength(604),
    );

    final malik = quran.surahs.first.ayahs[2].words.first;
    expect(malik.display, 'مَلِكِ');
    expect(malik.normalized, 'ملك');
    expect(
      quran.surahs.first.ayahs[2].words
          .any((word) => word.display == 'مَالِكِ'),
      isFalse,
    );

    final bihi = quran.surahs[2].ayahs[6].words
        .firstWhere((word) => word.id == '3:7:37');
    expect(bihi.display, 'بِهِۦ');
    expect(bihi.normalized, 'بهي');
    expect(bihi.recognitionNormalized, 'به');

    final lexicalSmallYeh = quran.surahs
        .expand((surah) => surah.ayahs)
        .expand((ayah) => ayah.words)
        .firstWhere((word) => word.display.startsWith('يُحْيِۦ'));
    expect(lexicalSmallYeh.recognitionNormalized, lexicalSmallYeh.normalized);

    final innahu = quran.surahs[1].ayahs[35].words
        .firstWhere((word) => word.id == '2:36:8');
    expect(innahu.display, 'إِنَّهُۥ');
    expect(innahu.normalized, 'انهو');
    expect(innahu.recognitionNormalized, 'انه');

    final alayhimu =
        quran.surahs[1].ayahs[4].words.firstWhere((word) => word.id == '2:5:5');
    expect(alayhimu.normalized, 'عليهمو');
    expect(alayhimu.recognitionNormalized, 'عليهم');

    final realAlif = quran.surahs
        .expand((surah) => surah.ayahs)
        .expand((ayah) => ayah.words)
        .firstWhere((word) => word.normalized == 'انها');
    expect(realAlif.recognitionNormalized, 'انها');

    final corpusWords = quran.surahs
        .expand((surah) => surah.ayahs)
        .expand((ayah) => ayah.words)
        .toList(growable: false);
    final smallWawWords = corpusWords
        .where((word) => word.display.contains('\u06E5'))
        .toList(growable: false);
    expect(smallWawWords, hasLength(2142));
    expect(
      smallWawWords
          .where((word) => word.recognitionNormalized != word.normalized),
      hasLength(2114),
    );
    final pronominalSmallYehWords = corpusWords
        .where(
          (word) => RegExp(
            r'ه[\u064B-\u065F]*\u06E6',
          ).hasMatch(word.display),
        )
        .toList(growable: false);
    expect(pronominalSmallYehWords, hasLength(934));
    expect(
      pronominalSmallYehWords.every(
        (word) => word.recognitionNormalized != word.normalized,
      ),
      isTrue,
    );
  });

  test('page 594 accepts the exact Al-Balad phrase at the saved cursor',
      () async {
    final quran = await WarshQuranPack.loadAsset();
    final pageWords = quran.surahs
        .expand((surah) => surah.ayahs)
        .where((ayah) => canonicalWarshPageLabel(ayah.page) == '594')
        .expand((ayah) => ayah.words)
        .toList(growable: false);
    final phraseStart = pageWords.indexWhere((word) => word.id == '90:8:1');
    final analysis = TajwidPageAnalysis.analyze(pageWords);
    final tracker = RecitationProgressTracker(
      pageWords.map((word) => word.recognitionNormalized),
      boundaryRules: analysis.boundaryRules,
      initiallyAcceptedWordIndices: Iterable<int>.generate(phraseStart),
    );

    expect(
      pageWords
          .skip(phraseStart)
          .take(4)
          .map((word) => word.recognitionNormalized),
      ['الم', 'نجعل', 'له', 'عينين'],
    );
    expect(
      pageWords
          .skip(phraseStart - 4)
          .take(2)
          .map((word) => word.recognitionNormalized),
      ['ان', 'لم'],
    );

    final update = tracker.track('الم نجعل له عينين');
    expect(
      update.acceptedWordIndices,
      containsAll(Iterable<int>.generate(4, (offset) => phraseStart + offset)),
    );
    expect(update.errorWordIndices, isEmpty);

    final trackerStartingAnywhere = RecitationProgressTracker(
      pageWords.map((word) => word.recognitionNormalized),
      boundaryRules: analysis.boundaryRules,
    );
    final unanchoredUpdate = trackerStartingAnywhere.track('الم نجعل له عينين');
    expect(
      unanchoredUpdate.acceptedWordIndices,
      containsAll(Iterable<int>.generate(4, (offset) => phraseStart + offset)),
    );
    expect(unanchoredUpdate.errorWordIndices, isEmpty);
  });

  test('Warsh navigation pack contains every hizb eighth', () async {
    final navigation = await WarshNavigationPack.loadAsset();

    expect(navigation.positions, hasLength(480));
    expect(navigation.position(1, 0).page, '1');
    expect(navigation.position(1, 1).page, '4');
    expect(navigation.position(1, 2).page, '5');
    expect(navigation.position(1, 4).page, '7');
    expect(navigation.position(36, 3).page, '355-356');
    expect(navigation.position(60, 7).page, '602');
    expect(navigation.position(1, 1).ayah, 16);
    expect(navigation.atAyahId(31).id, 2);
    expect(navigation.atAyahId(32).id, 3);
  });

  test('all 29 muqatta surahs are present with their complete opening',
      () async {
    final quran = await WarshQuranPack.loadAsset();
    const expected = <int, List<String>>{
      2: ['الم'],
      3: ['الم'],
      7: ['المص'],
      10: ['الر'],
      11: ['الر'],
      12: ['الر'],
      13: ['المر'],
      14: ['الر'],
      15: ['الر'],
      19: ['كهيعص'],
      20: ['طه'],
      26: ['طسم'],
      27: ['طس'],
      28: ['طسم'],
      29: ['الم'],
      30: ['الم'],
      31: ['الم'],
      32: ['الم'],
      36: ['يس'],
      38: ['ص'],
      40: ['حم'],
      41: ['حم'],
      42: ['حم', 'عسق'],
      43: ['حم'],
      44: ['حم'],
      45: ['حم'],
      46: ['حم'],
      50: ['ق'],
      68: ['ن'],
    };

    for (final entry in expected.entries) {
      final opening = quran.surahs[entry.key - 1].ayahs
          .expand((ayah) => ayah.words)
          .take(entry.value.length)
          .map((word) => word.recognitionNormalized)
          .toList(growable: false);
      expect(opening, entry.value, reason: 'سورة ${entry.key}');
    }
    expect(expected, hasLength(29));
  });

  test('physical Mushaf page 11 is safe for the recognition tracker', () async {
    final quran = await WarshQuranPack.loadAsset();
    final words = quran.surahs
        .expand((surah) => surah.ayahs)
        .where((ayah) => canonicalWarshPageLabel(ayah.page) == '11')
        .expand((ayah) => ayah.words)
        .map((word) => word.recognitionNormalized)
        .toList(growable: false);

    expect(words, isNotEmpty);
    final tracker = RecitationProgressTracker(words);
    expect(() => tracker.track(words.take(20).join(' ')), returnsNormally);
  });

  test('every eligible corpus boundary tolerates connected naql spacing',
      () async {
    final quran = await WarshQuranPack.loadAsset();
    var auditedBoundaries = 0;
    for (final surah in quran.surahs) {
      final words =
          surah.ayahs.expand((ayah) => ayah.words).toList(growable: false);
      for (var index = 0; index + 1 < words.length; index++) {
        final first = words[index].recognitionNormalized;
        final second = words[index + 1].recognitionNormalized;
        if (second.length <= 1 ||
            !second.startsWith('ا') ||
            const {'الاكمه', 'والابرص'}.contains(second)) {
          continue;
        }
        final connectedAsr = first + second.substring(1);
        final update = RecitationProgressTracker([first, second]).track(
          connectedAsr,
        );
        expect(
          update.acceptedWordIndices,
          {0, 1},
          reason: '${words[index].id} + ${words[index + 1].id}',
        );
        auditedBoundaries++;
      }
    }
    expect(auditedBoundaries, greaterThan(1000));
  });

  testWidgets('shows recitation guidance only on first use', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('first-use-recitation-help')), findsOneWidget);
    expect(find.textContaining('إعادة الكلمة نفسها'), findsOneWidget);
    expect(find.textContaining('إظهار كلمة واحدة'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dismiss-first-use-help')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('first-use-recitation-help')), findsNothing);
    expect(
      await SharedPreferencesAsync().getBool(
        'onboarding.recitation_help.v1',
      ),
      isTrue,
    );
  });

  testWidgets('loads the recitation session and toggles controls', (
    tester,
  ) async {
    final audio = FakeAudioCapture();
    final recognizer = FakeRecognizer();
    await tester.pumpWidget(
      HifdhApp(audioCapture: audio, recognizer: recognizer),
    );
    await pumpQuranLoaded(tester);

    expect(find.byKey(const Key('reader-brand-logo')), findsOneWidget);
    expect(find.text('سورة الفَاتِحة'), findsWidgets);
    expect(find.byKey(const Key('surah-selector')), findsOneWidget);
    expect(find.byKey(const Key('ayah-selector')), findsNothing);
    expect(find.byKey(const Key('page-label')), findsOneWidget);
    expect(find.text('صفحة 1'), findsOneWidget);
    expect(find.byKey(const Key('basmala-1-1')), findsOneWidget);
    expect(find.byKey(const Key('mushaf-boundary-1')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('mushaf-page-1')),
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
    expect(
      tester
          .widget<Wrap>(
            find.byKey(const Key('page-word-wrap-1-1')),
          )
          .alignment,
      WrapAlignment.center,
    );
    expect(find.byKey(const Key('hide-verses-toggle')), findsOneWidget);
    expect(
      find.byKey(const Key('memorization-challenge-button')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('progress-dashboard-button')), findsOneWidget);
    expect(find.text('ابدأ التسميع'), findsOneWidget);
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final bottomPanel = find.byKey(const Key('persistent-bottom-panel'));
    final microphoneStatus = find.byKey(const Key('microphone-status-card'));
    expect(bottomPanel, findsOneWidget);
    expect(microphoneStatus, findsOneWidget);
    expect(
      find.descendant(of: bottomPanel, matching: microphoneStatus),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('hide-verses-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hidden-word-1:1:1')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:1:2')), findsOneWidget);
    final hiddenWord = tester.widget<AnimatedContainer>(
      find.byKey(const Key('hidden-word-1:1:1')),
    );
    expect(
      (hiddenWord.decoration! as BoxDecoration).color,
      Colors.transparent,
    );

    await tester.tap(find.byKey(const Key('reveal-target-word')));
    await tester.pump();
    expect(find.byKey(const Key('visible-word-1:1:1')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:1:2')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reveal-target-ayah')));
    await tester.pump();
    expect(find.byKey(const Key('visible-word-1:1:3')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:2:1')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:7:5')), findsOneWidget);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump();
    expect(audio.isRunning, isTrue);
    expect(recognizer.initialized, isTrue);
    expect(find.text('إيقاف مؤقت'), findsOneWidget);
    expect(find.textContaining('الميكروفون يعمل'), findsOneWidget);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);
    expect(find.byKey(const Key('current-tajwid-hint')), findsNothing);

    final pcm = Uint8List(640);
    pcm[0] = 0xff;
    pcm[1] = 0x3f;
    final frame = AudioFrame(
      pcm16Bytes: pcm,
      sampleRateHz: 16000,
      channels: 1,
      elapsed: Duration.zero,
    );
    audio.emit(frame);
    audio.emit(frame);
    audio.emit(frame);
    await tester.pump();
    expect(find.text('0.1 ث'), findsOneWidget);

    for (var index = 3; index < 100; index++) {
      audio.emit(frame);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    expect(find.textContaining('سمع النموذج: «الحمد لله»'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('page-progress')),
          )
          .value,
      closeTo(.08, .01),
    );
    expect(find.byKey(const Key('visible-word-1:1:1')), findsOneWidget);
    expect(find.byKey(const Key('visible-word-1:1:2')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:1:3')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:1:4')), findsOneWidget);

    await tester.tap(find.text('إيقاف مؤقت'));
    await tester.pump();
    expect(audio.isRunning, isFalse);
    expect(find.text('متابعة التسميع'), findsOneWidget);
  });

  testWidgets('one spoken word is highlighted after one second of audio', (
    tester,
  ) async {
    final audio = FakeAudioCapture();
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: audio,
        recognizer: FakeRecognizer(transcript: 'الحمد'),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('hide-verses-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hidden-word-1:1:1')), findsOneWidget);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump();
    await emitInference(tester, audio, frameCount: 50);

    expect(find.byKey(const Key('visible-word-1:1:1')), findsOneWidget);
    expect(find.byKey(const Key('hidden-word-1:1:2')), findsOneWidget);
    expect(find.textContaining('سمع النموذج: «الحمد»'), findsOneWidget);
  });

  testWidgets('opens local progress and starts an easy memorization challenge',
      (tester) async {
    final audio = FakeAudioCapture();
    await tester.pumpWidget(
      HifdhApp(audioCapture: audio, recognizer: FakeRecognizer()),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('progress-dashboard-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('weekly-progress-chart')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('weekly-progress-chart'))))
        .pop();
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('memorization-challenge-button')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('difficulty-easy')), findsOneWidget);
    expect(find.byKey(const Key('difficulty-medium')), findsOneWidget);
    expect(find.byKey(const Key('difficulty-difficult')), findsOneWidget);
    expect(find.byKey(const Key('revision-start-hizb')), findsOneWidget);
    expect(find.byKey(const Key('revision-end-hizb')), findsOneWidget);
    expect(find.byKey(const Key('daily-session-1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('difficulty-easy')));
    await tester.tap(find.byKey(const Key('save-revision-plan')));
    await tester.pumpAndSettle();
    expect(audio.isRunning, isTrue);
    expect(find.byKey(const Key('active-challenge-banner')), findsOneWidget);
    expect(find.byKey(const Key('challenge-prompt-0')), findsOneWidget);
    expect(find.byKey(const Key('challenge-prompt-1')), findsOneWidget);
    expect(find.byKey(const Key('challenge-prompt-2')), findsOneWidget);
    expect(find.byKey(const Key('challenge-prompt-3')), findsNothing);

    await tester.tap(
      find.byKey(const Key('cancel-memorization-challenge')),
    );
    await tester.pumpAndSettle();
    expect(audio.isRunning, isFalse);
    expect(find.byKey(const Key('active-challenge-banner')), findsNothing);

    await tester.tap(find.byKey(const Key('progress-dashboard-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active-revision-plan-card')), findsOneWidget);
  });

  testWidgets('manual page navigation never cancels an active test',
      (tester) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('memorization-challenge-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-revision-plan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('active-challenge-banner')), findsOneWidget);

    await tester.drag(
      find.byKey(const Key('quran-page-view')),
      const Offset(600, 0),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('mushaf-page-2')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byKey(const Key('active-challenge-banner')), findsOneWidget);

    await tester.drag(
      find.byKey(const Key('quran-page-view')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('mushaf-page-1')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byKey(const Key('active-challenge-banner')), findsOneWidget);
  });

  testWidgets('shows and resets the percentage revised for each surah',
      (tester) async {
    final audio = FakeAudioCapture();
    await tester.pumpWidget(
      HifdhApp(audioCapture: audio, recognizer: FakeRecognizer()),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump();
    await emitInference(tester, audio);
    await tester.tap(find.text('إيقاف مؤقت'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('progress-dashboard-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('surah-revision-progress-button')),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const Key('surah-revision-progress-list')), findsOneWidget);
    expect(find.textContaining('تمت مراجعة'), findsWidgets);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('surah-revision-progress-1')),
          )
          .value,
      greaterThan(0),
    );

    await tester.tap(find.byKey(const Key('reset-surah-progress-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-reset-surah-1')));
    await tester.pumpAndSettle();

    expect(find.text('لم تبدأ مراجعتها بعد'), findsWidgets);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('surah-revision-progress-1')),
          )
          .value,
      0,
    );
  });

  testWidgets('shows and resets a stored mistake', (tester) async {
    final initialProgress = UserProgressSnapshot.empty.recordMistake(
      wordId: '1:1:3',
      surahNumber: 1,
      ayahNumber: 1,
      wordPosition: 2,
      pageNumber: 1,
      wordDisplay: 'رَبِّ',
      occurredAt: DateTime(2026, 9, 1, 12),
    );
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
      'onboarding.recitation_help.v1': true,
      'progress.revision_sessions.v1': initialProgress.encode(),
    });
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);
    await tester.tap(find.byKey(const Key('progress-dashboard-button')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('mistakes-log-button')),
      200,
      scrollable: find.descendant(
        of: find.byKey(const Key('progress-dashboard-list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.byKey(const Key('mistakes-log-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mistakes-log-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mistakes-history-list')), findsOneWidget);
    expect(find.byKey(const Key('mistake-1:1:3')), findsOneWidget);

    await tester.tap(find.byKey(const Key('reset-mistakes-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-reset-mistakes')));
    await tester.pumpAndSettle();
    expect((await UserProgressStore(SharedPreferencesAsync()).load()).mistakes,
        isEmpty);
  });

  testWidgets('persists the mistake vibration preference', (tester) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('reader-settings')));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const Key('mistake-vibration-toggle'));
    await tester.ensureVisible(toggle);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pump();

    expect(
      await SharedPreferencesAsync().getBool('reader.mistake_vibration.v1'),
      isFalse,
    );
  });

  testWidgets('resets only the current page and preserves other page progress',
      (tester) async {
    const pageTwoWordId = '2:1:1';
    const initialProgress = UserProgressSnapshot(
      <RevisionSessionRecord>[],
      revisedWordIds: {'1:1:1', pageTwoWordId},
    );
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
      'onboarding.recitation_help.v1': true,
      'progress.revision_sessions.v1': initialProgress.encode(),
    });
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('page-progress')),
          )
          .value,
      greaterThan(0),
    );
    await tester.tap(find.byKey(const Key('reader-settings')));
    await tester.pumpAndSettle();
    final resetPage = find.byKey(const Key('reset-current-page-progress'));
    await tester.ensureVisible(resetPage);
    await tester.tap(resetPage);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-reset-current-page')));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('page-progress')),
          )
          .value,
      0,
    );
    final stored = await UserProgressStore(SharedPreferencesAsync()).load();
    expect(stored.revisedWordIds, contains(pageTwoWordId));
    expect(stored.revisedWordIds, isNot(contains('1:1:1')));
  });

  testWidgets('recovers page 11 across multiple Android audio-source failures',
      (tester) async {
    final audio = FakeAudioCapture(remainingStartFailures: 2);
    await tester.pumpWidget(
      HifdhApp(audioCapture: audio, recognizer: FakeRecognizer()),
    );
    await pumpQuranLoaded(tester);

    // Page 11 was the reproducible device report. Two injected failures model
    // MIC and VOICE_RECOGNITION failing before the DEFAULT source succeeds.
    await tester.tap(find.byKey(const Key('page-navigation-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('page-jump-field')), '11');
    await tester.tap(find.byKey(const Key('page-jump-submit')));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 11'), findsOneWidget);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(audio.startAttempts, 3);
    expect(audio.isRunning, isTrue);
    expect(find.text('إيقاف مؤقت'), findsOneWidget);
    expect(find.textContaining('تعذّر تشغيل الميكروفون'), findsNothing);
  });

  testWidgets('shows the exact microphone failure stage and TypeError detail',
      (tester) async {
    final audio = FakeAudioCapture(permanentStartError: _sampleTypeError());
    await tester.pumpWidget(
      HifdhApp(audioCapture: audio, recognizer: FakeRecognizer()),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(audio.startAttempts, 3);
    expect(find.textContaining('microphone-start / type'), findsWidgets);
    expect(find.textContaining('List<int>'), findsWidgets);
  });

  testWidgets('keeps the surah picker and swipes between full Quran pages', (
    tester,
  ) async {
    final audio = FakeAudioCapture();
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: audio,
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    expect(find.byKey(const Key('ayah-selector')), findsNothing);
    expect(find.byKey(const Key('quran-page-view')), findsOneWidget);
    expect(find.byKey(const Key('next-page')), findsNothing);

    await tester.tap(find.byKey(const Key('surah-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('surah-option-2')));
    await tester.pumpAndSettle();

    expect(find.text('سورة البَقَرَة'), findsWidgets);
    expect(find.text('صفحة 2'), findsOneWidget);
    expect(find.byKey(const Key('basmala-2-2')), findsOneWidget);

    await tester.tap(find.text('ابدأ التسميع'));
    await tester.pump();
    expect(audio.isRunning, isTrue);

    await tester.drag(
      find.byKey(const Key('quran-page-view')),
      const Offset(500, 0),
    );
    await tester.pumpAndSettle();
    expect(audio.isRunning, isTrue);
    expect(find.text('إيقاف مؤقت'), findsOneWidget);
    expect(find.text('صفحة 3'), findsOneWidget);
    expect(find.byKey(const Key('basmala-3-2')), findsNothing);
    expect(find.byKey(const Key('fixed-mushaf-lines-3')), findsOneWidget);
    expect(find.byKey(const Key('mushaf-line-3-2-0')), findsOneWidget);
    expect(find.byKey(const Key('mushaf-line-3-2-14')), findsOneWidget);
    expect(find.byKey(const Key('page-word-wrap-3-2')), findsNothing);
    expect(
      tester
          .widget<Padding>(
            find.byKey(const Key('mushaf-page-padding-3')),
          )
          .padding,
      const EdgeInsets.fromLTRB(16, 10, 16, 8),
    );
    expect(find.byKey(const Key('ayah-selector')), findsNothing);

    await tester.tap(find.byKey(const Key('page-navigation-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('page-jump-field')), '11');
    await tester.tap(find.byKey(const Key('page-jump-submit')));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 11'), findsOneWidget);
    expect(audio.isRunning, isTrue);
    expect(find.text('إيقاف مؤقت'), findsOneWidget);
  });

  testWidgets('jumps directly to a typed Mushaf page', (tester) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('page-navigation-button')));
    await tester.pumpAndSettle();
    expect(find.text('الانتقال في المصحف'), findsOneWidget);
    expect(find.byKey(const Key('page-jump-field')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('page-jump-field')), '604');
    await tester.tap(find.byKey(const Key('page-jump-submit')));
    await tester.pumpAndSettle();

    expect(find.text('صفحة 604'), findsOneWidget);
    expect(find.byKey(const Key('mushaf-page-604')), findsOneWidget);
  });

  testWidgets('merges every source page range into physical Mushaf pages',
      (tester) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    Future<void> jumpTo(String page) async {
      await tester.tap(find.byKey(const Key('page-navigation-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('page-jump-field')), page);
      await tester.tap(find.byKey(const Key('page-jump-submit')));
      await tester.pumpAndSettle();
    }

    await jumpTo('85');
    expect(find.text('صفحة 85'), findsOneWidget);
    expect(find.byKey(const Key('visible-word-4:44:1')), findsOneWidget);
    expect(find.byKey(const Key('mushaf-page-85-86')), findsNothing);

    await jumpTo('86');
    expect(find.text('صفحة 86'), findsOneWidget);
    expect(find.byKey(const Key('visible-word-4:45:1')), findsOneWidget);

    await jumpTo('95');
    final marker = find.byKey(const Key('ayah-marker-4-101'));
    expect(marker, findsOneWidget);
    expect(
      find.descendant(of: marker, matching: find.text('101')),
      findsOneWidget,
    );
    expect(tester.getSize(marker).width, greaterThanOrEqualTo(26));
  });

  testWidgets('jumps by hizb, rubu, nisf, and thumun boundaries', (
    tester,
  ) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('page-navigation-button')));
    await tester.pumpAndSettle();
    expect(find.text('بداية الحزب'), findsOneWidget);
    expect(find.text('الثمن الأول'), findsOneWidget);
    expect(find.text('الربع'), findsOneWidget);
    expect(find.text('النصف'), findsOneWidget);
    expect(find.text('ثلاثة أرباع الحزب'), findsOneWidget);

    await tester.tap(find.byKey(const Key('hizb-position-2')));
    await tester.pumpAndSettle();
    expect(find.textContaining('الصفحة 5'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hizb-jump-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mushaf-boundary-3')), findsOneWidget);

    expect(find.text('صفحة 5'), findsOneWidget);
    expect(find.textContaining('حزب 1'), findsOneWidget);
  });

  testWidgets('small-surah pages use unique basmalas without crashing', (
    tester,
  ) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('surah-selector')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('surah-option-112')),
      700,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('surah-option-112')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('صفحة 604'), findsOneWidget);
    expect(find.byKey(const Key('basmala-604-112')), findsOneWidget);
    expect(find.byKey(const Key('basmala-604-113')), findsOneWidget);
    expect(find.byKey(const Key('basmala-604-114')), findsOneWidget);
    expect(find.byKey(const Key('fixed-mushaf-lines-604')), findsOneWidget);
    expect(find.byKey(const Key('page-word-wrap-604-112')), findsNothing);
    expect(find.byKey(const Key('mushaf-line-604-112-0')), findsOneWidget);
    expect(
      tester
          .widget<Row>(find.byKey(const Key('mushaf-line-604-112-0')))
          .mainAxisAlignment,
      MainAxisAlignment.spaceBetween,
    );
  });

  testWidgets('fixed Mushaf pages fit a narrow phone viewport', (tester) async {
    tester.view.physicalSize = const Size(393, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    Future<void> jumpTo(String page) async {
      await tester.tap(find.byKey(const Key('page-navigation-button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('page-jump-field')), page);
      await tester.tap(find.byKey(const Key('page-jump-submit')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Mushaf page $page');
    }

    await jumpTo('501');
    expect(find.byKey(const Key('fixed-mushaf-lines-501')), findsOneWidget);
    await jumpTo('603');
    expect(find.byKey(const Key('fixed-mushaf-lines-603')), findsOneWidget);
    await jumpTo('604');
    expect(find.byKey(const Key('fixed-mushaf-lines-604')), findsOneWidget);
  });

  testWidgets('reader settings keep a fixed Mushaf layout and enable dark mode',
      (
    tester,
  ) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('reader-settings')));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات القراءة'), findsOneWidget);
    expect(find.byKey(const Key('fixed-mushaf-layout-setting')), findsNothing);
    expect(find.byKey(const Key('font-increase')), findsNothing);
    expect(find.byKey(const Key('font-decrease')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('mushaf-page-1')),
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('dark-mode-toggle')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byKey(const Key('mushaf-page-1'))))
          .brightness,
      Brightness.dark,
    );
    expect(
      await SharedPreferencesAsync().getBool('appearance.dark_mode.v1'),
      isTrue,
    );
  });

  testWidgets('restores the saved dark mode after app restart', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
      'onboarding.recitation_help.v1': true,
      'appearance.dark_mode.v1': true,
    });

    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);
    await tester.pumpAndSettle();

    expect(
      Theme.of(tester.element(find.byKey(const Key('mushaf-page-1'))))
          .brightness,
      Brightness.dark,
    );
  });

  testWidgets('privacy policy is available from reader settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('reader-settings')));
    await tester.pumpAndSettle();
    final policySetting = find.byKey(const Key('privacy-policy-setting'));
    await tester.ensureVisible(policySetting);
    await tester.tap(policySetting);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('privacy-policy-screen')), findsOneWidget);
    expect(find.text('سياسة الخصوصية'), findsOneWidget);
    expect(find.text('الميكروفون والصوت'), findsOneWidget);
  });

  testWidgets('sources and credits are available from reader settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      HifdhApp(
        audioCapture: FakeAudioCapture(),
        recognizer: FakeRecognizer(),
      ),
    );
    await pumpQuranLoaded(tester);

    await tester.tap(find.byKey(const Key('reader-settings')));
    await tester.pumpAndSettle();
    final creditsSetting = find.byKey(const Key('credits-setting'));
    await tester.ensureVisible(creditsSetting);
    await tester.tap(creditsSetting);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('credits-screen')), findsOneWidget);
    expect(find.text('حول ثَبِّتْ والمصادر'), findsOneWidget);
    expect(find.byKey(const Key('credits-no-endorsement')), findsOneWidget);
    await tester.fling(
      find.byKey(const Key('credits-screen')),
      const Offset(0, -2400),
      1200,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-source-licenses')), findsOneWidget);
    expect(find.byKey(const Key('open-credits-website')), findsOneWidget);
  });
}
