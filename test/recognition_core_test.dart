import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/audio/audio_frame.dart';
import 'package:quran_warsh_hifdh/core/recognition/ctc_vocabulary.dart';
import 'package:quran_warsh_hifdh/core/recognition/recitation_progress_tracker.dart';
import 'package:quran_warsh_hifdh/core/recognition/rolling_audio_buffer.dart';

void main() {
  test('explicit starting position rejects a different ayah on the same page',
      () {
    final tracker = RecitationProgressTracker(
      const ['الحمد', 'لله', 'رب', 'العالمين', 'الرحمان', 'الرحيم'],
      startWordIndex: 0,
    );
    expect(tracker.track('الرحمان الرحيم').acceptedWordIndices, isEmpty);
    expect(tracker.track('الحمد').acceptedWordIndices, {0});
    expect(tracker.track('الحمد لله رب').acceptedWordIndices, {0, 1, 2});
  });

  test('chosen ayah stays anchored through a reset', () {
    final tracker = RecitationProgressTracker(
      const ['الحمد', 'لله', 'رب', 'العالمين', 'الرحمان', 'الرحيم'],
      startWordIndex: 4,
    );
    expect(tracker.track('الحمد لله').acceptedWordIndices, isEmpty);
    expect(tracker.track('الرحمان').acceptedWordIndices, {4});
    tracker.reset();
    expect(tracker.activeWordIndex, 4);
    expect(tracker.track('الرحمان الرحيم').acceptedWordIndices, {4, 5});
  });

  test('a new final word advances immediately with preceding local context',
      () {
    final tracker = RecitationProgressTracker(
        const ['الحمد', 'لله', 'رب', 'العالمين'],
        startWordIndex: 0);
    tracker.track('الحمد لله');
    expect(tracker.track('الحمد لله رب').acceptedWordIndices, {0, 1, 2});
    expect(tracker.activeWordIndex, 3);
  });

  test('regular revision can recognize the ending past an unresolved word', () {
    final tracker = RecitationProgressTracker(const [
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'الرحمان',
      'الرحيم',
      'ملك',
      'يوم',
      'الدين'
    ], startWordIndex: 0, errorConfirmations: 2);
    tracker.track('الحمد لله بحر');
    tracker.track('الحمد لله بحر');
    final blocked = tracker.track('الحمد لله بحر');
    expect(blocked.errorWordIndices, contains(2));
    final ending = tracker.track('ملك يوم الدين', allowPageEndRelocation: true);
    expect(ending.reachedPageEnd, isTrue);
    expect(ending.acceptedWordIndices, {0, 1, 6, 7, 8});
    expect(ending.errorWordIndices, contains(2));
    expect(tracker.track('').reachedPageEnd, isFalse);
    expect(
        tracker.track('كلام آخر', allowPageEndRelocation: true).reachedPageEnd,
        isFalse);
  });

  test('page ending relocation needs an exact unambiguous phrase', () {
    final tracker = RecitationProgressTracker(const [
      'بداية',
      'غير',
      'المغضوب',
      'عليهم',
      'ولا',
      'الضالين',
      'وسط',
      'غير',
      'المغضوب',
      'عليهم',
      'ولا',
      'الضالين'
    ], startWordIndex: 0);
    for (final phrase in [
      'الضالين',
      'عليهم ولا الضالين',
      'غير المغضوب عليهم ولا الضالين',
      'وسط غير المغضوب عليهم ولا المؤمنين'
    ]) {
      expect(tracker.track(phrase, allowPageEndRelocation: true).reachedPageEnd,
          isFalse);
    }
    final ending = tracker.track('وسط غير المغضوب عليهم ولا الضالين',
        allowPageEndRelocation: true);
    expect(ending.reachedPageEnd, isTrue);
    expect(ending.acceptedWordIndices, {6, 7, 8, 9, 10, 11});
  });

  test('saved ending words do not turn a page until heard again', () {
    final tracker = RecitationProgressTracker(
        const ['الحمد', 'لله', 'رب', 'العالمين', 'الرحمان', 'الرحيم'],
        initiallyAcceptedWordIndices: const [3, 4, 5], startWordIndex: 0);
    expect(tracker.track('الحمد', allowPageEndRelocation: true).reachedPageEnd,
        isFalse);
    expect(
        tracker
            .track('العالمين الرحمان الرحيم', allowPageEndRelocation: true)
            .reachedPageEnd,
        isTrue);
    tracker.reset();
    expect(tracker.track('', allowPageEndRelocation: true).reachedPageEnd,
        isFalse);
  });

  test('a selected final word is enough when the live cursor reaches it', () {
    final tracker = RecitationProgressTracker(const ['ملك', 'يوم', 'الدين'],
        startWordIndex: 2);
    final ending = tracker.track('الدين', allowPageEndRelocation: true);
    expect(ending.reachedPageEnd, isTrue);
    expect(ending.acceptedWordIndices, {2});
    expect(
        RecitationProgressTracker(const [])
            .track('الدين', allowPageEndRelocation: true)
            .reachedPageEnd,
        isFalse);
  });

  test('short inference snapshots contain newest samples after wraparound', () {
    final buffer = RollingAudioBuffer(sampleRateHz: 4, windowSeconds: 2);
    buffer.add(_frame(
        [0, 8192, 16384, 24576, 0, -8192, -16384, -24576, 8192, 0],
        sampleRate: 4));
    expect(
        buffer.snapshot(maximumSamples: 4), orderedEquals([-.5, -.75, .25, 0]));
    expect(buffer.snapshot(), hasLength(8));
  });

  test('CTC decoder collapses repeats but preserves blank-separated letters',
      () {
    final vocabulary = CtcVocabulary.fromJson(
      '{"<pad>":0,"<unk>":1,"|":2,"ل":3,"ه":4}',
    );
    expect(vocabulary.decodeCtc([3, 3, 0, 3, 4, 2, 4]), 'لله ه');
  });

  test('CTC decoder joins SentencePiece word-boundary tokens', () {
    final vocabulary = CtcVocabulary.fromJson(
      '{"format":"sentencepiece","blank_id":4,'
      '"tokens":["<unk>","ملك","▁يوم","▁الدين"]}',
    );
    expect(vocabulary.size, 5);
    expect(vocabulary.decodeCtc([1, 1, 4, 2, 2, 3]), 'ملك يوم الدين');
  });

  test('rolling PCM buffer is ready after the default one-second minimum', () {
    final buffer = RollingAudioBuffer(
      sampleRateHz: 4,
      windowSeconds: 2,
    );
    buffer.add(_frame([0, 8192, 16384, 24576], sampleRate: 4));
    expect(buffer.isReady, isTrue);
    final first = buffer.snapshot()!;
    expect(first.length, 4);
    expect(first, orderedEquals([0, 0.25, 0.5, 0.75]));

    buffer.add(_frame(List<int>.filled(8, -8192), sampleRate: 4));
    expect(buffer.length, 8);
    expect(buffer.snapshot(), hasLength(8));
  });

  test('recitation progress is monotonic and tolerates small ASR errors', () {
    final tracker = RecitationProgressTracker([
      'بسم',
      'الله',
      'الرحمان',
      'الرحيم',
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'ملك',
      'يوم',
      'الدين',
    ]);
    expect(tracker.accept('بسم الله الرحمان الرحيم'), 4);
    expect(tracker.accept('الرحمن الرحيم الحمد لله رب العالمين'),
        greaterThanOrEqualTo(8));
    final progressed = tracker.completedWords;
    expect(tracker.accept('كلام مختلف تماما'), progressed);
    expect(tracker.accept('ملك يوم الدين'), 11);
    expect(tracker.accept('بسم الله'), 11);
  });

  test('progress rejects the Hafs maaliki variant at the Warsh malik word', () {
    final tracker = RecitationProgressTracker([
      'الرحمان',
      'الرحيم',
      'ملك',
      'يوم',
      'الدين',
    ]);
    expect(tracker.accept('الرحمان الرحيم'), 2);
    expect(tracker.accept('مالك يوم الدين'), 2);
    expect(tracker.accept('ملك يوم الدين'), 5);
  });

  test('progress never reveals an omitted next reference word', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
    ]);

    expect(tracker.accept('الحمد لله'), 2);
    expect(tracker.accept('الحمد لله'), 2);
    expect(tracker.accept('الحمد لله رب'), 3);
  });

  test('persisted word indices seed the tracker at the next missing word', () {
    final tracker = RecitationProgressTracker(
      const ['الحمد', 'لله', 'رب', 'العالمين'],
      initiallyAcceptedWordIndices: const [0, 1],
    );

    expect(tracker.acceptedWordIndices, {0, 1});
    expect(tracker.activeWordIndex, 2);
    expect(tracker.track('رب').acceptedWordIndices, {0, 1, 2});
  });

  test('tracking can begin anywhere and return to an earlier ayah', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'الرحمان',
      'الرحيم',
      'ملك',
      'يوم',
      'الدين',
      'اياك',
      'نعبد',
    ]);

    final later = tracker.track('ملك يوم الدين');
    expect(later.acceptedWordIndices, containsAll([6, 7, 8]));
    expect(later.activeWordIndex, 9);

    final earlier = tracker.track('الحمد لله رب');
    expect(earlier.acceptedWordIndices, containsAll([0, 1, 2, 6, 7, 8]));
    expect(earlier.activeWordIndex, 9);
    expect(earlier.relocated, isFalse);
  });

  test('an anchored correct single word can release a stuck cursor', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
    ]);

    expect(tracker.track('الحمد لله').acceptedWordIndices, {0, 1});
    expect(tracker.track('رب').acceptedWordIndices, {0, 1, 2});
  });

  test('one unambiguous word can establish progress anywhere on the page', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'الرحمان',
    ]);

    final update = tracker.track('العالمين');
    expect(update.acceptedWordIndices, {3});
    expect(update.activeWordIndex, 4);
    expect(update.relocated, isTrue);
  });

  test('one repeated word waits instead of choosing an arbitrary occurrence',
      () {
    final tracker = RecitationProgressTracker(['قال', 'رب', 'قال']);

    final update = tracker.track('قال');
    expect(update.acceptedWordIndices, isEmpty);
    expect(update.errorWordIndices, isEmpty);
  });

  test('a likely wrong word requires repeated evidence and clears on retry',
      () {
    final tracker = RecitationProgressTracker([
      'واحد',
      'اثنان',
      'ثلاثة',
      'اربعة',
    ]);

    for (var attempt = 0; attempt < 4; attempt++) {
      expect(tracker.track('واحد اثنان مختلف').errorWordIndices, isEmpty);
    }
    final repeated = tracker.track('واحد اثنان مختلف');
    expect(repeated.errorWordIndices, {2});
    expect(repeated.hasPossibleMistake, isTrue);

    final corrected = tracker.track('واحد اثنان ثلاثة');
    expect(corrected.errorWordIndices, isEmpty);
    expect(corrected.acceptedWordIndices, containsAll([0, 1, 2]));
  });

  test('page 82 hakim does not accept halim or turn the page', () {
    for (final transcript in [
      'والله عليم حليم',
      'و الله عليم حليم',
      'وَاللَّهُ عَلِيمٌ حَلِيمٌ',
      'والله عليمحليم',
    ]) {
      final tracker = RecitationProgressTracker(
        const ['والله', 'عليم', 'حكيم'],
      );
      final update = tracker.track(transcript, allowPageEndRelocation: true);
      expect(update.acceptedWordIndices, isNot(contains(2)),
          reason: transcript);
      expect(update.reachedPageEnd, isFalse, reason: transcript);
    }
  });

  test(
      'a final halim substitution keeps five confirmations and clears on hakim',
      () {
    final tracker = RecitationProgressTracker(
      const ['والله', 'عليم', 'حكيم'],
      startWordIndex: 0,
    );
    expect(tracker.errorConfirmations, 5);
    tracker.track('والله عليم');
    for (var attempt = 0; attempt < 4; attempt++) {
      final update =
          tracker.track('والله عليم حليم', allowPageEndRelocation: true);
      expect(update.acceptedWordIndices, {0, 1});
      expect(update.errorWordIndices, isEmpty);
      expect(update.reachedPageEnd, isFalse);
    }
    final confirmed =
        tracker.track('والله عليم حليم', allowPageEndRelocation: true);
    expect(confirmed.acceptedWordIndices, {0, 1});
    expect(confirmed.errorWordIndices, {2});
    expect(confirmed.reachedPageEnd, isFalse);

    final corrected = tracker.track('حكيم', allowPageEndRelocation: true);
    expect(corrected.acceptedWordIndices, {0, 1, 2});
    expect(corrected.errorWordIndices, isEmpty);
    expect(corrected.reachedPageEnd, isTrue);
  });

  test('hakim and halim stay distinct in both directions and word forms', () {
    for (final (expected, actual) in [
      ('حكيم', 'حليم'),
      ('حليم', 'حكيم'),
      ('حكيما', 'حليما'),
      ('حليما', 'حكيما'),
      ('الحكيم', 'الحليم'),
      ('الحليم', 'الحكيم'),
    ]) {
      final tracker = RecitationProgressTracker(
        ['واحد', 'اثنان', expected],
        startWordIndex: 0,
      );
      tracker.track('واحد اثنان');
      final wrong = tracker.track('واحد اثنان $actual');
      expect(wrong.acceptedWordIndices, {0, 1}, reason: '$expected / $actual');
      expect(wrong.reachedPageEnd, isFalse);
      final correct = tracker.track(expected);
      expect(correct.acceptedWordIndices, {0, 1, 2});
      expect(correct.reachedPageEnd, isTrue);
    }
  });

  test('intermittent ASR mismatch never accumulates into a red error', () {
    final tracker = RecitationProgressTracker([
      'واحد',
      'اثنان',
      'ثلاثة',
      'اربعة',
    ]);

    expect(tracker.track('واحد اثنان مختلف').errorWordIndices, isEmpty);
    expect(tracker.track('عبارة مستقلة').errorWordIndices, isEmpty);
    for (var attempt = 0; attempt < 4; attempt++) {
      expect(tracker.track('واحد اثنان مختلف').errorWordIndices, isEmpty);
    }
    final corrected = tracker.track('ثلاثة');
    expect(corrected.errorWordIndices, isEmpty);
    expect(corrected.acceptedWordIndices, containsAll([0, 1, 2]));
  });

  test('an unresolved mistake blocks every later word until correction', () {
    final tracker = RecitationProgressTracker([
      'واحد',
      'اثنان',
      'ثلاثة',
      'اربعة',
      'خمسة',
      'ستة',
      'سبعة',
    ]);

    for (var attempt = 0; attempt < 5; attempt++) {
      tracker.track('واحد اثنان مختلف اربعة خمسة ستة سبعة');
    }
    final attemptedSkip = tracker.track('اربعة خمسة ستة سبعة');
    expect(attemptedSkip.acceptedWordIndices, {0, 1});
    expect(attemptedSkip.errorWordIndices, {2});

    final corrected = tracker.track('ثلاثة اربعة خمسة ستة سبعة');
    expect(corrected.errorWordIndices, isEmpty);
    expect(corrected.acceptedWordIndices, {0, 1, 2, 3, 4, 5, 6});
  });

  test('common Arabic ASR spellings still accept correctly recited words', () {
    final tracker = RecitationProgressTracker([
      'ءامنا',
      'بالله',
      'واشهد',
      'بانا',
      'مسلمون',
    ]);

    final update = tracker.track('اما بالله واشهد بأننا مسلمون');
    expect(update.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(update.errorWordIndices, isEmpty);
  });

  test('a joined CTC vocative is split using adjacent Quran words', () {
    final tracker = RecitationProgressTracker([
      'وإذ',
      'قالت',
      'الملائكة',
      'يا',
      'مريم',
    ]);

    final update = tracker.track('واذ قالت الملائكة يامريم');
    expect(update.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(update.errorWordIndices, isEmpty);
  });

  test('a joined token with three ambiguous page splits never crashes', () {
    final tracker = RecitationProgressTracker([
      'ا',
      'بت',
      'فاصل',
      'اب',
      'ت',
      'فاصل',
      'ا',
      'بت',
    ]);

    expect(() => tracker.track('ابت'), returnsNormally);
  });

  test('separated ASR vocatives merge into KFGQPC Quran words', () {
    final maryam = RecitationProgressTracker([
      'واذ',
      'قالت',
      'الملايكة',
      'يامريم',
      'ان',
    ]);
    final maryamUpdate = maryam.track('واذ قالت الملائكة يا مريم ان');
    expect(maryamUpdate.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(maryamUpdate.errorWordIndices, isEmpty);

    final isa = RecitationProgressTracker([
      'قال',
      'الله',
      'ياعيسى',
      'ابن',
      'مريم',
    ]);
    final isaUpdate = isa.track('قال الله يا عيسى ابن مريم');
    expect(isaUpdate.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(isaUpdate.errorWordIndices, isEmpty);
  });

  test('Warsh source spelling and conventional ASR spelling align', () {
    final tracker = RecitationProgressTracker([
      'واذ',
      'قالت',
      'الملايكة',
      'يامريم',
      'قال',
      'رب',
      'اجعل',
      'لي',
      'ءاية',
      'اذا',
      'قضىا',
      'امرا',
    ]);

    final first = tracker.track('وإذ قالت الملائكة يامريم');
    expect(first.acceptedWordIndices, {0, 1, 2, 3});
    expect(first.errorWordIndices, isEmpty);

    final second = tracker.track('قال رب اجعل لي آية');
    expect(second.acceptedWordIndices, containsAll([4, 5, 6, 7, 8]));
    expect(second.errorWordIndices, isEmpty);

    final third = tracker.track('إذا قضى أمرا');
    expect(third.acceptedWordIndices, containsAll([9, 10, 11]));
    expect(third.errorWordIndices, isEmpty);
  });

  test('the active repeated فان and اذا accept an exact single-word retry', () {
    final tracker = RecitationProgressTracker([
      'قل',
      'اطيعوا',
      'الله',
      'والرسول',
      'فان',
      'تولوا',
      'فان',
      'الله',
      'اذا',
      'قضىا',
      'اذا',
    ]);

    expect(
      tracker.track('قل اطيعوا الله والرسول').acceptedWordIndices,
      {0, 1, 2, 3},
    );
    expect(tracker.track('فإن').acceptedWordIndices, contains(4));
    expect(tracker.track('تولوا').acceptedWordIndices, contains(5));
    expect(tracker.track('فإن').acceptedWordIndices, contains(6));
    expect(tracker.track('الله').acceptedWordIndices, contains(7));
    expect(tracker.track('إذا').acceptedWordIndices, contains(8));
    expect(tracker.track('قضى').acceptedWordIndices, contains(9));
    expect(tracker.track('إذا').acceptedWordIndices, contains(10));
  });

  test('KFGQPC لهو accepts conventional ASR له', () {
    final tracker = RecitationProgressTracker([
      'فانما',
      'يقول',
      'لهو',
      'كن',
      'فيكون',
    ]);

    final update = tracker.track('فإنما يقول له كن فيكون');
    expect(update.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(update.errorWordIndices, isEmpty);
  });

  test('the observed 3:48 ASR forms align without lowering global matching',
      () {
    final tracker = RecitationProgressTracker([
      'وابري',
      'الاكمه',
      'والابرص',
      'واحي',
      'الموتىا',
    ]);

    final update = tracker.track('ويبرئ لكهما وبرص وحيي الموت');
    expect(update.acceptedWordIndices, {0, 1, 2, 3, 4});
    expect(update.errorWordIndices, isEmpty);
  });

  test('3:48 naql accepts observed Warsh forms but rejects Hafs surfaces', () {
    final warsh = RecitationProgressTracker([
      'باذن',
      'الله',
      'وابري',
      'الاكمه',
      'والابرص',
      'واحي',
    ]);
    final warshUpdate = warsh.track('باذن الله ويبري لكهما وبرص وحيي');
    expect(warshUpdate.acceptedWordIndices, {0, 1, 2, 3, 4, 5});
    expect(warshUpdate.errorWordIndices, isEmpty);

    final hafs = RecitationProgressTracker([
      'باذن',
      'الله',
      'وابري',
      'الاكمه',
      'والابرص',
      'واحي',
    ]);
    final hafsUpdate = hafs.track('باذن الله ويبري الاكمه والابرص وحيي');
    expect(hafsUpdate.acceptedWordIndices, isNot(contains(3)));
    expect(hafsUpdate.acceptedWordIndices, isNot(contains(4)));

    final startsAtWord = RecitationProgressTracker([
      'الاكمه',
      'والابرص',
      'واحي',
    ]);
    final startUpdate = startsAtWord.track('الاكمه والبرص وحيي');
    expect(startUpdate.acceptedWordIndices, {0, 1, 2});
  });

  test('an anchored session cannot skip an unresolved passage', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'الرحمان',
      'الرحيم',
      'ملك',
      'يوم',
      'الدين',
    ]);

    expect(tracker.track('الحمد لله').activeWordIndex, 2);
    final skipped = tracker.track('ملك يوم الدين');
    expect(skipped.acceptedWordIndices, {0, 1});
    expect(skipped.activeWordIndex, 2);
  });

  test('a single nearby word cannot jump over the active word', () {
    final tracker = RecitationProgressTracker([
      'الحمد',
      'لله',
      'رب',
      'العالمين',
      'الرحمان',
    ]);

    expect(tracker.track('الحمد لله').acceptedWordIndices, {0, 1});
    final attemptedSkip = tracker.track('العالمين');
    expect(attemptedSkip.acceptedWordIndices, {0, 1});
    expect(attemptedSkip.activeWordIndex, 2);
  });

  test('an omitted word blocks the later page 82 phrase', () {
    final tracker = RecitationProgressTracker([
      'والمحصنات',
      'من',
      'النساء',
      'الا',
      'ما',
      'ملكت',
      'ايمانكم',
      'كتاب',
      'الله',
      'عليكم',
      'واحل',
      'لكم',
      'ما',
      'وراء',
      'ذالكمو',
      'ان',
      'تبتغوا',
      'باموالكم',
    ]);

    final first = tracker.track(
      'والمحصنات من النساء الا ما ملكت ايمانكم',
    );
    expect(first.acceptedWordIndices, {0, 1, 2, 3, 4, 5, 6});

    final omitted = tracker.track(
      'كتاب الله عليكم واحل لكم ما وراء ان تبتغوا باموالكم',
    );
    expect(omitted.acceptedWordIndices, {
      for (var index = 0; index <= 13; index++) index,
    });
    expect(omitted.acceptedWordIndices, isNot(contains(15)));
    expect(omitted.activeWordIndex, 14);
  });

  test('observed Warsh and CTC boundary forms align without passage skips', () {
    final cases = <(List<String>, String)>[
      ((['من', 'ان', 'تامنه', 'بقنطار']), 'منتمانه بقنطار'),
      ((['ليس', 'علينا', 'في', 'الامين', 'سبيل']), 'ليس علينا في الاميين سبيل'),
      ((['اذ', 'اوى', 'الفتية']), 'اذاوى الفتية'),
      ((['افاين', 'مات', 'او', 'قتل']), 'افان مات او قتل'),
      ((['افاين', 'مات', 'او', 'قتل']), 'افا مات او قتل'),
      ((['كانوا', 'غزى', 'لو', 'كانوا']), 'كانوا غزا لو كانوا'),
      (
        (['سل', 'بني', 'اسراءيل', 'كم', 'ااتيناهم']),
        'سل بني اسراءيل كما ااتيناهم'
      ),
      ((['والتي', 'ياتين', 'الفاحشة']), 'واللاتي ياتين الفاحشة'),
      ((['والتي', 'ياتين', 'الفاحشة']), 'و اللاتي ياتين الفاحشة'),
      ((['اني', 'تبت', 'الان']), 'اني تبتلان'),
      ((['من', 'امركم', 'مرفقا']), 'منمركم مرفقا'),
      ((['فاتت', 'اكلها', 'ضعفين']), 'فاتتك لها ضعفين'),
      ((['فابوا', 'ان', 'يضيفوهما']), 'فابوين يضيفوهما'),
      (
        (['سيقول', 'السفهاء', 'من', 'الناس', 'ما', 'ولياهم', 'عن', 'قبلتهم']),
        'سيقول السفهاء من الناس ماولهم عن قبلتهم'
      ),
      (
        (['سيقول', 'السفهاء', 'من', 'الناس', 'ما', 'ولياهم', 'عن', 'قبلتهم']),
        'سيقول السفهاء من الناس ما ولاهم عن قبلتهم'
      ),
      ((['فجعله', 'غثاء', 'احوي']), 'فجعله غثاء نحوي'),
      ((['الم', 'نجعل', 'له', 'عينين']), 'الم نجعل له عينين'),
      ((['الم', 'نجعل', 'له', 'عينين']), 'الم نجعله عينين'),
      ((['الم', 'نجعل', 'له', 'عينين']), 'الم تجعل له عينين'),
      ((['الم', 'نجعل', 'له', 'عينين']), 'الم تجعله عينين'),
      ((['ذلك', 'الكتاب']), 'ذالك الكتاب'),
      ((['ذلكم', 'الله']), 'ذالكم الله'),
      ((['الربواا', 'لا', 'يقومون']), 'الربا لا يقومون'),
    ];

    for (final (reference, transcript) in cases) {
      final update = RecitationProgressTracker(reference).track(transcript);
      expect(
        update.acceptedWordIndices,
        {for (var index = 0; index < reference.length; index++) index},
        reason: '$reference ← $transcript',
      );
      expect(update.errorWordIndices, isEmpty);
    }
  });

  test('all muqatta spellings accept their spoken letter names', () {
    const cases = <String, String>{
      'الم': 'ألف لام ميم',
      'المص': 'ألف لام ميم صاد',
      'الر': 'ألف لام را',
      'المر': 'ألف لام ميم را',
      'كهيعص': 'كاف ها يا عين صاد',
      'طه': 'طا ها',
      'طسم': 'طا سين ميم',
      'طس': 'طا سين',
      'يس': 'يا سين',
      'حم': 'حا ميم',
      'عسق': 'عين سين قاف',
    };

    for (final entry in cases.entries) {
      final tracker = RecitationProgressTracker([entry.key, 'تنزيل']);
      final update = tracker.track('${entry.value} تنزيل');
      expect(update.acceptedWordIndices, {0, 1}, reason: entry.key);
    }
  });
}

AudioFrame _frame(List<int> samples, {required int sampleRate}) {
  final bytes = Uint8List(samples.length * 2);
  final data = ByteData.sublistView(bytes);
  for (var index = 0; index < samples.length; index++) {
    data.setInt16(index * 2, samples[index], Endian.little);
  }
  return AudioFrame(
    pcm16Bytes: bytes,
    sampleRateHz: sampleRate,
    channels: 1,
    elapsed: Duration.zero,
  );
}
