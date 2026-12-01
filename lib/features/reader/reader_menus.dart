part of '../../main.dart';

/// Everything the Tools button opens.
enum _ReaderTool {
  miniTest,
  revisionPlan,
  progress,
  mistakes,
  search,
  listen,
  reminders,
  guide,
  settings,
}

/// The saved mistakes the reader is stepping through, and the one shown.
class _MistakeWalk {
  const _MistakeWalk(this.mistakes, this.index);

  final List<RecitationMistakeRecord> mistakes;
  final int index;

  RecitationMistakeRecord get current => mistakes[index];

  _MistakeWalk at(int index) => _MistakeWalk(mistakes, index);
}

extension _ReaderMenus on _RecitationScreenState {
  Future<void> _showToolsSheet() async {
    if (_quran == null) return;
    final tool = await showModalBottomSheet<_ReaderTool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Widget tile(
            _ReaderTool tool,
            String key,
            IconData icon,
            String label, {
            _ToolTone tone = _ToolTone.plain,
            int? badge,
          }) =>
              _ToolTile(
                key: Key(key),
                icon: icon,
                label: label,
                tone: tone,
                badge: badge,
                onTap: () => Navigator.pop(sheetContext, tool),
              );
          return Directionality(
            textDirection: TextDirection.rtl,
            child: SingleChildScrollView(
              key: const Key('reader-tools-sheet'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الأدوات',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.08,
                    children: [
                      tile(_ReaderTool.miniTest, 'tool-mini-test',
                          Icons.bolt_rounded, 'اختبار قصير',
                          tone: _ToolTone.strong),
                      tile(_ReaderTool.revisionPlan, 'tool-revision-plan',
                          Icons.route_rounded, 'خطة المراجعة'),
                      tile(_ReaderTool.progress, 'progress-dashboard-button',
                          Icons.insights_rounded, 'تقدمي',
                          badge: _unseenStreak),
                      tile(_ReaderTool.mistakes, 'tool-mistakes',
                          Icons.error_outline_rounded, 'سجل الأخطاء',
                          tone: _ToolTone.alert),
                      tile(_ReaderTool.search, 'quran-search-setting',
                          Icons.search_rounded, 'البحث'),
                      tile(_ReaderTool.listen, 'tool-listen',
                          Icons.headphones_rounded, 'الاستماع'),
                      tile(_ReaderTool.reminders, 'revision-reminders-setting',
                          Icons.notifications_active_outlined, 'التذكير'),
                      tile(_ReaderTool.guide, 'walkthrough-setting',
                          Icons.help_outline_rounded, 'الدليل'),
                      tile(_ReaderTool.settings, 'reader-settings',
                          Icons.tune_rounded, 'الإعدادات'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickToggle(
                          key: const Key('tools-comfortable-toggle'),
                          label: 'قراءة مريحة',
                          selected: _comfortableReading,
                          onPressed: () {
                            _updateReader(
                              () => _comfortableReading = !_comfortableReading,
                            );
                            setSheetState(() {});
                            unawaited(_saveReaderAppearance());
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _QuickToggle(
                          key: const Key('tools-dark-toggle'),
                          label: 'الوضع الداكن',
                          selected: widget.isDarkMode,
                          onPressed: () {
                            widget.onDarkModeChanged?.call(!widget.isDarkMode);
                            setSheetState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (tool == null || !mounted) return;
    switch (tool) {
      case _ReaderTool.miniTest:
        await _startMemorizationChallenge(miniTest: true);
      case _ReaderTool.revisionPlan:
        await _startMemorizationChallenge();
      case _ReaderTool.progress:
        await _showProgressDashboard();
      case _ReaderTool.mistakes:
        await _showMistakes();
      case _ReaderTool.search:
        await _showQuranSearch();
      case _ReaderTool.listen:
        await _showListening();
      case _ReaderTool.reminders:
        await _showReminderPlanner();
      case _ReaderTool.guide:
        await _showWalkthrough();
      case _ReaderTool.settings:
        await _showReaderSettings();
    }
  }

  /// Opens the listening tab at the ayah the reader has reached.
  Future<void> _showListening() async {
    if (_words.isEmpty) return;
    final word = _words[_current.clamp(0, _words.length - 1)];
    await _showAyahDetails(word, listening: true);
  }

  Future<void> _showMistakes() async {
    final quran = _quran;
    if (quran == null) return;
    final outcome = await Navigator.of(context).push<_MistakesOutcome>(
      MaterialPageRoute(
        builder: (_) => _MistakeHistoryPage(
          quran: quran,
          mistakes: _userProgress.mistakes,
          onClearMistakes: _clearMistakes,
        ),
      ),
    );
    if (!mounted) return;
    if (outcome?.walk case final walk?) await _startMistakeWalk(walk);
  }

  Future<void> _startMistakeWalk(_MistakeWalk walk) async {
    if (_challenge != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('أنهِ الاختبار الحالي أولًا، ثم انتقل إلى أخطائك.',
              textDirection: TextDirection.rtl)));
      return;
    }
    await _showMistakeAt(walk.index, walk: walk);
  }

  /// Opens the page of mistake [index] and rings its word.
  Future<void> _showMistakeAt(int index, {_MistakeWalk? walk}) async {
    final quran = _quran;
    final current = walk ?? _mistakeWalk;
    if (quran == null ||
        current == null ||
        index < 0 ||
        index >= current.mistakes.length) {
      return;
    }
    if (_state == SessionState.listening) await _pauseCapture();
    if (!mounted) return;
    final mistake = current.mistakes[index];
    var pageLabel = '${mistake.pageNumber}';
    if (mistake.surahNumber >= 1 &&
        mistake.surahNumber <= quran.surahs.length) {
      final surah = quran.surahs[mistake.surahNumber - 1];
      for (final ayah in surah.ayahs) {
        if (ayah.number == mistake.ayahNumber) {
          pageLabel = ayah.page;
          break;
        }
      }
    }
    _updateReader(() {
      _mistakeWalk = current.at(index);
      _focusedWordId = mistake.wordId;
    });
    await _jumpToPageLabel(pageLabel);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealFocusedWord());
  }

  /// In comfortable reading the page scrolls: bring the ringed word into
  /// view. A fixed page always shows it already.
  void _revealFocusedWord() {
    final wordContext = _focusedWordKey.currentContext;
    if (wordContext == null) return;
    final scrollable = Scrollable.maybeOf(wordContext);
    final target = wordContext.findRenderObject();
    if (scrollable == null ||
        target == null ||
        scrollable.axisDirection != AxisDirection.down) {
      return;
    }
    unawaited(scrollable.position.ensureVisible(
      target,
      alignment: .35,
      duration: const Duration(milliseconds: 300),
    ));
  }

  void _endMistakeWalk() => _updateReader(() {
        _mistakeWalk = null;
        _focusedWordId = null;
      });

  /// Starts reciting from the beginning of the mistake's ayah.
  Future<void> _reciteFromMistake() async {
    final walk = _mistakeWalk;
    if (walk == null) return;
    final mistake = walk.current;
    final start = _words.indexWhere((word) =>
        word.surah == mistake.surahNumber && word.ayah == mistake.ayahNumber);
    _endMistakeWalk();
    if (start < 0) return;
    await _setRecitationStart(start);
    if (mounted && _state != SessionState.listening) await _toggleSession();
  }
}

enum _ToolTone { plain, strong, alert }

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = _ToolTone.plain,
    this.badge,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final _ToolTone tone;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final (background, foreground) = switch (tone) {
      _ToolTone.strong => isDark
          ? (const Color(0xFF58D79F), const Color(0xFF071710))
          : (const Color(0xFF173A32), const Color(0xFFF2D78E)),
      _ToolTone.alert => isDark
          ? (const Color(0xFF4A2422), const Color(0xFFFF9388))
          : (const Color(0xFFF8DCD8), const Color(0xFF9B3D35)),
      _ToolTone.plain => isDark
          ? (const Color(0xFF1F3A31), const Color(0xFF9BE3C1))
          : (const Color(0xFFDCEFE6), const Color(0xFF173A32)),
    };
    return Material(
      color: isDark ? const Color(0xFF1B211E) : const Color(0xFFF8F4EB),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isDark ? const Color(0xFF2B332F) : const Color(0xFFE2DBCF),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: badge != null,
                backgroundColor: const Color(0xFFB8551A),
                textColor: Colors.white,
                label: Text('${badge ?? ''}'),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: background,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: foreground, size: 22),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickToggle extends StatelessWidget {
  const _QuickToggle({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      toggled: selected,
      child: SizedBox(
        height: 46,
        child: OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(
            selected ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 18,
          ),
          label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          style: OutlinedButton.styleFrom(
            foregroundColor: selected ? scheme.primary : scheme.onSurface,
            backgroundColor:
                selected ? scheme.primaryContainer.withValues(alpha: .6) : null,
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: interfaceFont,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown in place of the recitation buttons while stepping through mistakes.
class _MistakeWalkCard extends StatelessWidget {
  const _MistakeWalkCard({
    super.key,
    required this.walk,
    required this.surahName,
    required this.onClose,
    this.onPrevious,
    this.onNext,
    this.onRecite,
  });

  final _MistakeWalk walk;
  final String surahName;
  final VoidCallback onClose;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onRecite;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final mistake = walk.current;
    final sideStyle = OutlinedButton.styleFrom(
      foregroundColor: scheme.primary,
      side: BorderSide(color: scheme.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
          fontFamily: interfaceFont, fontSize: 14, fontWeight: FontWeight.w700),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF4A2422) : const Color(0xFFF8DCD8),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'الخطأ ${walk.index + 1} من ${walk.mistakes.length}',
                key: const Key('mistake-walk-position'),
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFFFFB4AB)
                      : const Color(0xFF8A3029),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$surahName · الآية ${mistake.ayahNumber} · ${_timesLabel(mistake.count)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 14),
              ),
            ),
            IconButton(
              key: const Key('mistake-walk-close'),
              tooltip: 'إغلاق',
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                key: const Key('mistake-walk-previous'),
                onPressed: onPrevious,
                style: sideStyle,
                icon: const Icon(Icons.chevron_left_rounded),
                label: const Text('السابق'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: const Key('mistake-walk-recite'),
                  onPressed: onRecite,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.mic_rounded, size: 20),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'سمّع من هذه الآية',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                key: const Key('mistake-walk-next'),
                onPressed: onNext,
                style: sideStyle,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right_rounded),
                label: const Text('التالي'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A titled group of settings on one card.
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, bottom: 6),
            child: Text(
              title,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: scheme.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < children.length; index++) ...[
                  if (index > 0)
                    Divider(height: 1, color: scheme.outlineVariant),
                  children[index],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "مرة", "مرتان", "3 مرات", "11 مرة".
String _timesLabel(int count) => switch (count) {
      1 => 'مرة',
      2 => 'مرتان',
      >= 3 && <= 10 => '$count مرات',
      _ => '$count مرة',
    };
