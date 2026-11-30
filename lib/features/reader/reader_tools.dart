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
      if (mounted) {
        _updateReader(() {
          _comfortableReading = comfortable;
          _readerScale = scale.clamp(.85, 1.6);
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
    final beginnings = <int>[0];
    for (var i = 1; i < _words.length; i++) {
      if (_words[i].ayah != _words[i - 1].ayah ||
          _words[i].surah != _words[i - 1].surah) {
        beginnings.add(i);
      }
    }
    final index = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .7,
                child: ListView(children: [
                  const ListTile(
                      title: Text('ابدأ التسميع من…'),
                      subtitle: Text('اختيار البداية لا يحذف تقدمك المحفوظ.')),
                  for (final i in beginnings)
                    ListTile(
                        key: Key('recitation-start-$i'),
                        leading: Icon(i == 0
                            ? Icons.first_page
                            : Icons.play_arrow_rounded),
                        title: Text(i == 0
                            ? 'بداية الصفحة'
                            : 'سورة ${_quran!.surahs[_words[i].surah! - 1].nameArabic} • الآية ${_words[i].ayah}'),
                        subtitle: Text(
                            MushafScriptSetting.current.text(_words
                                .skip(i)
                                .take(5)
                                .map((w) => w.display)
                                .join(' ')),
                            style: TextStyle(
                                fontFamily:
                                    MushafScriptSetting.current.fontFamily,
                                fontSize: 20 *
                                    MushafScriptSetting.current.fontScale)),
                        onTap: () => Navigator.pop(context, i)),
                ]))));
    if (index != null && mounted) await _setRecitationStart(index);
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
