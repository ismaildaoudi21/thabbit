import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/audio/ayah_audio.dart';
import '../../core/interface_font.dart';
import '../../core/quran/ayah_resources.dart';
import '../../core/quran/mushaf_script.dart';
import '../../core/quran/warsh_quran.dart';
import 'mushaf_listening_screen.dart';

class AyahDetailsScreen extends StatefulWidget {
  const AyahDetailsScreen(
      {super.key,
      required this.quran,
      required this.surah,
      required this.ayah,
      this.initialTab = 0,
      this.pageBuilder});
  final WarshQuranPack quran;
  final QuranSurah surah;
  final QuranAyah ayah;

  /// 0 opens the tafsir, 1 the listening tab.
  final int initialTab;
  final PlaybackPageBuilder? pageBuilder;
  @override
  State<AyahDetailsScreen> createState() => _AyahDetailsScreenState();
}

class _AyahDetailsScreenState extends State<AyahDetailsScreen>
    with WidgetsBindingObserver {
  final _audio = AyahAudio();
  AyahResources? _resources;
  WarshReciter _reciter = WarshReciter.choices.first;
  late int _selected = widget.ayah.number;
  late int _from = _selected;
  late int _to = _selected;
  late int _tab = widget.initialTab;
  bool _checking = true;
  bool _saved = false;
  bool _downloading = false;
  bool _repeat = false;
  bool _contextAccepted = false;
  int _complete = 0;
  int _total = 0;
  int _bytes = 0;
  int _downloadDone = 0;
  int _downloadTotal = 0;
  int _position = 0;
  int _duration = 0;
  int _clip = 0;
  double _tafsirSize = 19;
  PointerDownEvent? _ayahSwipeStart;
  String _state = 'stopped';
  String? _error;
  Timer? _timer;
  bool _refreshing = false;
  bool _showingMushaf = false;
  QuranAyah get _ayah => widget.surah.ayahs[_selected - 1];
  AyahAudioPlan get _plan => _resources!.passage(
      widget.surah.number, _from, _to, widget.surah.ayahCount, _reciter);
  Map<String, Object> get _downloadArgs =>
      _resources!.surahDownload(widget.surah.number, _reciter);
  MushafScript get _script => MushafScriptSetting.current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final resources = await AyahResources.load();
      final reciter = await _audio.preferredReciter();
      if (!mounted) return;
      setState(() {
        _resources = resources;
        _reciter = reciter;
        _error = null;
      });
      await _cache();
      await _refresh();
      if (_downloading) _poll();
    } catch (_) {
      if (mounted) {
        setState(() {
          _checking = false;
          _error = 'تعذّر فتح مصادر الآية. أعد المحاولة.';
        });
      }
    }
  }

  Future<void> _cache() async {
    if (!mounted) return;
    setState(() => _checking = true);
    try {
      final cache = await _audio.cache(_downloadArgs);
      if (mounted) {
        setState(() {
          _saved = cache['saved'] == true;
          _complete = (cache['complete'] as int?) ?? 0;
          _total = (cache['total'] as int?) ?? 0;
          _bytes = (cache['bytes'] as int?) ?? 0;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذّر فحص التسجيلات المحفوظة. أعد المحاولة.');
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _command(String command, [Map<String, Object>? args]) async {
    try {
      await _audio.command(command, args);
      if (!mounted) return;
      if (command == 'stop') {
        setState(() {
          _state = 'stopped';
          _position = 0;
          _duration = 0;
          _clip = 0;
        });
      } else {
        await _refresh();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذّر التحكم بالتلاوة. أعد المحاولة.');
      }
    }
  }

  Future<void> _selectReciter(String id) async {
    setState(() => _checking = true);
    await _command('stop');
    try {
      final reciter = WarshReciter.byId(id);
      await _audio.selectReciter(reciter);
      if (!mounted) return;
      setState(() {
        _reciter = reciter;
        _saved = false;
        _contextAccepted = false;
        _error = null;
      });
      await _cache();
    } catch (_) {
      if (mounted) {
        setState(() {
          _checking = false;
          _error = 'تعذّر حفظ القارئ المفضل.';
        });
      }
    }
  }

  Future<void> _range(int first, int last) async {
    await _command('stop');
    if (mounted) {
      setState(() {
        _from = first;
        _to = last;
        _contextAccepted = false;
        _error = null;
      });
    }
  }

  Future<void> _selectAyah(int number) async {
    await _range(number, number);
    if (mounted) setState(() => _selected = number);
  }

  void _finishAyahSwipe(PointerUpEvent event) {
    final start = _ayahSwipeStart;
    _ayahSwipeStart = null;
    if (start == null || start.pointer != event.pointer) return;
    // A held gesture belongs to text selection. Quick horizontal swipes
    // navigate even when SelectableText claims the gesture for itself.
    if (event.timeStamp - start.timeStamp >= kLongPressTimeout) return;
    final delta = event.position - start.position;
    if (delta.dx.abs() < 48 || delta.dx.abs() < delta.dy.abs() * 1.5) return;
    // Like turning a page in an Arabic mushaf: the next ayah lies to the
    // left, so dragging toward the right brings it in.
    final next = _selected + (delta.dx > 0 ? 1 : -1);
    if (next < 1 || next > widget.surah.ayahCount) return;
    unawaited(HapticFeedback.selectionClick());
    unawaited(_selectAyah(next));
  }

  Widget _ayahSwipeRegion(Widget child) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _ayahSwipeStart = _ayahSwipeStart == null &&
                (event.kind == PointerDeviceKind.touch ||
                    event.kind == PointerDeviceKind.stylus)
            ? event
            : null;
      },
      onPointerUp: _finishAyahSwipe,
      onPointerCancel: (_) => _ayahSwipeStart = null,
      child: child);

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(
        const Duration(milliseconds: 400), (_) => unawaited(_refresh()));
  }

  Future<void> _refresh() async {
    if (_refreshing || _showingMushaf) return;
    _refreshing = true;
    try {
      final s = await _audio.status();
      if (!mounted || _showingMushaf || s.isEmpty) return;
      setState(() {
        _state = s['state'] as String? ?? 'stopped';
        _position = (s['position'] as int?) ?? 0;
        _duration = (s['duration'] as int?) ?? 0;
        _clip = (s['clip'] as int?) ?? 0;
        _downloading = s['downloadState'] == 'downloading' &&
            s['downloadSurah'] == widget.surah.number &&
            s['downloadReciter'] == _reciter.id;
        _downloadDone = (s['downloadDone'] as int?) ?? 0;
        _downloadTotal = (s['downloadTotal'] as int?) ?? 0;
        if (_state == 'error') {
          _error =
              'تعذّر تشغيل التسجيل المحفوظ. أعد تحميل السورة إذا كان الملف تالفًا.';
        }
      });
      if (!_downloading && _state != 'playing' && _state != 'loading') {
        _timer?.cancel();
      }
    } catch (_) {
      /* A stopped native channel must not disturb offline tafsir. */
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _play() async {
    _error = null;
    if (_state == 'playing' || _state == 'paused') {
      await _command(_state == 'playing' ? 'pause' : 'resume');
    } else {
      setState(() => _state = 'loading');
      try {
        await _audio.play(_plan, repeat: _repeat);
      } catch (_) {
        if (mounted) {
          setState(() {
            _state = 'error';
            _error = 'تعذّر تشغيل المقطع. تحقق من اكتمال تحميل السورة.';
          });
        }
        return;
      }
    }
    if (mounted) {
      _timer?.cancel();
      _showingMushaf = true;
      final result = await Navigator.of(context).push<MushafListeningResult>(
          MaterialPageRoute(
              builder: (_) => MushafListeningScreen(
                  quran: widget.quran,
                  surah: widget.surah,
                  plan: _plan,
                  firstAyah: _from,
                  lastAyah: _to,
                  repeat: _repeat,
                  pageBuilder: widget.pageBuilder)));
      if (!mounted) return;
      _showingMushaf = false;
      setState(() {
        _state = 'stopped';
        _duration = 0;
        _position = 0;
        if (result != null) _repeat = result.repeat;
        if (result?.tafsirAyah case final ayah?) {
          _selected = ayah;
          _tab = 0;
        }
      });
      await _refresh();
      if (_downloading) _poll();
    }
  }

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _downloadDone = 0;
      _downloadTotal = _total;
      _error = null;
    });
    _poll();
    try {
      await _audio.download(_downloadArgs);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'cancelled'
            ? 'أُلغي التحميل. يمكنك إعادة المحاولة لاحقًا.'
            : e.code == 'busy'
                ? 'هناك تحميل جارٍ لسورة أخرى. انتظر اكتماله.'
                : 'لم يكتمل تحميل السورة. تحقق من الإنترنت والمساحة المتاحة ثم أعد المحاولة.');
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذّر تحميل السورة. أعد المحاولة.');
    } finally {
      if (mounted) {
        setState(() => _downloading = false);
        await _cache();
        await _refresh();
      }
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
                title: const Text('حذف تسجيل السورة؟'),
                content: Text(
                    'سيُحذف تسجيل ${widget.surah.nameArabic} بصوت ${_reciter.name} من الجهاز. يمكنك تحميله مجددًا.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('إلغاء')),
                  FilledButton(
                      key: const Key('confirm-delete-surah'),
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('حذف التسجيل'))
                ])));
    if (confirmed != true || !mounted) return;
    await _command('stop');
    setState(() => _checking = true);
    try {
      await _audio.delete(_downloadArgs);
      await _cache();
    } catch (_) {
      if (mounted) {
        setState(() {
          _checking = false;
          _error = 'تعذّر حذف التسجيل.';
        });
      }
    }
  }

  Future<void> _copyTafsir() async {
    final text = _resources!.tafsir(widget.surah.number, _selected).join('\n\n');
    await Clipboard.setData(ClipboardData(
        text: '$text\n\n— التفسير الميسر، ${widget.surah.nameArabic} $_selected'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('نُسخ التفسير', textDirection: TextDirection.rtl)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && !_showingMushaf) {
      unawaited(_command('pause'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_audio.command('stop').catchError((Object _) {}));
    super.dispose();
  }

  String _time(int ms) =>
      '${ms ~/ 60000}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}';

  Widget _pill(ColorScheme colors, IconData icon, String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: .7),
          borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: colors.primary),
        const SizedBox(width: 5),
        Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600))),
      ]));

  Widget _verseCard(ColorScheme colors) {
    final script = _script;
    final count = widget.surah.ayahCount;
    return Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
        decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [
                  colors.primaryContainer.withValues(alpha: .75),
                  colors.secondaryContainer.withValues(alpha: .45),
                ]),
            border: Border.all(color: colors.primary.withValues(alpha: .18)),
            borderRadius: BorderRadius.circular(28)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            IconButton.filledTonal(
                key: const Key('previous-tafsir-ayah'),
                tooltip: 'الآية السابقة',
                onPressed:
                    _selected > 1 ? () => _selectAyah(_selected - 1) : null,
                icon: const Icon(Icons.chevron_right,
                    textDirection: TextDirection.ltr)),
            Expanded(
                child: Column(children: [
              Text('سورة ${widget.surah.nameArabic}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: colors.primary,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _pill(colors, Icons.format_list_numbered_rtl,
                        'الآية ${script.number(_selected)}/${script.number(count)}'),
                    _pill(colors, Icons.auto_stories_outlined,
                        'صفحة ${script.number(int.parse(canonicalWarshPageLabel(_ayah.page)))}'),
                  ]),
            ])),
            IconButton.filledTonal(
                key: const Key('next-tafsir-ayah'),
                tooltip: 'الآية التالية',
                onPressed:
                    _selected < count ? () => _selectAyah(_selected + 1) : null,
                icon: const Icon(Icons.chevron_left,
                    textDirection: TextDirection.ltr)),
          ]),
          const SizedBox(height: 8),
          ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 150),
              child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SelectableText(
                      script.text(_ayah.words.map((w) => w.display).join(' ')),
                      key: const Key('selected-ayah-text'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontFamily: script.fontFamily,
                          fontSize: 27 * script.fontScale,
                          height: script == MushafScript.mashriqi ? 2 : 1.7)))),
          const SizedBox(height: 10),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                      key: const Key('ayah-position-in-surah'),
                      minHeight: 4,
                      value: _selected / count,
                      backgroundColor: colors.surface.withValues(alpha: .6)))),
          const SizedBox(height: 6),
          Text('اسحب يمينًا للآية التالية ويسارًا للسابقة',
              style: TextStyle(
                  fontSize: 11,
                  color: colors.onSurfaceVariant.withValues(alpha: .9))),
        ]));
  }

  Widget _sectionTitle(String title, IconData icon, ColorScheme colors) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Icon(icon, size: 20, color: colors.primary),
            const SizedBox(width: 8),
            Text(title,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ]));

  BoxDecoration _cardDecoration(ColorScheme colors) => BoxDecoration(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: colors.outlineVariant.withValues(alpha: .5)));

  /// A card that is itself a Material, so list tiles inside it can paint
  /// their ink and backgrounds.
  Widget _materialCard(ColorScheme colors,
          {required Widget child, EdgeInsets padding = EdgeInsets.zero}) =>
      Material(
          color: colors.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: .5))),
          child: Padding(padding: padding, child: child));

  Widget _tafsirPane(ColorScheme colors) {
    final hasContext =
        _resources!.tafsirContext(widget.surah.number, _selected).isNotEmpty;
    return ListView(
        key: const Key('tafsir-pane'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Row(children: [
            Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.menu_book_rounded, color: colors.primary)),
            const SizedBox(width: 12),
            const Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('التفسير الميسر',
                      style:
                          TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                  Text('مجمع الملك فهد لطباعة المصحف الشريف',
                      style: TextStyle(fontSize: 12)),
                ])),
            Container(
                decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      tooltip: 'تصغير التفسير',
                      visualDensity: VisualDensity.compact,
                      onPressed: _tafsirSize > 16
                          ? () => setState(() => _tafsirSize--)
                          : null,
                      icon: const Icon(Icons.text_decrease, size: 20)),
                  IconButton(
                      tooltip: 'تكبير التفسير',
                      visualDensity: VisualDensity.compact,
                      onPressed: _tafsirSize < 27
                          ? () => setState(() => _tafsirSize++)
                          : null,
                      icon: const Icon(Icons.text_increase, size: 20)),
                  IconButton(
                      key: const Key('copy-tafsir'),
                      tooltip: 'نسخ التفسير',
                      visualDensity: VisualDensity.compact,
                      onPressed: _copyTafsir,
                      icon: const Icon(Icons.copy_rounded, size: 19)),
                ])),
          ]),
          const SizedBox(height: 14),
          if (hasContext)
            Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: colors.tertiaryContainer.withValues(alpha: .6),
                    borderRadius: BorderRadius.circular(16)),
                child: Row(children: [
                  Icon(Icons.info_outline_rounded,
                      size: 18, color: colors.onTertiaryContainer),
                  const SizedBox(width: 8),
                  const Expanded(
                      child: Text(
                          'قد يشرح النص جزءًا من آية مجاورة لاختلاف مواضع عدّ الآيات في المصدر.',
                          style: TextStyle(fontSize: 13, height: 1.6))),
                ])),
          Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              decoration: _cardDecoration(colors),
              child: SelectableText(
                  _resources!.tafsir(widget.surah.number, _selected).join('\n\n'),
                  key: const Key('muyassar-text'),
                  style: TextStyle(fontSize: _tafsirSize, height: 2))),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip(
                avatar: Icon(Icons.offline_pin_outlined,
                    size: 16, color: colors.primary),
                label: const Text('متاح دائمًا دون إنترنت'),
                visualDensity: VisualDensity.compact),
            const Chip(
                avatar: Icon(Icons.source_outlined, size: 16),
                label: Text('Tanzil.net'),
                visualDensity: VisualDensity.compact),
          ]),
          const SizedBox(height: 8),
          const Text(
              'نص المصدر محفوظ كما ورد، وقد يشرح أوجه قراءة أخرى.',
              style: TextStyle(fontSize: 12)),
        ]);
  }

  Widget _listeningPane(ColorScheme colors) {
    final plan = _plan;
    final contextAllowed = plan.contextAyahs.isEmpty || _contextAccepted;
    final busy = _checking || _downloading;
    final count = widget.surah.ayahCount;
    return ListView(
        key: const Key('listening-pane'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
              padding: const EdgeInsets.all(16),
              decoration: _cardDecoration(colors),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle(
                        'القارئ', Icons.record_voice_over_outlined, colors),
                    DropdownButtonFormField<String>(
                        key: ValueKey('ayah-reciter-${_reciter.id}'),
                        initialValue: _reciter.id,
                        isExpanded: true,
                        decoration: InputDecoration(
                            labelText: 'ورش عن نافع',
                            filled: true,
                            fillColor: colors.surface,
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16))),
                        items: [
                          for (final r in WarshReciter.choices)
                            DropdownMenuItem(value: r.id, child: Text(r.name))
                        ],
                        onChanged: busy ? null : (id) => _selectReciter(id!)),
                    const SizedBox(height: 6),
                    const Text('يُحفظ اختيار القارئ تلقائيًا.',
                        style: TextStyle(fontSize: 12)),
                  ])),
          const SizedBox(height: 12),
          Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: _saved
                      ? colors.primaryContainer.withValues(alpha: .45)
                      : colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                      color: _saved
                          ? colors.primary.withValues(alpha: .35)
                          : colors.outlineVariant.withValues(alpha: .5))),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Icon(
                          _saved
                              ? Icons.offline_pin_rounded
                              : Icons.download_for_offline_outlined,
                          color: colors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Text(
                              _saved
                                  ? 'السورة محفوظة دون إنترنت'
                                  : 'تحميل السورة كاملة',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)))
                    ]),
                    const SizedBox(height: 8),
                    Text(_saved
                        ? '${(_bytes / 1048576).toStringAsFixed(1)} MB • بصوت ${_reciter.name}'
                        : _complete > 0
                            ? 'تحميل السورة غير مكتمل • ${(_bytes / 1048576).toStringAsFixed(1)} MB محفوظة'
                            : 'حمّل مرة واحدة، ثم استمع لكل آيات السورة دون اتصال.'),
                    if (_checking)
                      const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator()),
                    if (_downloading) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                              minHeight: 6,
                              value: _downloadTotal > 0
                                  ? (_downloadDone / _downloadTotal).clamp(0, 1)
                                  : null)),
                      const SizedBox(height: 8),
                      Text(_downloadTotal > 0
                          ? 'جارٍ تحميل السورة… ${(_downloadDone * 100 / _downloadTotal).round()}٪'
                          : 'جارٍ تجهيز التحميل…'),
                      Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                              key: const Key('cancel-surah-download'),
                              onPressed: () => _audio.command('cancelDownload'),
                              child: const Text('إلغاء التحميل')))
                    ],
                    if (!_saved && !_downloading) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                          key: const Key('download-surah-audio'),
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(48)),
                          onPressed: busy ? null : _download,
                          icon: const Icon(Icons.download_rounded),
                          label: const Text('تحميل السورة كاملة')),
                      const SizedBox(height: 6),
                      const Text(
                          'يتطلب التحميل الإنترنت ويتصل بـ EveryAyah. لا يُرسل صوتك أو تقدمك.',
                          style: TextStyle(fontSize: 12))
                    ],
                    if ((_saved || _complete > 0) && !_downloading)
                      Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                              key: const Key('delete-surah-audio'),
                              onPressed: busy ? null : _delete,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('حذف تسجيل السورة من الجهاز'))),
                  ])),
          const SizedBox(height: 12),
          _materialCard(colors,
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionTitle('اختر المقطع', Icons.tune_rounded, colors),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      ChoiceChip(
                          key: const Key('listen-selected-ayah'),
                          avatar: const Icon(Icons.short_text, size: 18),
                          label: const Text('هذه الآية'),
                          selected: _from == _selected && _to == _selected,
                          onSelected: (_) => _range(_selected, _selected)),
                      ChoiceChip(
                          key: const Key('listen-to-surah-end'),
                          avatar: const Icon(Icons.low_priority_rounded,
                              size: 18),
                          label: const Text('من هنا إلى آخرها'),
                          selected: _from == _selected &&
                              _to == count &&
                              _selected != count,
                          onSelected: (_) => _range(_selected, count)),
                      ChoiceChip(
                          key: const Key('listen-whole-surah'),
                          avatar: const Icon(Icons.queue_music, size: 18),
                          label: const Text('السورة كاملة'),
                          selected: _from == 1 && _to == count,
                          onSelected: (_) => _range(1, count)),
                    ]),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(
                          child: DropdownButtonFormField<int>(
                              key: ValueKey('passage-from-$_from'),
                              initialValue: _from,
                              decoration: const InputDecoration(
                                  labelText: 'من الآية'),
                              isExpanded: true,
                              items: [
                                for (var i = 1; i <= count; i++)
                                  DropdownMenuItem(value: i, child: Text('$i'))
                              ],
                              onChanged: (n) => _range(n!, _to < n ? n : _to))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: DropdownButtonFormField<int>(
                              key: ValueKey('passage-to-$_from-$_to'),
                              initialValue: _to,
                              decoration: const InputDecoration(
                                  labelText: 'إلى الآية'),
                              isExpanded: true,
                              items: [
                                for (var i = _from; i <= count; i++)
                                  DropdownMenuItem(value: i, child: Text('$i'))
                              ],
                              onChanged: (n) => _range(_from, n!)))
                    ]),
                    if (plan.contextAyahs.isNotEmpty)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: CheckboxListTile(
                              key: const Key('accept-audio-context'),
                              contentPadding: EdgeInsets.zero,
                              title: const Text('السماح بالمقطع الأوسع'),
                              subtitle: Text(
                                  'التسجيل الأصلي يشمل أيضًا جزءًا من الآيات ${plan.contextAyahs.join('، ')} لاختلاف حدود العدّ.'),
                              value: _contextAccepted,
                              onChanged: (v) =>
                                  setState(() => _contextAccepted = v!))),
                  ])),
          const SizedBox(height: 16),
          FilledButton.icon(
              key: const Key('play-ayah-audio'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(58),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                  textStyle: const TextStyle(
                      fontFamily: interfaceFont,
                      fontSize: 17,
                      fontWeight: FontWeight.w800)),
              onPressed:
                  _saved && !busy && contextAllowed && _state != 'loading'
                      ? _play
                      : null,
              icon: Icon(
                  _state == 'playing'
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 30),
              label: Text(_state == 'loading'
                  ? 'جارٍ التحضير…'
                  : _state == 'playing'
                      ? 'إيقاف مؤقت'
                      : _state == 'paused'
                          ? 'متابعة التلاوة'
                          : _from == _to
                              ? 'استماع للآية $_from'
                              : 'استماع للآيات $_from–$_to')),
          if (_duration > 0) ...[
            const SizedBox(height: 10),
            Text(
                'الآية ${plan.displayAyahs[_clip.clamp(0, plan.displayAyahs.length - 1)]}',
                textAlign: TextAlign.center),
            Slider(
                value: _position.clamp(0, _duration).toDouble(),
                max: _duration.toDouble(),
                onChanged: (v) => setState(() => _position = v.toInt()),
                onChangeEnd: (v) => _command('seek', {'position': v.toInt()})),
            Text('${_time(_position)} / ${_time(_duration)}',
                textAlign: TextAlign.center)
          ],
          const SizedBox(height: 8),
          _materialCard(colors,
              child: SwitchListTile(
                  key: const Key('repeat-ayah-audio'),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                  secondary: Icon(Icons.repeat_rounded, color: colors.primary),
                  title: const Text('تكرار المقطع'),
                  subtitle:
                      const Text('إعادة الآيات المحددة تلقائيًا حتى توقفها'),
                  value: _repeat,
                  onChanged: (v) {
                    setState(() => _repeat = v);
                    unawaited(_command('repeat', {'enabled': v}));
                  })),
          const SizedBox(height: 12),
          const Text(
              'الاستماع محلي بعد التحميل. يتوقف الميكروفون أثناء فتح هذه الشاشة. ارجع إلى المصحف لاستئناف التسميع.',
              style: TextStyle(fontSize: 12, height: 1.7)),
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
            key: const Key('ayah-details-screen'),
            appBar: AppBar(
                centerTitle: true,
                title: const Text('التفسير والتلاوة',
                    style: TextStyle(fontWeight: FontWeight.w800))),
            body: SafeArea(
                child: Column(children: [
              _ayahSwipeRegion(_verseCard(colors)),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          style: SegmentedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              textStyle: const TextStyle(
                                  fontFamily: interfaceFont,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700)),
                          segments: const [
                            ButtonSegment(
                                value: 0,
                                label: Text('التفسير'),
                                icon: Icon(Icons.menu_book_outlined)),
                            ButtonSegment(
                                value: 1,
                                label: Text('الاستماع'),
                                icon: Icon(Icons.headphones_outlined))
                          ],
                          selected: {
                            _tab
                          },
                          onSelectionChanged: (s) =>
                              setState(() => _tab = s.first)))),
              if (_error != null)
                Container(
                    margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: colors.errorContainer,
                        borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      Icon(Icons.error_outline_rounded,
                          size: 18, color: colors.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(_error!,
                              key: const Key('ayah-audio-error'),
                              style:
                                  TextStyle(color: colors.onErrorContainer))),
                    ])),
              if (_resources == null)
                Expanded(
                    child: Center(
                        child: _error == null
                            ? const CircularProgressIndicator()
                            : TextButton(
                                onPressed: _load,
                                child: const Text('إعادة المحاولة'))))
              else
                Expanded(
                    child: IndexedStack(index: _tab, children: [
                  _ayahSwipeRegion(_tafsirPane(colors)),
                  _listeningPane(colors)
                ])),
              if (_tab == 0 && (_state == 'playing' || _state == 'paused'))
                Material(
                    color: colors.surfaceContainerHigh,
                    child: ListTile(
                        dense: true,
                        leading: Icon(Icons.graphic_eq_rounded,
                            color: colors.primary),
                        title: Text('${_reciter.name} • الآيات $_from–$_to'),
                        trailing: IconButton.filled(
                            onPressed: _play,
                            icon: Icon(_state == 'playing'
                                ? Icons.pause
                                : Icons.play_arrow)))),
            ]))));
  }
}
