import 'package:flutter/material.dart';
import '../../core/quran/mushaf_script.dart';
import '../../core/quran/warsh_quran.dart';
import '../../core/recognition/recitation_progress_tracker.dart';

class QuranSearchResult {
  const QuranSearchResult(this.surah, this.ayah);
  final QuranSurah surah;
  final QuranAyah ayah;
}

/// Text-only, on-device search. This screen has no microphone/model access.
class QuranSearchScreen extends StatefulWidget {
  const QuranSearchScreen({super.key, required this.quran});
  final WarshQuranPack quran;
  @override
  State<QuranSearchScreen> createState() => _QuranSearchScreenState();
}

class _QuranSearchScreenState extends State<QuranSearchScreen> {
  final _query = TextEditingController();
  final _index = <({QuranSearchResult result, String normalized})>[];
  List<QuranSearchResult> _results = const [];
  @override
  void initState() {
    super.initState();
    for (final surah in widget.quran.surahs) {
      for (final ayah in surah.ayahs) {
        _index.add((
          result: QuranSearchResult(surah, ayah),
          normalized: normalizeArabic(
              ayah.words.map((w) => w.recognitionNormalized).join(' '))
        ));
      }
    }
    _query.addListener(_search);
  }

  void _search() {
    final phrase = normalizeArabic(_query.text).trim();
    setState(() => _results = phrase.length < 2
        ? const []
        : _index
            .where((entry) => (' ${entry.normalized} ').contains(' $phrase '))
            .map((entry) => entry.result)
            .take(50)
            .toList());
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
          appBar: AppBar(title: const Text('البحث عن آية')),
          body: SafeArea(
              child: Column(children: [
            Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  TextField(
                      key: const Key('quran-search-query'),
                      controller: _query,
                      decoration: const InputDecoration(
                          labelText: 'اكتب كلمات متتابعة من الآية',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.search))),
                  const SizedBox(height: 10),
                  const Text(
                      'اختر النتيجة المطابقة. قد تتكرر الكلمات في أكثر من سورة. البحث يعمل دون إنترنت.')
                ])),
            Expanded(
                child: _results.isEmpty
                    ? const Center(
                        child: Text('اكتب عبارة لعرض المواضع المطابقة.'))
                    : ListView.builder(
                        key: const Key('quran-search-results'),
                        itemCount: _results.length,
                        itemBuilder: (context, index) {
                          final result = _results[index];
                          return ListTile(
                              key: Key(
                                  'quran-search-${result.surah.number}-${result.ayah.number}'),
                              title: Text(
                                  'سورة ${result.surah.nameArabic} • الآية ${result.ayah.number}'),
                              subtitle: Text(
                                  MushafScriptSetting.current.text(result
                                      .ayah.words
                                      .map((w) => w.display)
                                      .join(' ')),
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontFamily: MushafScriptSetting
                                          .current.fontFamily,
                                      fontSize: 20 *
                                          MushafScriptSetting
                                              .current.fontScale)),
                              onTap: () => Navigator.pop(context, result));
                        }))
          ]))));
}
