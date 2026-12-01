import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const ayahResourcesAsset = 'assets/quran/ayah_resources_v1.json';

void registerAyahResourceLicenses() {
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(
      ['Tafsir al-Muyassar / Tanzil'],
      'Tafsir al-Muyassar: King Fahad Quran Complex. Source: https://tanzil.net/trans/ar.muyassar '
      '(January 7, 2011 edition). Source text preserved without editorial changes. '
      'Tanzil translation terms: non-commercial use only; other uses require permission '
      'from the translator or publisher. https://tanzil.net/trans/')));
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(
      ['Quranpedia counting-boundary data'],
      'Source: https://github.com/quran-ws/qiraat-ayah-map at '
      '076255281ec6f76241d7e901e27072733d02a18d\n\n'
      'MIT License\n\nCopyright (c) 2026 Quranpedia\n\n'
      'Permission is hereby granted, free of charge, to any person obtaining a copy '
      'of this software and associated documentation files (the "Software"), to deal '
      'in the Software without restriction, including without limitation the rights '
      'to use, copy, modify, merge, publish, distribute, sublicense, and/or sell '
      'copies of the Software, and to permit persons to whom the Software is '
      'furnished to do so, subject to the following conditions:\n\n'
      'The above copyright notice and this permission notice shall be included in all '
      'copies or substantial portions of the Software.\n\n'
      'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR '
      'IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, '
      'FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE '
      'AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER '
      'LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, '
      'OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.')));
}

class WarshReciter {
  const WarshReciter(this.id, this.name);
  final String id;
  final String name;
  static const choices = [
    WarshReciter('abdul-basit', 'عبد الباسط عبد الصمد'),
    WarshReciter('ibrahim', 'إبراهيم الدوسري'),
    WarshReciter('yassin', 'ياسين الجزائري'),
  ];
  static WarshReciter byId(String? id) =>
      choices.where((r) => r.id == id).firstOrNull ?? choices.first;
}

class AyahAudioPlan {
  const AyahAudioPlan(this.reciter, this.clips, this.contextAyahs,
      {this.displayAyahs = const [], this.clipAyahs = const []});
  final WarshReciter reciter;
  final List<Map<String, String>> clips;

  /// Other displayed Warsh ayahs included by an indivisible source recording.
  final List<int> contextAyahs;
  final List<int> displayAyahs;

  /// Complete Warsh coverage per recording, including any accepted wider context.
  /// An empty entry represents the unnumbered Warsh basmala.
  final List<List<int>> clipAyahs;
  bool get available =>
      clips.isNotEmpty && clips.every((c) => c['md5'] != null);
  Map<String, Object> arguments({bool repeat = false}) => {
        'reciter': reciter.id,
        'clips': clips,
        'repeat': repeat,
      };
}

/// Loaded only when opening an ayah, never on the recognition/startup path.
class AyahResources {
  AyahResources.fromJson(this._data);
  final Map<String, dynamic> _data;
  static Future<AyahResources>? _cached;
  static Future<AyahResources> load() async {
    if (_cached case final pending?) return pending;
    final future = _load();
    _cached = future;
    try {
      return await future;
    } catch (_) {
      _cached = null;
      rethrow;
    }
  }

  static Future<AyahResources> _load() async {
    final source = await rootBundle.loadString(ayahResourcesAsset);
    return AyahResources.fromJson(await compute(_decode, source));
  }

  static Map<String, dynamic> _decode(String source) =>
      jsonDecode(source) as Map<String, dynamic>;

  Map<String, dynamic> _mapping(int surah, int ayah) =>
      (_data['ayahs'] as Map<String, dynamic>)['$surah:$ayah']
          as Map<String, dynamic>;

  List<String> tafsir(int surah, int ayah) => [
        for (final source in _mapping(surah, ayah)['kufi'] as List)
          (_data['texts'] as Map<String, dynamic>)['$surah:$source'] as String,
      ];

  List<int> tafsirContext(int surah, int ayah) =>
      List<int>.from(_mapping(surah, ayah)['context'] as List);

  /// Download the whole source surah, independently of the listening range.
  Map<String, Object> surahDownload(int surah, WarshReciter reciter) {
    final catalogue = (_data['catalogues'] as Map)[reciter.id] as Map;
    final prefix = surah.toString().padLeft(3, '0');
    final names = catalogue.keys
        .cast<String>()
        .where((n) => n.startsWith(prefix))
        .toList()
      ..sort();
    return {
      'surah': surah,
      'reciter': reciter.id,
      'clips': [
        for (final name in names)
          {'file': name, 'md5': catalogue[name] as String}
      ]
    };
  }

  AyahAudioPlan passage(
      int surah, int first, int last, int ayahCount, WarshReciter reciter) {
    if (first < 1 || last < first || last > ayahCount) {
      throw RangeError('Invalid ayah range');
    }
    final byFile = <String, Map<String, String>>{};
    final display = <String, int>{};
    final context = <int>{};
    for (var ayah = first; ayah <= last; ayah++) {
      final plan = audio(surah, ayah, reciter);
      context.addAll(plan.contextAyahs);
      for (final clip in plan.clips) {
        byFile[clip['file']!] = clip;
        display.putIfAbsent(clip['file']!, () => ayah);
      }
    }
    // Include the numbered source basmala for a complete Kufi Fatiha.
    if (surah == 1 &&
        first == 1 &&
        last == ayahCount &&
        reciter.id != 'abdul-basit') {
      final catalogue = (_data['catalogues'] as Map)[reciter.id] as Map;
      byFile['001001.mp3'] = {
        'file': '001001.mp3',
        'md5': catalogue['001001.mp3'] as String
      };
      display['001001.mp3'] = 1;
    }
    final files = byFile.keys.toList()..sort();
    final coverage = <String, List<int>>{};
    for (var ayah = 1; ayah <= ayahCount; ayah++) {
      for (final clip in audio(surah, ayah, reciter).clips) {
        (coverage[clip['file']!] ??= []).add(ayah);
      }
    }
    return AyahAudioPlan(reciter, [for (final file in files) byFile[file]!],
        context.where((a) => a < first || a > last).toList()..sort(),
        displayAyahs: [for (final file in files) display[file]!],
        clipAyahs: [for (final file in files) coverage[file] ?? const []]);
  }

  AyahAudioPlan audio(int surah, int ayah, WarshReciter reciter) {
    final native = reciter.id == 'abdul-basit' && surah != 26 && surah != 67;
    final mapping = _mapping(surah, ayah);
    final sources = native ? [ayah] : List<int>.from(mapping['kufi'] as List);
    final catalogue = (_data['catalogues'] as Map)[reciter.id] as Map;
    return AyahAudioPlan(
        reciter,
        [
          for (final source in sources)
            {
              'file': '${surah.toString().padLeft(3, '0')}'
                  '${source.toString().padLeft(3, '0')}.mp3',
              if (catalogue['${surah.toString().padLeft(3, '0')}'
                      '${source.toString().padLeft(3, '0')}.mp3']
                  case final String hash)
                'md5': hash,
            }
        ],
        native ? [] : List<int>.from(mapping['context'] as List));
  }
}
