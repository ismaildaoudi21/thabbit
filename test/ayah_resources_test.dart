import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quran_warsh_hifdh/core/audio/ayah_audio.dart';
import 'package:quran_warsh_hifdh/core/quran/ayah_resources.dart';
import 'package:quran_warsh_hifdh/core/quran/mushaf_script.dart';
import 'package:quran_warsh_hifdh/core/quran/warsh_quran.dart';
import 'package:quran_warsh_hifdh/features/reader/ayah_details_screen.dart';
import 'package:quran_warsh_hifdh/features/reader/quran_search_screen.dart';
import 'package:quran_warsh_hifdh/features/reader/mushaf_listening_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AyahResources resources;
  late WarshQuranPack quran;
  final calls = <MethodCall>[];
  final saved = <String>{};
  var state = 'stopped';
  var currentClip = 0;
  var failDownload = false;
  Completer<bool>? pendingDownload;
  var downloading = false;
  String identity(MethodCall c) =>
      '${(c.arguments as Map)['reciter']}:${(c.arguments as Map)['surah']}';

  setUpAll(() async {
    resources = await AyahResources.load();
    quran = await WarshQuranPack.loadAsset();
  });
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    // These tests check navigation against the source (Maghribi) text.
    MushafScriptSetting.notifier.value = MushafScript.maghribi;
    addTearDown(() => MushafScriptSetting.notifier.value =
        MushafScriptSetting.defaultScript);
    calls.clear();
    saved.clear();
    state = 'stopped';
    currentClip = 0;
    failDownload = false;
    pendingDownload = null;
    downloading = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(AyahAudio.channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'cacheSurah':
          final isSaved = saved.contains(identity(call));
          final total = ((call.arguments as Map)['clips'] as List).length;
          return {
            'saved': isSaved,
            'complete': isSaved ? total : 0,
            'total': total,
            'bytes': isSaved ? 1000 : 0
          };
        case 'downloadSurah':
          if (failDownload) throw PlatformException(code: 'error');
          if (pendingDownload != null) {
            downloading = true;
            await pendingDownload!.future;
          }
          saved.add(identity(call));
          downloading = false;
          return true;
        case 'cancelDownload':
          downloading = false;
          pendingDownload?.completeError(PlatformException(code: 'cancelled'));
          return true;
        case 'deleteSurah':
          saved.remove(identity(call));
          return true;
        case 'play':
          state = 'playing';
          currentClip = 0;
          return true;
        case 'pause':
          state = 'paused';
          return true;
        case 'resume':
          state = 'playing';
          return true;
        case 'stop':
          state = 'stopped';
          return true;
        case 'status':
          return {
            'state': state,
            'position': state == 'playing' ? 500 : 0,
            'duration': state == 'playing' ? 2000 : 0,
            'clip': currentClip,
            'downloadState': downloading ? 'downloading' : 'idle',
            'downloadReciter': 'abdul-basit',
            'downloadSurah': 1,
            'downloadDone': 2,
            'downloadTotal': 7
          };
        default:
          return true;
      }
    });
  });

  test('all 6214 displayed ayahs have commentary and valid mappings', () {
    var count = 0;
    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        count++;
        expect(
            resources
                .tafsir(surah.number, ayah.number)
                .every((t) => t.trim().isNotEmpty),
            isTrue);
        for (final reciter in WarshReciter.choices) {
          final plan = resources.audio(surah.number, ayah.number, reciter);
          expect(plan.available, isTrue);
          expect(plan.contextAyahs,
              everyElement(inInclusiveRange(1, surah.ayahCount)));
          expect(plan.contextAyahs, isNot(contains(ayah.number)));
          for (final clip in plan.clips) {
            expect(clip['md5'], matches(RegExp(r'^[0-9a-f]{32}$')));
          }
        }
      }
    }
    expect(count, 6214);
  });

  test(
      'all 114 full-surah plans match their complete download manifest for all three reciters',
      () {
    for (final reciter in WarshReciter.choices) {
      for (final surah in quran.surahs) {
        final download = resources.surahDownload(surah.number, reciter);
        final clips = download['clips'] as List;
        expect(clips, isNotEmpty);
        for (var i = 0; i < clips.length; i++) {
          expect(clips[i]['file'],
              '${surah.number.toString().padLeft(3, '0')}${(i + 1).toString().padLeft(3, '0')}.mp3');
        }
        final plan = resources.passage(
            surah.number, 1, surah.ayahCount, surah.ayahCount, reciter);
        expect(plan.contextAyahs, isEmpty);
        expect(plan.clips, clips,
            reason: '${reciter.id} surah ${surah.number}');
        expect(plan.displayAyahs.length, plan.clips.length);
      }
    }
  });

  test(
      'range mapping deduplicates shared clips and limits wider context to outside the range',
      () {
    final reciter = WarshReciter.byId('ibrahim');
    expect(resources.audio(1, 1, reciter).clips.single['file'], '001002.mp3');
    expect(resources.tafsir(1, 1).single, contains('الثناء على الله'));
    expect(resources.passage(1, 6, 6, 7, reciter).contextAyahs, [7]);
    final shared = resources.passage(1, 6, 7, 7, reciter);
    expect(shared.contextAyahs, isEmpty);
    expect(shared.clips.single['file'], '001007.mp3');
    expect(() => resources.passage(1, 5, 4, 7, reciter), throwsRangeError);
    expect(() => resources.passage(1, 0, 4, 7, reciter), throwsRangeError);
  });

  test('Abdul Basit exceptions use the source boundaries in Shuara and Mulk',
      () {
    final reciter = WarshReciter.choices.first;
    expect(resources.audio(26, 1, reciter).clips.map((c) => c['file']),
        ['026001.mp3', '026002.mp3']);
    expect(resources.passage(67, 9, 10, 31, reciter).clips.single['file'],
        '067009.mp3');
    expect(resources.passage(67, 9, 10, 31, reciter).contextAyahs, isEmpty);
  });

  test('preferred reciter is retained with an unknown-ID fallback', () async {
    final audio = AyahAudio();
    expect((await audio.preferredReciter()).id, 'abdul-basit');
    await audio.selectReciter(WarshReciter.byId('yassin'));
    expect((await AyahAudio().preferredReciter()).id, 'yassin');
    await SharedPreferencesAsync()
        .setString(preferredAyahReciterKey, 'removed');
    expect((await audio.preferredReciter()).id, 'abdul-basit');
  });

  test(
      'recording coverage distinguishes shared ayahs and the unnumbered basmala',
      () {
    final reciter = WarshReciter.byId('ibrahim');
    final shared = resources.passage(1, 6, 7, 7, reciter);
    expect(shared.clipAyahs, [
      [6, 7]
    ]);
    final full = resources.passage(1, 1, 7, 7, reciter);
    expect(full.clipAyahs.first, isEmpty);
    expect(full.clipAyahs[1], [1]);
    expect(
        resources.passage(67, 10, 10, 31, WarshReciter.choices.first).clipAyahs,
        [
          [9, 10]
        ]);
  });

  Future<void> open(WidgetTester tester, {int ayah = 1}) async {
    await tester.pumpWidget(MaterialApp(
        home: AyahDetailsScreen(
            quran: quran,
            surah: quran.surahs.first,
            ayah: quran.surahs.first.ayahs[ayah - 1])));
    await tester.pumpAndSettle();
  }

  Future<void> listening(WidgetTester tester) async {
    await tester.tap(find.text('الاستماع').first);
    await tester.pumpAndSettle();
  }

  Future<void> visible(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    if (finder.evaluate().isEmpty) {
      final scrolling = find
          .descendant(
              of: find.byKey(const Key('listening-pane')),
              matching: find.byType(Scrollable))
          .first;
      tester.state<ScrollableState>(scrolling).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(finder, 200,
          scrollable: scrolling, maxScrolls: 40);
    } else {
      await tester.ensureVisible(finder);
    }
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String key, String value) async {
    await visible(tester, key);
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'tafsir opens without a network action; playback requires a complete surah',
      (tester) async {
    await open(tester);
    expect(find.byKey(const Key('muyassar-text')), findsOneWidget);
    expect(
        calls.where((c) => c.method == 'downloadSurah' || c.method == 'play'),
        isEmpty);
    await listening(tester);
    expect(find.byKey(const Key('online-ayah-audio')), findsNothing);
    await visible(tester, 'play-ayah-audio');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('play-ayah-audio')))
            .onPressed,
        isNull);
  });

  testWidgets(
      'download always requests the whole surah and is retained when reopened',
      (tester) async {
    await open(tester, ayah: 3);
    await listening(tester);
    await visible(tester, 'download-surah-audio');
    await tester.tap(find.byKey(const Key('download-surah-audio')));
    await tester.pumpAndSettle();
    final args =
        calls.lastWhere((c) => c.method == 'downloadSurah').arguments as Map;
    expect((args['clips'] as List).length, 7);
    expect(args['surah'], 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await open(tester, ayah: 3);
    await listening(tester);
    expect(find.text('السورة محفوظة دون إنترنت'), findsOneWidget);
    await visible(tester, 'play-ayah-audio');
    await tester.tap(find.byKey(const Key('play-ayah-audio')));
    await tester.pump(const Duration(milliseconds: 500));
    final play = calls.lastWhere((c) => c.method == 'play').arguments as Map;
    expect((play['clips'] as List).single['file'], '001003.mp3');
    expect(play.containsKey('online'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'from/to range and repeat are sent to local playback; changing range stops playback',
      (tester) async {
    saved.add('abdul-basit:1');
    await open(tester);
    await listening(tester);
    await pick(tester, 'passage-from-1', '2');
    await pick(tester, 'passage-to-2-2', '4');
    await visible(tester, 'repeat-ayah-audio');
    await tester.tap(find.byKey(const Key('repeat-ayah-audio')));
    await tester.pumpAndSettle();
    await visible(tester, 'play-ayah-audio');
    await tester.tap(find.byKey(const Key('play-ayah-audio')));
    await tester.pump(const Duration(milliseconds: 500));
    final args = calls.lastWhere((c) => c.method == 'play').arguments as Map;
    expect((args['clips'] as List).map((c) => c['file']),
        ['001002.mp3', '001003.mp3', '001004.mp3']);
    expect(args['repeat'], isTrue);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mushaf-listening-screen')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mushaf-close')));
    await tester.pumpAndSettle();
    await visible(tester, 'listen-whole-surah');
    await tester.tap(find.byKey(const Key('listen-whole-surah')));
    await tester.pumpAndSettle();
    expect(state, 'stopped');
    expect(tester.getTopLeft(find.byKey(const Key('selected-ayah-text'))).dy,
        greaterThanOrEqualTo(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'shared source passage requires consent until the selected range covers it',
      (tester) async {
    await AyahAudio().selectReciter(WarshReciter.byId('ibrahim'));
    saved.add('ibrahim:1');
    await open(tester, ayah: 6);
    await listening(tester);
    await visible(tester, 'play-ayah-audio');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('play-ayah-audio')))
            .onPressed,
        isNull);
    await pick(tester, 'passage-to-6-6', '7');
    expect(find.byKey(const Key('accept-audio-context')), findsNothing);
    await visible(tester, 'play-ayah-audio');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('play-ayah-audio')))
            .onPressed,
        isNotNull);
  });

  testWidgets('reciter preference persists and each reciter owns its downloads',
      (tester) async {
    saved.addAll(['abdul-basit:1', 'yassin:1']);
    await open(tester);
    await listening(tester);
    await pick(tester, 'ayah-reciter-abdul-basit', 'ياسين الجزائري');
    expect((await AyahAudio().preferredReciter()).id, 'yassin');
    await visible(tester, 'delete-surah-audio');
    await tester.tap(find.byKey(const Key('delete-surah-audio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-surah')));
    await tester.pumpAndSettle();
    expect(saved, {'abdul-basit:1'});
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await open(tester);
    await listening(tester);
    expect(find.byKey(const Key('ayah-reciter-yassin')), findsOneWidget);
  });

  testWidgets('failed downloads remain unsaved and allow retry',
      (tester) async {
    failDownload = true;
    await open(tester);
    await listening(tester);
    await visible(tester, 'download-surah-audio');
    await tester.tap(find.byKey(const Key('download-surah-audio')));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.byKey(const Key('ayah-audio-error')), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('download-surah-audio')))
            .onPressed,
        isNotNull);
  });

  testWidgets('pending whole-surah download can be cancelled', (tester) async {
    pendingDownload = Completer<bool>();
    await open(tester);
    await listening(tester);
    await visible(tester, 'download-surah-audio');
    await tester.tap(find.byKey(const Key('download-surah-audio')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.ensureVisible(find.byKey(const Key('cancel-surah-download')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cancel-surah-download')));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.text('أُلغي التحميل. يمكنك إعادة المحاولة لاحقًا.'),
        findsOneWidget);
  });

  testWidgets('interruption pauses playback and leaving the panel stops it',
      (tester) async {
    saved.add('abdul-basit:1');
    await open(tester);
    await listening(tester);
    await visible(tester, 'play-ayah-audio');
    await tester.tap(find.byKey(const Key('play-ayah-audio')));
    await tester.pump(const Duration(milliseconds: 500));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(state, 'paused');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(calls.last.method, 'stop');
  });

  testWidgets(
      'left tafsir arrow advances and right arrow returns with correct limits',
      (tester) async {
    await open(tester);
    final next = find.byKey(const Key('next-tafsir-ayah'));
    final previous = find.byKey(const Key('previous-tafsir-ayah'));
    expect(tester.getCenter(next).dx, lessThan(tester.getCenter(previous).dx));
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SelectableText>(find.byKey(const Key('selected-ayah-text')))
            .data,
        quran.surahs.first.ayahs[1].words.map((w) => w.display).join(' '));
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    for (var i = 1; i < 7; i++) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(tester.widget<IconButton>(next).onPressed, isNull);
  });

  for (final useListeningTab in [false, true]) {
    testWidgets(
        'right swipes advance ayahs and left swipes return in ${useListeningTab ? 'listening' : 'tafsir'}',
        (tester) async {
      await open(tester);
      if (useListeningTab) await listening(tester);
      final text = find.byKey(const Key('selected-ayah-text'));
      String ayahText(int number) => quran.surahs.first.ayahs[number - 1].words
          .map((word) => word.display)
          .join(' ');
      await tester.drag(text, const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(text).data, ayahText(1));
      await tester.drag(text, const Offset(220, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(text).data, ayahText(2));
      await tester.drag(text, const Offset(-220, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(text).data, ayahText(1));
      for (var number = 2; number <= 7; number++) {
        await tester.drag(text, const Offset(220, 0));
        await tester.pumpAndSettle();
        expect(tester.widget<SelectableText>(text).data, ayahText(number));
      }
      await tester.drag(text, const Offset(220, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(text).data, ayahText(7));
    });
  }

  testWidgets('tafsir text swipes advance but held text selection does not',
      (tester) async {
    await open(tester, ayah: 2);
    final tafsir = find.byKey(const Key('muyassar-text'));
    await tester.ensureVisible(tafsir);
    await tester.pumpAndSettle();
    await tester.dragFrom(tester.getTopLeft(tafsir) + const Offset(200, 20),
        const Offset(180, 0));
    await tester.pumpAndSettle();
    final selected = find.byKey(const Key('selected-ayah-text'));
    final thirdAyah =
        quran.surahs.first.ayahs[2].words.map((word) => word.display).join(' ');
    expect(tester.widget<SelectableText>(selected).data, thirdAyah);
    final gesture = await tester.createGesture();
    await gesture.down(tester.getCenter(selected),
        timeStamp: const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveBy(const Offset(180, 0),
        timeStamp: const Duration(milliseconds: 1700));
    await gesture.up(timeStamp: const Duration(milliseconds: 1750));
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(selected).data, thirdAyah);
  });

  testWidgets('listening left arrows and right swipes advance with page limits',
      (tester) async {
    final surah = quran.surahs.first;
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(1, 1, 7, 7, WarshReciter.choices.first),
            firstAyah: 1,
            lastAyah: 7,
            repeat: false)));
    await tester.pumpAndSettle();
    final next = find.byKey(const Key('listening-next-page'));
    final previous = find.byKey(const Key('listening-previous-page'));
    final pages = find.byKey(const Key('listening-mushaf-pages'));
    expect(tester.getCenter(next).dx, lessThan(tester.getCenter(previous).dx));
    expect(tester.widget<IconButton>(previous).onPressed, isNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('صفحة 2'), findsOneWidget);
    await tester.drag(pages, const Offset(440, 0));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 3'), findsOneWidget);
    await tester.drag(pages, const Offset(-440, 0));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 2'), findsOneWidget);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    await tester.drag(pages, const Offset(-440, 0));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 1'), findsOneWidget);
    tester.widget<PageView>(pages).controller!.jumpToPage(603);
    await tester.pumpAndSettle();
    expect(find.text('صفحة 604'), findsOneWidget);
    expect(tester.widget<IconButton>(next).onPressed, isNull);
    await tester.drag(pages, const Offset(440, 0));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 604'), findsOneWidget);
    expect(calls.where((call) => call.method == 'seek'), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('short slow listening swipes turn exactly one complete page',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final surah = quran.surahs[3];
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(
                4, 24, 24, surah.ayahCount, WarshReciter.byId('yassin')),
            firstAyah: 24,
            lastAyah: 24,
            repeat: false)));
    await tester.pumpAndSettle();
    final pages = find.byKey(const Key('listening-mushaf-pages'));
    final controller = tester.widget<PageView>(pages).controller!;
    final firstPage = int.parse(canonicalWarshPageLabel(surah.ayahs[23].page));
    expect(controller.page, firstPage - 1);
    Future<void> slowSwipe(double distance) async {
      final gesture = await tester.startGesture(tester.getCenter(pages));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 120));
        await gesture.moveBy(Offset(distance / 4, 0));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await slowSwipe(72);
    expect(controller.page, firstPage.toDouble());
    expect(find.text('صفحة ${firstPage + 1}'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.page, firstPage.toDouble());
    await slowSwipe(-72);
    expect(controller.page, (firstPage - 1).toDouble());
    expect(find.text('صفحة $firstPage'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('playback updates cannot interrupt a listening swipe',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final surah = quran.surahs[3];
    final plan = resources.passage(
        4, 24, 27, surah.ayahCount, WarshReciter.byId('yassin'));
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: plan,
            firstAyah: 24,
            lastAyah: 27,
            repeat: false)));
    await tester.pumpAndSettle();
    final pages = find.byKey(const Key('listening-mushaf-pages'));
    final controller = tester.widget<PageView>(pages).controller!;
    final firstPage = int.parse(canonicalWarshPageLabel(surah.ayahs[23].page));
    final activePage = int.parse(canonicalWarshPageLabel(surah.ayahs[26].page));
    expect(activePage, greaterThan(firstPage));
    final gesture = await tester.startGesture(tester.getCenter(pages));
    await gesture.moveBy(const Offset(-72, 0));
    currentClip = plan.clips.length - 1;
    await tester.pump(const Duration(milliseconds: 250));
    expect(controller.page, (firstPage - 1).toDouble());
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.page, (firstPage - 2).toDouble());
    expect(find.text('صفحة ${firstPage - 1}'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(controller.page, (firstPage - 2).toDouble());
    await tester.tap(find.byKey(const Key('follow-recitation')));
    await tester.pumpAndSettle();
    expect(controller.page, (activePage - 1).toDouble());
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancelled listening swipes and seeking preserve page selection',
      (tester) async {
    final surah = quran.surahs.first;
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(1, 1, 7, 7, WarshReciter.choices.first),
            firstAyah: 1,
            lastAyah: 7,
            repeat: false)));
    await tester.pumpAndSettle();
    final pages = find.byKey(const Key('listening-mushaf-pages'));
    final controller = tester.widget<PageView>(pages).controller!;
    await tester.drag(pages, const Offset(-24, 0));
    await tester.pumpAndSettle();
    expect(controller.page, 0);
    expect(find.byKey(const Key('follow-recitation')), findsNothing);
    await tester.tap(find.byKey(const Key('listening-next-page')));
    await tester.pumpAndSettle();
    await tester.drag(pages, const Offset(-24, 0));
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    expect(find.byKey(const Key('follow-recitation')), findsOneWidget);
    final cancelled = await tester.startGesture(tester.getCenter(pages));
    await cancelled.moveBy(const Offset(-72, 0));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(controller.page, 1);
    await tester.drag(find.byType(Slider), const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(calls.where((call) => call.method == 'seek'), isNotEmpty);
    expect(controller.page, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'playback follows ayah changes across pages and repeat returns to the first page',
      (tester) async {
    final surah = quran.surahs[1];
    final index = surah.ayahs.indexWhere((a) =>
        a.number < surah.ayahCount &&
        canonicalWarshPageLabel(a.page) !=
            canonicalWarshPageLabel(surah.ayahs[a.number].page));
    final first = surah.ayahs[index];
    final last = surah.ayahs[index + 1];
    final plan = resources.passage(2, first.number, last.number,
        surah.ayahCount, WarshReciter.choices.first);
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: plan,
            firstAyah: first.number,
            lastAyah: last.number,
            repeat: true)));
    await tester.pumpAndSettle();
    expect(find.text('صفحة ${canonicalWarshPageLabel(first.page)}'),
        findsOneWidget);
    final before = tester
        .widgetList<ListeningQuranPage>(find.byType(ListeningQuranPage))
        .firstWhere(
            (p) => p.page == int.parse(canonicalWarshPageLabel(first.page)));
    expect(before.highlightedAyahs, {'2:${first.number}'});
    currentClip = 1;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('صفحة ${canonicalWarshPageLabel(last.page)}'),
        findsOneWidget);
    final after = tester
        .widgetList<ListeningQuranPage>(find.byType(ListeningQuranPage))
        .firstWhere(
            (p) => p.page == int.parse(canonicalWarshPageLabel(last.page)));
    expect(after.highlightedAyahs, {'2:${last.number}'});
    currentClip = 0;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('صفحة ${canonicalWarshPageLabel(first.page)}'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'browsing a page pauses following until the user returns to the recitation',
      (tester) async {
    final surah = quran.surahs.first;
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(1, 1, 7, 7, WarshReciter.choices.first),
            firstAyah: 1,
            lastAyah: 7,
            repeat: false)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('listening-next-page')));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 2'), findsOneWidget);
    expect(find.byKey(const Key('follow-recitation')), findsOneWidget);
    currentClip = 1;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('follow-recitation')));
    await tester.pumpAndSettle();
    expect(find.text('صفحة 1'), findsOneWidget);
    expect(find.byKey(const Key('follow-recitation')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shared source ayahs highlight together and basmala is separate',
      (tester) async {
    final surah = quran.surahs.first;
    final reciter = WarshReciter.byId('ibrahim');
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(1, 6, 7, 7, reciter),
            firstAyah: 6,
            lastAyah: 7,
            repeat: false)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListeningQuranPage>(find.byType(ListeningQuranPage).first)
            .highlightedAyahs,
        {'1:6', '1:7'});
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(1, 1, 7, 7, reciter),
            firstAyah: 1,
            lastAyah: 7,
            repeat: false)));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListeningQuranPage>(find.byType(ListeningQuranPage).first)
            .highlightedAyahs,
        {'1:0'});
    currentClip = 1;
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ListeningQuranPage>(find.byType(ListeningQuranPage).first)
            .highlightedAyahs,
        {'1:1'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'the full page includes neighboring surahs while the listening controls pause and repeat',
      (tester) async {
    final surah = quran.surahs[111];
    state = 'playing';
    await tester.pumpWidget(MaterialApp(
        home: MushafListeningScreen(
            quran: quran,
            surah: surah,
            plan: resources.passage(112, 1, 4, 4, WarshReciter.choices.first),
            firstAyah: 1,
            lastAyah: 4,
            repeat: false)));
    await tester.pumpAndSettle();
    final text = tester
        .widget<Text>(find.byKey(const Key('listening-page-text-604')))
        .textSpan!
        .toPlainText();
    for (final s in quran.surahs.skip(111)) {
      expect(text, contains(s.nameArabic));
    }
    await tester.tap(find.byKey(const Key('mushaf-play-pause')));
    await tester.pumpAndSettle();
    expect(state, 'paused');
    await tester.tap(find.byKey(const Key('mushaf-play-pause')));
    await tester.pumpAndSettle();
    expect(state, 'playing');
    await tester.tap(find.byKey(const Key('mushaf-repeat')));
    await tester.pumpAndSettle();
    expect(
        (calls.lastWhere((c) => c.method == 'repeat').arguments
            as Map)['enabled'],
        isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(calls.last.method, 'stop');
  });

  testWidgets('tafsir opens for the playing ayah and stops playback',
      (tester) async {
    saved.add('abdul-basit:1');
    await open(tester, ayah: 3);
    await listening(tester);
    await visible(tester, 'play-ayah-audio');
    await tester.tap(find.byKey(const Key('play-ayah-audio')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mushaf-listening-screen')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mushaf-open-tafsir')));
    await tester.pumpAndSettle();
    expect(state, 'stopped');
    expect(find.byKey(const Key('mushaf-listening-screen')), findsNothing);
    expect(find.byKey(const Key('muyassar-text')), findsOneWidget);
    expect(
        tester
            .widget<SelectableText>(find.byKey(const Key('selected-ayah-text')))
            .data,
        quran.surahs.first.ayahs[2].words.map((w) => w.display).join(' '));
  });

  testWidgets('Android back closes the listening page and stops the recording',
      (tester) async {
    saved.add('abdul-basit:1');
    await open(tester);
    await listening(tester);
    await visible(tester, 'play-ayah-audio');
    await tester.tap(find.byKey(const Key('play-ayah-audio')));
    await tester.pumpAndSettle();
    expect(state, 'playing');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state, 'stopped');
    expect(find.byKey(const Key('mushaf-listening-screen')), findsNothing);
    expect(find.byKey(const Key('play-ayah-audio')), findsOneWidget);
  });

  testWidgets(
      'typed search has no microphone controls and still returns passages',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: QuranSearchScreen(quran: quran)));
    expect(find.byKey(const Key('quran-voice-search')), findsNothing);
    expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
    await tester.enterText(
        find.byKey(const Key('quran-search-query')), 'الحمد لله');
    await tester.pump();
    expect(find.byKey(const Key('quran-search-1-1')), findsOneWidget);
  });

  testWidgets('tafsir and listening fit a narrow phone with a long ayah',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final surah = quran.surahs[1];
    final ayah =
        surah.ayahs.reduce((a, b) => a.words.length > b.words.length ? a : b);
    await tester.pumpWidget(MaterialApp(
        home: AyahDetailsScreen(quran: quran, surah: surah, ayah: ayah)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await listening(tester);
    expect(tester.takeException(), isNull);
  });
}
