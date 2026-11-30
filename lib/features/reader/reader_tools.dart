part of '../../main.dart';

extension _ReaderTools on _RecitationScreenState {
  Future<void> _saveReaderAppearance() async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      await preferences.setBool('reader.comfortable.v1', _comfortableReading);
      await preferences.setDouble('reader.font_scale.v1', _readerScale);
    } catch (_) {}
  }

  Future<void> _restoreReaderAppearance() async {
    try {
      final preferences = _preferences ??= SharedPreferencesAsync();
      final comfortable =
          await preferences.getBool('reader.comfortable.v1') ?? false;
      final scale = await preferences.getDouble('reader.font_scale.v1') ?? 1;
      final askStart = await preferences
              .getBool(_RecitationScreenState._askRecitationStartKey) ??
          true;
      if (mounted) {
        _updateReader(() {
          _comfortableReading = comfortable;
          _readerScale = scale.clamp(.85, 1.6);
          _askRecitationStart = askStart;
        });
      }
    } catch (_) {}
  }

  Future<void> _setRecitationStart(int index) async {
    if (_words.isEmpty ||
        index < 0 ||
        index >= _words.length ||
        _challenge != null) {
      return;
    }
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final accepted = _acceptedWordIndices.where((word) => word < index).toSet();
    final analysis = TajwidPageAnalysis.analyze(_words);
    _pageGeneration++;
    _recognitionBuffer.reset();
    _updateReader(() {
      _current = index;
      _selectedSurahIndex = _words[index].surah! - 1;
      _acceptedWordIndices = accepted;
      _errorWordIndices = const {};
      _lastTranscript = null;
      _revealTargetWord = false;
      _revealTargetAyah = false;
      _progressTracker = RecitationProgressTracker(
          _words.map((w) => w.recognitionNormalized),
          boundaryRules: analysis.boundaryRules,
          initiallyAcceptedWordIndices: accepted,
          startWordIndex: index);
    });
  }

  Future<void> _showRecitationStart() async {
    if (_words.isEmpty || _busy) return;
    if (_challenge != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'موضع بداية التحدي تحدده خطة المراجعة. أنهِ التحدي لاختيار بداية أخرى.',
              textDirection: TextDirection.rtl)));
      return;
    }
    final index = await _pickRecitationStart();
    if (index != null && index >= 0 && mounted) {
      await _setRecitationStart(index);
    }
  }

  /// The start or resume button: asks where to begin (unless the reader
  /// turned that off, or a test fixes the start), then starts listening.
  Future<void> _onSessionControl() async {
    if (_state != SessionState.listening &&
        _askRecitationStart &&
        _challenge == null &&
        _words.isNotEmpty) {
      final index = await _pickRecitationStart(offerContinue: true);
      if (index == null || !mounted) return;
      if (index >= 0 && index != _current) await _setRecitationStart(index);
      if (!mounted) return;
    }
    await _toggleSession();
  }

  Future<void> _setAskRecitationStart(bool ask) async {
    _updateReader(() => _askRecitationStart = ask);
    try {
      await (_preferences ??= SharedPreferencesAsync())
          .setBool(_RecitationScreenState._askRecitationStartKey, ask);
    } catch (_) {}
  }

  /// Lists where recitation can begin on this page: where the reader got
  /// to (when [offerContinue]), the top of the page, then every ayah.
  /// Returns a word index, -1 to carry on from the current word, or null
  /// when dismissed.
  Future<int?> _pickRecitationStart({bool offerContinue = false}) async {
    final beginnings = <int>[0];
    for (var i = 1; i < _words.length; i++) {
      if (_words[i].ayah != _words[i - 1].ayah ||
          _words[i].surah != _words[i - 1].surah) {
        beginnings.add(i);
      }
    }
    final current = _current.clamp(0, _words.length - 1);
    final currentAyahStart =
        beginnings.lastWhere((index) => index <= current, orElse: () => 0);
    final showContinue = offerContinue && current > 0;
    final script = MushafScriptSetting.current;
    String surahName(int index) =>
        _quran!.surahs[_words[index].surah! - 1].nameArabic;
    Widget opening(int index) => Text(
        script.text(_words.skip(index).take(5).map((w) => w.display).join(' ')),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontFamily: script.fontFamily,
            fontSize: 20 * script.fontScale,
            height: script.lineHeight + .2));
    return showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) {
          final scheme = Theme.of(sheetContext).colorScheme;
          return Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                  height: MediaQuery.sizeOf(sheetContext).height * .72,
                  child: Column(
                      key: const Key('recitation-start-sheet'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('من أين تبدأ التسميع؟',
                                      style: TextStyle(
                                          color: scheme.primary,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 2),
                                  Text('اختيار البداية لا يحذف تقدمك المحفوظ.',
                                      style: TextStyle(
                                          color: scheme.onSurfaceVariant,
                                          fontSize: 13)),
                                ])),
                        if (showContinue)
                          Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                              child: Material(
                                  color: scheme.primaryContainer,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18)),
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                      key: const Key(
                                          'recitation-start-continue'),
                                      leading: CircleAvatar(
                                          backgroundColor: scheme.primary,
                                          foregroundColor: scheme.onPrimary,
                                          child: const Icon(
                                              Icons.play_arrow_rounded)),
                                      title: Text(
                                          'تابع من حيث وصلت · ${surahName(current)} ${_words[current].ayah}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800)),
                                      subtitle: opening(current),
                                      onTap: () =>
                                          Navigator.pop(sheetContext, -1)))),
                        Expanded(
                            child: ListView(children: [
                          for (final i in beginnings)
                            ListTile(
                                key: Key('recitation-start-$i'),
                                leading: Icon(
                                    i == 0
                                        ? Icons.first_page_rounded
                                        : Icons.play_arrow_rounded,
                                    color: scheme.primary),
                                title: Text(i == 0
                                    ? 'بداية الصفحة · ${surahName(i)} ${_words[i].ayah}'
                                    : '${surahName(i)} · الآية ${_words[i].ayah}'),
                                subtitle: opening(i),
                                trailing: offerContinue &&
                                        i == currentAyahStart &&
                                        current > 0
                                    ? Text('أنت هنا',
                                        style: TextStyle(
                                            color: scheme.primary,
                                            fontWeight: FontWeight.w700))
                                    : null,
                                onTap: () => Navigator.pop(sheetContext, i)),
                        ])),
                        if (offerContinue)
                          Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                              child: TextButton(
                                  key: const Key('recitation-start-dont-ask'),
                                  onPressed: () {
                                    unawaited(_setAskRecitationStart(false));
                                    Navigator.pop(sheetContext, -1);
                                  },
                                  child: const Text(
                                      'ابدأ ولا تسألني مجددًا (يمكنك تغييره من الإعدادات)'))),
                      ])));
        });
  }

  Future<void> _showBulkReset() async {
    if (_quran == null || _navigation == null || _busy) return;
    var unit = 'pages';
    var first = 1;
    var last = 1;
    final approved = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, update) {
              final max = unit == 'pages'
                  ? 604
                  : unit == 'surahs'
                      ? 114
                      : 60;
              String label(int number) => unit == 'surahs'
                  ? _quran!.surahs[number - 1].nameArabic
                  : '$number';
              return Directionality(
                  textDirection: TextDirection.rtl,
                  child: AlertDialog(
                    title: const Text('إعادة تقدم نطاق للمراجعة'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          'يحذف تقدم الكلمات في النطاق المختار فقط. يبقى سجل الجلسات والأخطاء وبقية التقدم محفوظًا.'),
                      DropdownButtonFormField<String>(
                          key: const Key('bulk-reset-unit'),
                          initialValue: unit,
                          items: const [
                            DropdownMenuItem(
                                value: 'pages', child: Text('صفحات')),
                            DropdownMenuItem(
                                value: 'surahs', child: Text('سور')),
                            DropdownMenuItem(
                                value: 'hizbs', child: Text('أحزاب'))
                          ],
                          onChanged: (value) => update(() {
                                unit = value!;
                                first = 1;
                                last = 1;
                              })),
                      DropdownButtonFormField<int>(
                          key: ValueKey('bulk-reset-first-$unit'),
                          initialValue: first,
                          decoration: const InputDecoration(labelText: 'من'),
                          items: [
                            for (var i = 1; i <= max; i++)
                              DropdownMenuItem(value: i, child: Text(label(i)))
                          ],
                          onChanged: (value) => update(() {
                                first = value!;
                                if (last < first) last = first;
                              })),
                      DropdownButtonFormField<int>(
                          key: ValueKey('bulk-reset-last-$unit-$first'),
                          initialValue: last,
                          decoration: const InputDecoration(labelText: 'إلى'),
                          items: [
                            for (var i = first; i <= max; i++)
                              DropdownMenuItem(value: i, child: Text(label(i)))
                          ],
                          onChanged: (value) => update(() => last = value!)),
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('إلغاء')),
                      FilledButton(
                          key: const Key('confirm-bulk-reset'),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('إعادة تقدم النطاق'))
                    ],
                  ));
            }));
    if (approved != true || !mounted) return;
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final ids = <String>{};
    var globalAyah = 0;
    for (final surah in _quran!.surahs) {
      for (final ayah in surah.ayahs) {
        globalAyah++;
        final page = int.parse(canonicalWarshPageLabel(ayah.page));
        final number = unit == 'pages'
            ? page
            : unit == 'surahs'
                ? surah.number
                : _navigation!.atAyahId(globalAyah).hizb;
        if (number >= first && number <= last) {
          ids.addAll(ayah.words.map((w) => w.id));
        }
      }
    }
    _updateReader(() => _userProgress = _userProgress.resetRevisedWords(ids));
    await _persistProgress();
    if (_challenge == null) await _reset();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('أعيد تقدم النطاق المختار. يمكنك مراجعته من جديد.',
              textDirection: TextDirection.rtl)));
    }
  }

  Future<void> _showQuranSearch() async {
    if (_quran == null || _busy || _challenge != null) return;
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final result = await Navigator.of(context).push<QuranSearchResult>(
        MaterialPageRoute(builder: (_) => QuranSearchScreen(quran: _quran!)));
    if (result == null || !mounted) return;
    await _jumpToPageLabel(result.ayah.page);
    if (!mounted) return;
    final start = _words.indexWhere(
        (w) => w.surah == result.surah.number && w.ayah == result.ayah.number);
    if (start >= 0) await _setRecitationStart(start);
  }

  Future<void> _showAyahDetails(QuranWord word,
      {bool listening = false}) async {
    if (_quran == null || _busy || word.surah == null || word.ayah == null) {
      return;
    }
    // Medium/difficult challenges intentionally restrict full-ayah help.
    if (_challenge != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'التفسير والاستماع متاحان بعد إنهاء الاختبار. استخدم التلميحات المسموحة أثناءه.',
              textDirection: TextDirection.rtl)));
      return;
    }
    if (_hideVerses) {
      final reveal = await showDialog<bool>(
          context: context,
          builder: (context) => Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                title: const Text('فتح الآية والتفسير؟'),
                content: const Text(
                    'ستظهر الآية كاملة ويتاح الاستماع إليها. يُحسب ذلك تلميحًا في جلسة التسميع الحالية.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      key: const Key('confirm-ayah-help'),
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('فتح الآية')),
                ],
              )));
      if (reveal != true || !mounted) return;
      _sessionHintsUsed++;
    }
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final surah = _quran!.surahs.firstWhere((s) => s.number == word.surah);
    final ayah = surah.ayahs.firstWhere((a) => a.number == word.ayah);
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => AyahDetailsScreen(
            quran: _quran!,
            surah: surah,
            ayah: ayah,
            initialTab: listening ? 1 : 0,
            pageBuilder: (context, page, highlightedAyahs) {
              final index = _pages.indexWhere((item) => item.label == '$page');
              return _buildMushafPage(context, _pages[index], index,
                  listeningAyahs: highlightedAyahs);
            })));
  }
}
