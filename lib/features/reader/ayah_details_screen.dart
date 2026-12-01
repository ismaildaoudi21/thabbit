import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/audio/ayah_audio.dart';
import '../../core/quran/ayah_resources.dart';
import '../../core/quran/warsh_quran.dart';
import 'mushaf_listening_screen.dart';

class AyahDetailsScreen extends StatefulWidget {
  const AyahDetailsScreen(
      {super.key,
      required this.quran,
      required this.surah,
      required this.ayah,
      this.pageBuilder});
  final WarshQuranPack quran;
  final QuranSurah surah;
  final QuranAyah ayah;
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
  int _tab = 0;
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
    final next = _selected + (delta.dx < 0 ? 1 : -1);
    if (next < 1 || next > widget.surah.ayahCount) return;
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

  Widget _verseCard(ColorScheme colors) => Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: colors.primaryContainer.withValues(alpha: .35),
          borderRadius: BorderRadius.circular(24)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          IconButton(
              key: const Key('previous-tafsir-ayah'),
              tooltip: 'الآية السابقة',
              onPressed:
                  _selected > 1 ? () => _selectAyah(_selected - 1) : null,
              icon: const Icon(Icons.chevron_right,
                  textDirection: TextDirection.ltr)),
          Expanded(
              child: Text('${widget.surah.nameArabic} • الآية $_selected',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: colors.primary, fontWeight: FontWeight.w700))),
          IconButton(
              key: const Key('next-tafsir-ayah'),
              tooltip: 'الآية التالية',
              onPressed: _selected < widget.surah.ayahCount
                  ? () => _selectAyah(_selected + 1)
                  : null,
              icon: const Icon(Icons.chevron_left,
                  textDirection: TextDirection.ltr))
        ]),
        ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 142),
            child: SingleChildScrollView(
                child: SelectableText(
                    _ayah.words.map((w) => w.display).join(' '),
                    key: const Key('selected-ayah-text'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontFamily: 'KFGQPCWarsh',
                        fontSize: 27,
                        height: 1.7)))),
      ]));

  Widget _tafsirPane() => ListView(
          key: const Key('tafsir-pane'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Row(children: [
              const Expanded(
                  child: Text('التفسير الميسر',
                      style: TextStyle(
                          fontSize: 21, fontWeight: FontWeight.w700))),
              IconButton(
                  tooltip: 'تصغير التفسير',
                  onPressed: _tafsirSize > 16
                      ? () => setState(() => _tafsirSize--)
                      : null,
                  icon: const Icon(Icons.text_decrease)),
              IconButton(
                  tooltip: 'تكبير التفسير',
                  onPressed: _tafsirSize < 27
                      ? () => setState(() => _tafsirSize++)
                      : null,
                  icon: const Icon(Icons.text_increase))
            ]),
            const Text('مجمع الملك فهد لطباعة المصحف الشريف',
                style: TextStyle(fontSize: 12)),
            const SizedBox(height: 16),
            if (_resources!
                .tafsirContext(widget.surah.number, _selected)
                .isNotEmpty)
              const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                      'قد يشرح النص جزءًا من آية مجاورة لاختلاف مواضع عدّ الآيات في المصدر.')),
            SelectableText(
                _resources!.tafsir(widget.surah.number, _selected).join('\n\n'),
                key: const Key('muyassar-text'),
                style: TextStyle(fontSize: _tafsirSize, height: 1.9)),
            const SizedBox(height: 24),
            const Row(children: [
              Icon(Icons.offline_pin_outlined, size: 16),
              SizedBox(width: 8),
              Text('التفسير متاح دائمًا دون إنترنت')
            ]),
            const SizedBox(height: 8),
            const Text(
                'نص المصدر عبر Tanzil.net محفوظ كما ورد، وقد يشرح أوجه قراءة أخرى.',
                style: TextStyle(fontSize: 12)),
          ]);

  Widget _listeningPane(ColorScheme colors) {
    final plan = _plan;
    final contextAllowed = plan.contextAyahs.isEmpty || _contextAccepted;
    final busy = _checking || _downloading;
    return ListView(
        key: const Key('listening-pane'),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          DropdownButtonFormField<String>(
              key: ValueKey('ayah-reciter-${_reciter.id}'),
              initialValue: _reciter.id,
              isExpanded: true,
              decoration: const InputDecoration(
                  labelText: 'القارئ • ورش عن نافع',
                  prefixIcon: Icon(Icons.record_voice_over_outlined)),
              items: [
                for (final r in WarshReciter.choices)
                  DropdownMenuItem(value: r.id, child: Text(r.name))
              ],
              onChanged: busy ? null : (id) => _selectReciter(id!)),
          const SizedBox(height: 8),
          const Text('يُحفظ اختيار القارئ تلقائيًا.',
              style: TextStyle(fontSize: 12)),
          const SizedBox(height: 18),
          Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(20)),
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
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)))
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
                      LinearProgressIndicator(
                          value: _downloadTotal > 0
                              ? (_downloadDone / _downloadTotal).clamp(0, 1)
                              : null),
                      const SizedBox(height: 8),
                      Text(_downloadTotal > 0
                          ? 'جارٍ تحميل السورة… ${(_downloadDone * 100 / _downloadTotal).round()}٪'
                          : 'جارٍ تجهيز التحميل…'),
                      TextButton(
                          key: const Key('cancel-surah-download'),
                          onPressed: () => _audio.command('cancelDownload'),
                          child: const Text('إلغاء التحميل'))
                    ],
                    if (!_saved && !_downloading) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                          key: const Key('download-surah-audio'),
                          onPressed: busy ? null : _download,
                          icon: const Icon(Icons.download_rounded),
                          label: const Text('تحميل السورة كاملة')),
                      const SizedBox(height: 6),
                      const Text(
                          'يتطلب التحميل الإنترنت ويتصل بـ EveryAyah. لا يُرسل صوتك أو تقدمك.',
                          style: TextStyle(fontSize: 12))
                    ],
                    if ((_saved || _complete > 0) && !_downloading)
                      TextButton.icon(
                          key: const Key('delete-surah-audio'),
                          onPressed: busy ? null : _delete,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('حذف تسجيل السورة من الجهاز')),
                  ])),
          const SizedBox(height: 20),
          const Text('اختر المقطع',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            ActionChip(
                key: const Key('listen-selected-ayah'),
                avatar: const Icon(Icons.short_text, size: 18),
                label: const Text('هذه الآية'),
                onPressed: () => _range(_selected, _selected)),
            ActionChip(
                key: const Key('listen-whole-surah'),
                avatar: const Icon(Icons.queue_music, size: 18),
                label: const Text('السورة كاملة'),
                onPressed: () => _range(1, widget.surah.ayahCount))
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: DropdownButtonFormField<int>(
                    key: ValueKey('passage-from-$_from'),
                    initialValue: _from,
                    decoration: const InputDecoration(labelText: 'من الآية'),
                    isExpanded: true,
                    items: [
                      for (var i = 1; i <= widget.surah.ayahCount; i++)
                        DropdownMenuItem(value: i, child: Text('$i'))
                    ],
                    onChanged: (n) => _range(n!, _to < n ? n : _to))),
            const SizedBox(width: 12),
            Expanded(
                child: DropdownButtonFormField<int>(
                    key: ValueKey('passage-to-$_from-$_to'),
                    initialValue: _to,
                    decoration: const InputDecoration(labelText: 'إلى الآية'),
                    isExpanded: true,
                    items: [
                      for (var i = _from; i <= widget.surah.ayahCount; i++)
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
                    onChanged: (v) => setState(() => _contextAccepted = v!))),
          const SizedBox(height: 20),
          FilledButton.icon(
              key: const Key('play-ayah-audio'),
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54)),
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
                          : 'استماع للمقطع')),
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
          SwitchListTile(
              key: const Key('repeat-ayah-audio'),
              contentPadding: EdgeInsets.zero,
              title: const Text('تكرار المقطع'),
              subtitle: const Text('إعادة الآيات المحددة تلقائيًا حتى توقفها'),
              value: _repeat,
              onChanged: (v) {
                setState(() => _repeat = v);
                unawaited(_command('repeat', {'enabled': v}));
              }),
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
            appBar: AppBar(title: const Text('التفسير والتلاوة')),
            body: SafeArea(
                child: Column(children: [
              _ayahSwipeRegion(_verseCard(colors)),
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<int>(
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
                Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                    child: Text(_error!,
                        key: const Key('ayah-audio-error'),
                        style: TextStyle(color: colors.error))),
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
                  _ayahSwipeRegion(_tafsirPane()),
                  _listeningPane(colors)
                ])),
              if (_tab == 0 && (_state == 'playing' || _state == 'paused'))
                ListTile(
                    dense: true,
                    leading: const Icon(Icons.headphones),
                    title: Text('${_reciter.name} • الآيات $_from–$_to'),
                    trailing: IconButton(
                        onPressed: _play,
                        icon: Icon(_state == 'playing'
                            ? Icons.pause
                            : Icons.play_arrow))),
            ]))));
  }
}
