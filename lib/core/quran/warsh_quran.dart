import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';

const warshQuranAssetPath = 'assets/quran/warsh/warsh_quran_v10.json';
const warshQuranPackId = 'warsh-nafi-kfgqpc-v10-full-quran';
const warshQuranSourceSha256 =
    'af16278fdd34c0ef2143dd8463d31c055fd01f1b45cc500a70321bd259269a40';

/// Returns the physical Mushaf page on which an ayah begins.
///
/// Four source ayahs span two pages and are labelled with a range such as
/// `85-86`. Grouping by that raw label creates an artificial one-ayah page.
/// The reader keeps each ayah atomic and places it on its starting page.
String canonicalWarshPageLabel(String sourceLabel) {
  final firstPage = sourceLabel.split('-').first.trim();
  final page = int.tryParse(firstPage);
  if (page == null || page < 1 || page > 604) {
    throw FormatException('Invalid Warsh page label: $sourceLabel');
  }
  return '$page';
}

class QuranWord {
  const QuranWord({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.position,
    required this.display,
    required this.normalized,
  });

  final String id;
  final int? surah;
  final int? ayah;
  final int position;
  final String display;
  final String normalized;

  /// The canonical form presented to the speech tracker.
  ///
  /// KFGQPC keeps Qur'anic connecting letters that conventional Arabic ASR
  /// omits: small waw (U+06E5) in إِنَّهُۥ / عَلَيْهِمُۥ and pronominal small
  /// yeh (U+06E6) in بِهِۦ. Remove only marker-and-position combinations that
  /// represent those connections. Lexical forms such as دَاوُۥدُ and يُحْيِۦ,
  /// and the real alif in إِنَّهَا, remain unchanged.
  String get recognitionNormalized {
    // U+06E5 is the Qur'anic small connecting waw. It appears after both the
    // singular pronoun (إِنَّهُۥ -> انهو) and plural mim
    // (عَلَيْهِمُۥ -> عليهمو), but conventional Arabic ASR omits it.
    if (display.contains('\u06E5') && normalized.endsWith('و')) {
      return normalized.substring(0, normalized.length - 1);
    }
    final hasPronominalSmallYeh = RegExp(
      r'ه[\u064B-\u065F]*\u06E6',
    ).hasMatch(display);
    if (hasPronominalSmallYeh && normalized.endsWith('هي')) {
      return normalized.substring(0, normalized.length - 1);
    }
    return _spokenFinalHamzaForm(display, normalized) ?? normalized;
  }

  // The Uthmani rasm writes some final hamzas on a waw followed by a silent
  // alif: جَزَٰٓؤُاْ, شُرَكَٰٓؤُاْ, نَبَؤُاْ, يَبْدَؤُاْ, اِ۪مْرُؤٌاْ. The normalized source
  // keeps both letters ("جزاوا"), while recitation and the speech model use
  // the spoken spelling (جزاء, نبأ, امرؤ). The hamza's seat in that spelling
  // follows the vowel before it: after damma it stays on a waw (امرؤ ->
  // امرو); after fatha or a long ā it becomes an alif or a hamza on the line
  // (نبأ -> نبا, جزاء -> جزا once normalization drops the hamza).
  static final _finalHamzaOnWaw = RegExp(
    '([\u064B-\u0653\u0670]*)\u0624[\u064B-\u065F]*'
    '\u0627\u0652[\u06D6-\u06ED\u200F]*\$',
  );

  static String? _spokenFinalHamzaForm(String display, String normalized) {
    final match = _finalHamzaOnWaw.firstMatch(display);
    if (match == null || !normalized.endsWith('وا')) return null;
    final stem = normalized.substring(0, normalized.length - 2);
    if (match.group(1)!.contains('ُ')) return '$stemو';
    return stem.endsWith('ا') ? stem : '$stemا';
  }

  factory QuranWord.fromJson(
    Map<String, dynamic> json, {
    int? surah,
    int? ayah,
  }) {
    return QuranWord(
      id: json['id'] as String,
      surah: surah,
      ayah: ayah,
      position: json['position'] as int,
      display: json['display'] as String,
      normalized: json['normalized'] as String,
    );
  }
}

class QuranAyah {
  const QuranAyah({
    required this.number,
    required this.juz,
    required this.page,
    required this.words,
  });

  final int number;
  final int juz;
  final String page;
  final List<QuranWord> words;

  factory QuranAyah.fromJson(Map<String, dynamic> json, {required int surah}) {
    final number = json['number'] as int;
    final words = (json['words'] as List<dynamic>)
        .map(
          (item) => QuranWord.fromJson(
            item as Map<String, dynamic>,
            surah: surah,
            ayah: number,
          ),
        )
        .toList(growable: false);
    if (words.isEmpty ||
        words.indexed.any((entry) => entry.$1 != entry.$2.position) ||
        words.any((word) => word.normalized.isEmpty)) {
      throw FormatException('Invalid words in Warsh ayah $number.');
    }
    return QuranAyah(
      number: number,
      juz: json['juz'] as int,
      page: json['page'] as String,
      words: words,
    );
  }
}

class QuranSurah {
  const QuranSurah({
    required this.number,
    required this.nameArabic,
    required this.nameEnglish,
    required this.ayahCount,
    required this.startJuz,
    required this.endJuz,
    required this.startPage,
    required this.endPage,
    required this.hasBasmala,
    required this.ayahs,
  });

  final int number;
  final String nameArabic;
  final String nameEnglish;
  final int ayahCount;
  final int startJuz;
  final int endJuz;
  final int startPage;
  final int endPage;
  final bool hasBasmala;
  final List<QuranAyah> ayahs;

  factory QuranSurah.fromJson(Map<String, dynamic> json) {
    final number = json['number'] as int;
    final ayahs = (json['ayahs'] as List<dynamic>)
        .map(
          (item) => QuranAyah.fromJson(
            item as Map<String, dynamic>,
            surah: number,
          ),
        )
        .toList(growable: false);
    final ayahCount = json['ayahCount'] as int;
    if (ayahs.length != ayahCount ||
        ayahs.indexed.any((entry) => entry.$1 + 1 != entry.$2.number)) {
      throw FormatException('Invalid ayah sequence in Warsh surah $number.');
    }
    return QuranSurah(
      number: number,
      nameArabic: json['nameArabic'] as String,
      nameEnglish: json['nameEnglish'] as String,
      ayahCount: ayahCount,
      startJuz: json['startJuz'] as int,
      endJuz: json['endJuz'] as int,
      startPage: json['startPage'] as int,
      endPage: json['endPage'] as int,
      hasBasmala: json['hasBasmala'] as bool,
      ayahs: ayahs,
    );
  }
}

class WarshQuranPack {
  const WarshQuranPack({
    required this.sourceStatus,
    required this.normalizationStatus,
    required this.basmalaWords,
    required this.surahs,
    required this.ayahCount,
    required this.wordCount,
  });

  final String sourceStatus;
  final String normalizationStatus;
  final List<QuranWord> basmalaWords;
  final List<QuranSurah> surahs;
  final int ayahCount;
  final int wordCount;

  static Future<WarshQuranPack>? _loaded;

  /// The pack is immutable, so it is parsed once per run and shared.
  static Future<WarshQuranPack> loadAsset() => _loaded ??= _load();

  static Future<WarshQuranPack> _load() async {
    try {
      final source = await rootBundle.loadString(warshQuranAssetPath);
      // Decoding 6.9 MB of JSON into 77k words froze the first screen for
      // seconds on phones; build the pack on a background isolate instead.
      return await compute(_parse, source);
    } catch (_) {
      _loaded = null; // let a later call retry
      rethrow;
    }
  }

  static WarshQuranPack _parse(String source) =>
      WarshQuranPack.fromJson(jsonDecode(source) as Map<String, dynamic>);

  factory WarshQuranPack.fromJson(Map<String, dynamic> json) {
    final source = json['source'] as Map<String, dynamic>;
    final counts = json['counts'] as Map<String, dynamic>;
    if (json['schemaVersion'] != 3 ||
        json['packId'] != warshQuranPackId ||
        source['datasetSha256'] != warshQuranSourceSha256 ||
        counts['surahs'] != 114 ||
        counts['ayahs'] != 6214) {
      throw const FormatException('Incompatible full Quran Warsh data pack.');
    }

    final bismillah = json['bismillah'] as Map<String, dynamic>;
    final basmalaWords = (bismillah['words'] as List<dynamic>)
        .map((item) => QuranWord.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    if (bismillah['numbered'] != false ||
        bismillah['sourceAyah'] != '27:30' ||
        bismillah['excludedBeforeSurah'] != 9 ||
        basmalaWords.length != 4) {
      throw const FormatException('Invalid Warsh basmala metadata.');
    }

    final surahs = (json['surahs'] as List<dynamic>)
        .map((item) => QuranSurah.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    if (surahs.length != 114 ||
        surahs.indexed.any((entry) => entry.$1 + 1 != entry.$2.number) ||
        surahs[8].hasBasmala ||
        surahs.indexed.any(
          (entry) => entry.$1 != 8 && !entry.$2.hasBasmala,
        )) {
      throw const FormatException('Invalid Warsh surah sequence.');
    }

    final actualAyahCount =
        surahs.fold<int>(0, (total, surah) => total + surah.ayahs.length);
    final actualWordCount = surahs.fold<int>(
      0,
      (total, surah) =>
          total +
          surah.ayahs.fold<int>(
            0,
            (surahTotal, ayah) => surahTotal + ayah.words.length,
          ),
    );
    if (actualAyahCount != counts['ayahs'] ||
        actualWordCount != counts['words']) {
      throw const FormatException('Warsh Quran data counts do not match.');
    }

    return WarshQuranPack(
      sourceStatus: json['sourceStatus'] as String,
      normalizationStatus: json['normalizationStatus'] as String,
      basmalaWords: basmalaWords,
      surahs: surahs,
      ayahCount: actualAyahCount,
      wordCount: actualWordCount,
    );
  }
}
