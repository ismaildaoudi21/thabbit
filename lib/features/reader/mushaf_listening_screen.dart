import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../core/audio/ayah_audio.dart';
import '../../core/quran/ayah_resources.dart';
import '../../core/quran/mushaf_script.dart';
import '../../core/quran/warsh_quran.dart';

typedef PlaybackPageBuilder = Widget Function(
    BuildContext context, int page, Set<String> highlightedAyahs);

class MushafListeningResult {
  const MushafListeningResult(this.repeat, {this.tafsirAyah});
  final bool repeat;
  final int? tafsirAyah;
}

class MushafListeningScreen extends StatefulWidget {
  const MushafListeningScreen(
      {super.key,
      required this.quran,
      required this.surah,
      required this.plan,
      required this.firstAyah,
      required this.lastAyah,
      required this.repeat,
      this.pageBuilder});
  final WarshQuranPack quran;
  final QuranSurah surah;
  final AyahAudioPlan plan;
  final int firstAyah;
  final int lastAyah;
  final bool repeat;
  final PlaybackPageBuilder? pageBuilder;
  @override
  State<MushafListeningScreen> createState() => _MushafListeningScreenState();
}

class _MushafListeningScreenState extends State<MushafListeningScreen>
    with WidgetsBindingObserver {
  final _audio = AyahAudio();
  final _status = ValueNotifier<Map<String, dynamic>>({'state': 'loading'});
  late final PageController _pages;
  late bool _repeat = widget.repeat;
  late int _visiblePage = _pageFor(widget.plan.displayAyahs.first);
  int _clip = 0;
  bool _following = true;
  bool _refreshing = false;
  bool _closing = false;
  int? _swipeStartPage;
  double _swipeDistance = 0;
  bool _followedBeforeSwipe = false;
  String? _lastState;
  Timer? _timer;
  int _pageFor(int ayah) =>
      int.parse(canonicalWarshPageLabel(widget.surah.ayahs[ayah - 1].page));
  int get _focusAyah => widget.plan.displayAyahs[_clip];
  int get _activePage => _pageFor(_focusAyah);
  List<int> get _coverage => widget.plan.clipAyahs.isEmpty
      ? [_focusAyah]
      : widget.plan.clipAyahs[_clip];
  Set<String> get _highlights => _coverage.isEmpty
      ? {'${widget.surah.number}:0'}
      : {for (final ayah in _coverage) '${widget.surah.number}:$ayah'};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pages = PageController(initialPage: _visiblePage - 1);
    _timer = Timer.periodic(
        const Duration(milliseconds: 200), (_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  Future<void> _awake(bool enabled) async {
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {}
  }

  Future<void> _refresh() async {
    if (_refreshing || _closing) return;
    _refreshing = true;
    try {
      final status = await _audio.status();
      if (!mounted || _closing || status.isEmpty) return;
      final clip = ((status['clip'] as int?) ?? 0)
          .clamp(0, widget.plan.clips.length - 1);
      if (clip != _clip) {
        setState(() => _clip = clip);
        if (_following) _follow();
      }
      final state = status['state'] as String? ?? 'stopped';
      if (state != _lastState) {
        _lastState = state;
        unawaited(_awake(state == 'playing'));
      }
      // Position updates rebuild only the controls, not the Quran page.
      _status.value = status;
    } catch (_) {
      if (mounted && !_closing) _status.value = {'state': 'error'};
    } finally {
      _refreshing = false;
    }
  }

  void _follow() {
    if (!mounted) return;
    setState(() {
      _following = true;
      _visiblePage = _activePage;
    });
    if (_pages.hasClients) _pages.jumpToPage(_activePage - 1);
  }

  void _browseToPage(int page) {
    final target = page.clamp(1, 604);
    setState(() {
      _visiblePage = target;
      _following = target == _activePage;
    });
    if (_pages.hasClients) _pages.jumpToPage(target - 1);
  }

  void _startPageSwipe(DragStartDetails _) {
    _swipeStartPage = _visiblePage;
    _swipeDistance = 0;
    _followedBeforeSwipe = _following;
    // An ayah update must not move the page while the reader is swiping.
    if (_following) setState(() => _following = false);
  }

  void _cancelPageSwipe() {
    if (_swipeStartPage == null) return;
    _swipeStartPage = null;
    if (_followedBeforeSwipe) _follow();
  }

  void _finishPageSwipe(DragEndDetails details) {
    final start = _swipeStartPage;
    if (start == null) return;
    final velocity = details.primaryVelocity ?? 0;
    final deliberate = _swipeDistance.abs() >= 48;
    final flick = _swipeDistance.abs() >= 18 && velocity.abs() >= 400;
    if (!deliberate && !flick) {
      _cancelPageSwipe();
      return;
    }
    _swipeStartPage = null;
    final direction = deliberate ? _swipeDistance : velocity;
    // Same as the main reader and a printed Arabic mushaf: the next page lies
    // to the left, so a drag toward the right turns forward.
    _browseToPage(start + (direction > 0 ? 1 : -1));
  }

  Widget _pageViewport() => Listener(
      onPointerCancel: (_) => _cancelPageSwipe(),
      child: GestureDetector(
          key: const Key('listening-page-swipe-region'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: _startPageSwipe,
          onHorizontalDragUpdate: (details) =>
              _swipeDistance += details.delta.dx,
          onHorizontalDragEnd: _finishPageSwipe,
          onHorizontalDragCancel: _cancelPageSwipe,
          child: Directionality(
              // Page order is independent of the Arabic content's direction.
              textDirection: TextDirection.ltr,
              child: PageView.builder(
                  key: const Key('listening-mushaf-pages'),
                  controller: _pages,
                  // Commit one whole page on release instead of leaving a
                  // fractional page position or interruptible settling animation.
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 604,
                  onPageChanged: (index) => setState(() {
                        _visiblePage = index + 1;
                        _following = _visiblePage == _activePage;
                      }),
                  itemBuilder: (context, index) => Directionality(
                      textDirection: TextDirection.rtl,
                      child: widget.pageBuilder
                              ?.call(context, index + 1, _highlights) ??
                          ListeningQuranPage(
                              quran: widget.quran,
                              page: index + 1,
                              highlightedAyahs: _highlights))))));

  Future<void> _toggle() async {
    final state = _status.value['state'];
    try {
      if (state == 'playing') {
        await _audio.command('pause');
      } else if (state == 'paused') {
        await _audio.command('resume');
      } else {
        _status.value = {'state': 'loading'};
        await _audio.play(widget.plan, repeat: _repeat);
        if (!mounted || _closing) return;
        setState(() => _clip = 0);
        _follow();
      }
      await _refresh();
    } catch (_) {
      if (mounted && !_closing) _status.value = {'state': 'error'};
    }
  }

  Future<void> _setRepeat() async {
    final enabled = !_repeat;
    try {
      await _audio.command('repeat', {'enabled': enabled});
      if (mounted) setState(() => _repeat = enabled);
    } catch (_) {}
  }

  Future<void> _finish({bool tafsir = false}) async {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    try {
      await _audio.command('stop');
    } catch (_) {}
    unawaited(_awake(false));
    if (mounted) {
      Navigator.of(context).pop(MushafListeningResult(_repeat,
          tafsirAyah: tafsir ? _focusAyah : null));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_audio
          .command('pause')
          .then((_) => _refresh())
          .catchError((Object _) {}));
      unawaited(_awake(false));
    } else {
      unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    _closing = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _pages.dispose();
    unawaited(_audio.command('stop').catchError((Object _) {}));
    unawaited(_awake(false));
    _status.dispose();
    super.dispose();
  }

  String _time(int ms) =>
      '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

  Widget _controls() => ValueListenableBuilder<Map<String, dynamic>>(
      valueListenable: _status,
      builder: (context, status, _) {
        final state = status['state'] as String? ?? 'loading';
        final duration = (status['duration'] as int?) ?? 0;
        final position = ((status['position'] as int?) ?? 0)
            .clamp(0, duration > 0 ? duration : 0);
        final label = _coverage.isEmpty
            ? 'البسملة'
            : _coverage.length == 1
                ? 'الآية ${_coverage.first}'
                : 'الآيات ${_coverage.join('، ')}';
        return Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                    child: Text('${widget.plan.reciter.name} • $label',
                        key: const Key('listening-current-ayah'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12))),
                Text('${widget.firstAyah}–${widget.lastAyah}',
                    style: const TextStyle(fontSize: 12))
              ]),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                IconButton(
                    key: const Key('mushaf-repeat'),
                    tooltip: 'تكرار المقطع',
                    isSelected: _repeat,
                    onPressed: _setRepeat,
                    icon: const Icon(Icons.repeat),
                    selectedIcon: const Icon(Icons.repeat_on)),
                IconButton.filled(
                    key: const Key('mushaf-play-pause'),
                    tooltip: state == 'playing' ? 'إيقاف مؤقت' : 'تشغيل',
                    onPressed: state == 'loading' ? null : _toggle,
                    icon: state == 'loading'
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(state == 'playing'
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded),
                    iconSize: 30),
                TextButton.icon(
                    key: const Key('mushaf-open-tafsir'),
                    onPressed: () => _finish(tafsir: true),
                    icon: const Icon(Icons.menu_book_outlined, size: 20),
                    label: const Text('التفسير')),
              ]),
              if (duration > 0)
                Row(children: [
                  Text(_time(position), style: const TextStyle(fontSize: 11)),
                  Expanded(
                      child: SizedBox(
                          height: 24,
                          child: Slider(
                              value: position.toDouble(),
                              max: duration.toDouble(),
                              onChanged: state == 'loading'
                                  ? null
                                  : (v) async {
                                      try {
                                        await _audio.command(
                                            'seek', {'position': v.toInt()});
                                        await _refresh();
                                      } catch (_) {}
                                    }))),
                  Text(_time(duration), style: const TextStyle(fontSize: 11))
                ]),
              if (_coverage.length > 1)
                const Text('يشمل التسجيل هذه الآيات معًا لاختلاف مواضع العدّ.',
                    style: TextStyle(fontSize: 11)),
              if (state == 'completed')
                const Text('اكتمل المقطع. اضغط التشغيل للاستماع من البداية.',
                    style: TextStyle(fontSize: 11)),
              if (state == 'error')
                Text('تعذّر تشغيل التسجيل المحفوظ. حاول مجددًا.',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12)),
            ]));
      });

  @override
  Widget build(BuildContext context) => PopScope<MushafListeningResult>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish());
      },
      child: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              key: const Key('mushaf-listening-screen'),
              appBar: AppBar(
                  title: Text('سورة ${widget.surah.nameArabic}'),
                  leading: IconButton(
                      key: const Key('mushaf-close'),
                      tooltip: 'العودة',
                      onPressed: _finish,
                      icon: const Icon(Icons.arrow_back))),
              body: SafeArea(
                  child: Center(
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(children: [
                            Row(children: [
                              IconButton(
                                  key: const Key('listening-previous-page'),
                                  tooltip: 'الصفحة السابقة',
                                  onPressed: _visiblePage > 1
                                      ? () => _browseToPage(_visiblePage - 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_right,
                                      textDirection: TextDirection.ltr)),
                              Expanded(
                                  child: Text('صفحة $_visiblePage',
                                      key: const Key('listening-page-number'),
                                      textAlign: TextAlign.center)),
                              if (!_following)
                                TextButton(
                                    key: const Key('follow-recitation'),
                                    onPressed: _follow,
                                    child: const Text('متابعة التلاوة')),
                              IconButton(
                                  key: const Key('listening-next-page'),
                                  tooltip: 'الصفحة التالية',
                                  onPressed: _visiblePage < 604
                                      ? () => _browseToPage(_visiblePage + 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_left,
                                      textDirection: TextDirection.ltr))
                            ]),
                            Expanded(child: _pageViewport()),
                            _controls(),
                          ])))))));
}

/// Reusable page rendering for callers outside the main reader. The main
/// reader supplies its existing fixed Mushaf layout through pageBuilder.
class ListeningQuranPage extends StatelessWidget {
  const ListeningQuranPage(
      {super.key,
      required this.quran,
      required this.page,
      required this.highlightedAyahs});
  final WarshQuranPack quran;
  final int page;
  final Set<String> highlightedAyahs;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final script = MushafScriptSetting.current;
    final spans = <InlineSpan>[];
    final highlight = dark ? const Color(0xFF66511B) : const Color(0xFFF8E6AB);
    for (final surah in quran.surahs) {
      for (final ayah in surah.ayahs) {
        if (int.parse(canonicalWarshPageLabel(ayah.page)) != page) continue;
        if (ayah.number == 1) {
          spans.add(TextSpan(
              text: '${spans.isEmpty ? '' : '\n'}سورة ${surah.nameArabic}\n',
              style: const TextStyle(fontWeight: FontWeight.w600)));
          if (surah.hasBasmala) {
            spans.add(TextSpan(
                text:
                    '${script.text(quran.basmalaWords.map((w) => w.display).join(' '))}\n',
                style: TextStyle(
                    backgroundColor:
                        highlightedAyahs.contains('${surah.number}:0')
                            ? highlight
                            : null)));
          }
        }
        spans.add(TextSpan(
            text:
                '${script.text(ayah.words.map((w) => w.display).join(' '))} ﴿${script.number(ayah.number)}﴾ ',
            style: TextStyle(
                backgroundColor:
                    highlightedAyahs.contains('${surah.number}:${ayah.number}')
                        ? highlight
                        : null)));
      }
    }
    return ColoredBox(
        key: Key('listening-quran-page-$page'),
        color: dark ? const Color(0xFF101412) : const Color(0xFFFFFEFA),
        child: LayoutBuilder(
            builder: (context, constraints) => Padding(
                padding: const EdgeInsets.all(14),
                child: SingleChildScrollView(
                    child: ConstrainedBox(
                        constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 28)
                                .clamp(0, double.infinity)),
                        child: Text.rich(TextSpan(children: spans),
                            key: Key('listening-page-text-$page'),
                            textAlign: TextAlign.justify,
                            style: TextStyle(
                                fontFamily: script.fontFamily,
                                fontSize: 23 * script.fontScale,
                                height:
                                    script == MushafScript.mashriqi ? 2.1 : 1.8,
                                color: dark
                                    ? colors.onSurface
                                    : const Color(0xFF151515))))))));
  }
}
