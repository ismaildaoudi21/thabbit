import '../quran/warsh_quran.dart';

/// Text-derived reading context for one Quran page.
///
/// This does not judge the reciter's makhraj, timing, or sound quality. It
/// identifies only rules supported by the pinned KFGQPC Warsh spelling and
/// marks, and supplies narrowly-scoped boundary information to the tracker.
enum TajwidRuleKind {
  izharHalqi,
  idghamWithGhunnah,
  idghamWithoutGhunnah,
  iqlab,
  ikhfaHaqiqi,
  izharMutlaq,
  ikhfaShafawi,
  idghamShafawi,
  izharShafawi,
  ghunnahMushaddadah,
  qalqalah,
  qalqalahOnStop,
  lamShamsiyyah,
  lamQamariyyah,
  maddTabii,
  maddMuttasil,
  maddMunfasil,
  maddBadalCandidate,
  mimAlJamSilah,
  haPronounSilah,
  noonBeforeHamzatWasl,
  naqlLamTarif,
}

enum TajwidBoundaryRule {
  izharHalqi,
  idghamWithGhunnah,
  idghamWithoutGhunnah,
  iqlab,
  ikhfaHaqiqi,
  ikhfaShafawi,
  idghamShafawi,
  izharShafawi,
  noonBeforeHamzatWasl,
}

class TajwidHint {
  const TajwidHint(this.kind, this.titleArabic, this.instructionArabic);

  final TajwidRuleKind kind;
  final String titleArabic;
  final String instructionArabic;

  String get compactArabic => '$titleArabic — $instructionArabic';
}

class TajwidPageAnalysis {
  TajwidPageAnalysis._(this._hintsByWord, this.boundaryRules);

  final List<List<TajwidHint>> _hintsByWord;
  final List<TajwidBoundaryRule?> boundaryRules;

  factory TajwidPageAnalysis.analyze(List<QuranWord> words) {
    final hints = List.generate(words.length, (_) => <TajwidHint>[]);
    final boundaries = List<TajwidBoundaryRule?>.filled(
      words.isEmpty ? 0 : words.length - 1,
      null,
    );

    void add(int wordIndex, TajwidHint hint, {bool includeNext = false}) {
      if (!hints[wordIndex].any((existing) => existing.kind == hint.kind)) {
        hints[wordIndex].add(hint);
      }
      if (includeNext && wordIndex + 1 < hints.length) {
        if (!hints[wordIndex + 1]
            .any((existing) => existing.kind == hint.kind)) {
          hints[wordIndex + 1].add(hint);
        }
      }
    }

    for (var wordIndex = 0; wordIndex < words.length; wordIndex++) {
      final word = words[wordIndex];
      final parsed = _units(word.display);
      final nextWord =
          wordIndex + 1 < words.length ? words[wordIndex + 1] : null;
      final nextFirst = nextWord == null ? null : _firstUnit(nextWord.display);

      for (var unitIndex = 0; unitIndex < parsed.length; unitIndex++) {
        final current = parsed[unitIndex];
        final following =
            unitIndex + 1 < parsed.length ? parsed[unitIndex + 1] : null;

        if ((current.base == _noon || current.base == _mim) &&
            current.marks.contains(_shadda)) {
          add(wordIndex, _hints[TajwidRuleKind.ghunnahMushaddadah]!);
        }

        if (current.base == _noon && _isSakin(current) && following != null) {
          if (following.base == _waw || following.base == _yeh) {
            add(wordIndex, _hints[TajwidRuleKind.izharMutlaq]!);
          } else {
            final rule = _classifyNoon(following.base, sameWord: true);
            if (rule != null) add(wordIndex, _hintForBoundary(rule));
          }
        }

        if (current.base == _mim && _isSakin(current) && following != null) {
          final rule = _classifyMim(following.base);
          add(wordIndex, _hintForBoundary(rule));
        }

        if (_qalqalahLetters.contains(current.base) &&
            current.marks.contains(_sukun)) {
          add(wordIndex, _hints[TajwidRuleKind.qalqalah]!);
        }

        if (_isMaddBadalPair(current, following)) {
          add(wordIndex, _hints[TajwidRuleKind.maddBadalCandidate]!);
        }

        if (_isMaddUnit(current, parsed, unitIndex)) {
          final laterHasHamza =
              parsed.skip(unitIndex + 1).any((unit) => _isHamzaUnit(unit));
          if (current.marks.contains(_maddMark) && laterHasHamza) {
            add(wordIndex, _hints[TajwidRuleKind.maddMuttasil]!);
          } else if (current.marks.contains(_maddMark) &&
              unitIndex == parsed.length - 1 &&
              nextFirst != null &&
              _isHamzaUnit(nextFirst)) {
            add(wordIndex, _hints[TajwidRuleKind.maddMunfasil]!,
                includeNext: true);
          } else if (!current.marks.contains(_maddMark)) {
            add(wordIndex, _hints[TajwidRuleKind.maddTabii]!);
          }
        }
      }

      final article = _articleLetter(word.normalized);
      if (article != null) {
        add(
          wordIndex,
          _hints[_solarLetters.contains(article)
              ? TajwidRuleKind.lamShamsiyyah
              : TajwidRuleKind.lamQamariyyah]!,
        );
      }

      if (_isLamTarifNaql(word)) {
        add(wordIndex, _hints[TajwidRuleKind.naqlLamTarif]!);
      }

      if (parsed.isNotEmpty &&
          nextWord != null &&
          nextFirst != null &&
          wordIndex < boundaries.length) {
        final finalUnit = parsed.last;
        final hasTanwin = finalUnit.marks.any(_tanwin.contains);
        TajwidBoundaryRule? boundary;
        if ((finalUnit.base == _noon && _isSakin(finalUnit)) || hasTanwin) {
          boundary = _hasWaslSign(nextFirst)
              ? TajwidBoundaryRule.noonBeforeHamzatWasl
              : _classifyNoon(nextFirst.base, sameWord: false);
        } else if (finalUnit.base == _mim && _isSakin(finalUnit)) {
          boundary = _classifyMim(nextFirst.base);
        }
        if (boundary != null) {
          boundaries[wordIndex] = boundary;
          add(wordIndex, _hintForBoundary(boundary), includeNext: true);
        }

        if (word.normalized.endsWith('مو') && _isHamzaUnit(nextFirst)) {
          add(wordIndex, _hints[TajwidRuleKind.mimAlJamSilah]!,
              includeNext: true);
        } else if (word.normalized.endsWith('هو') && _isHamzaUnit(nextFirst)) {
          add(wordIndex, _hints[TajwidRuleKind.haPronounSilah]!,
              includeNext: true);
        }
      }

      final nextStartsAnotherAyah = nextWord == null ||
          nextWord.surah != word.surah ||
          nextWord.ayah != word.ayah;
      if (nextStartsAnotherAyah &&
          parsed.isNotEmpty &&
          _qalqalahLetters.contains(parsed.last.base)) {
        add(wordIndex, _hints[TajwidRuleKind.qalqalahOnStop]!);
      }
    }

    return TajwidPageAnalysis._(
      [for (final wordHints in hints) List.unmodifiable(wordHints)],
      List.unmodifiable(boundaries),
    );
  }

  List<TajwidHint> hintsForWord(int index) =>
      index < 0 || index >= _hintsByWord.length
          ? const []
          : _hintsByWord[index];

  TajwidHint? primaryHintForWord(int index) {
    final hints = hintsForWord(index);
    if (hints.isEmpty) return null;
    for (final kind in _displayPriority) {
      for (final hint in hints) {
        if (hint.kind == kind) return hint;
      }
    }
    return hints.first;
  }
}

const _displayPriority = <TajwidRuleKind>[
  TajwidRuleKind.iqlab,
  TajwidRuleKind.idghamWithGhunnah,
  TajwidRuleKind.idghamWithoutGhunnah,
  TajwidRuleKind.ikhfaHaqiqi,
  TajwidRuleKind.izharHalqi,
  TajwidRuleKind.ikhfaShafawi,
  TajwidRuleKind.idghamShafawi,
  TajwidRuleKind.izharShafawi,
  TajwidRuleKind.noonBeforeHamzatWasl,
  TajwidRuleKind.naqlLamTarif,
  TajwidRuleKind.ghunnahMushaddadah,
  TajwidRuleKind.maddMuttasil,
  TajwidRuleKind.maddMunfasil,
  TajwidRuleKind.maddBadalCandidate,
  TajwidRuleKind.qalqalah,
  TajwidRuleKind.qalqalahOnStop,
  TajwidRuleKind.lamShamsiyyah,
  TajwidRuleKind.lamQamariyyah,
  TajwidRuleKind.maddTabii,
  TajwidRuleKind.izharMutlaq,
  TajwidRuleKind.mimAlJamSilah,
  TajwidRuleKind.haPronounSilah,
];

const _hints = <TajwidRuleKind, TajwidHint>{
  TajwidRuleKind.izharHalqi:
      TajwidHint(TajwidRuleKind.izharHalqi, 'إظهار حلقي', 'أظهر النون بوضوح'),
  TajwidRuleKind.idghamWithGhunnah: TajwidHint(
    TajwidRuleKind.idghamWithGhunnah,
    'إدغام بغنة',
    'أدغم النون في الحرف التالي مع الغنة',
  ),
  TajwidRuleKind.idghamWithoutGhunnah: TajwidHint(
    TajwidRuleKind.idghamWithoutGhunnah,
    'إدغام بلا غنة',
    'أدغم النون في اللام أو الراء',
  ),
  TajwidRuleKind.iqlab: TajwidHint(
      TajwidRuleKind.iqlab, 'إقلاب', 'اقلب النون ميماً مخفاة مع الغنة'),
  TajwidRuleKind.ikhfaHaqiqi: TajwidHint(
      TajwidRuleKind.ikhfaHaqiqi, 'إخفاء حقيقي', 'أخف النون مع الغنة'),
  TajwidRuleKind.izharMutlaq: TajwidHint(
      TajwidRuleKind.izharMutlaq, 'إظهار مطلق', 'أظهر النون داخل الكلمة'),
  TajwidRuleKind.ikhfaShafawi: TajwidHint(TajwidRuleKind.ikhfaShafawi,
      'إخفاء شفوي', 'أخف الميم قبل الباء مع الغنة'),
  TajwidRuleKind.idghamShafawi: TajwidHint(TajwidRuleKind.idghamShafawi,
      'إدغام شفوي', 'أدغم الميم في الميم مع الغنة'),
  TajwidRuleKind.izharShafawi: TajwidHint(
      TajwidRuleKind.izharShafawi, 'إظهار شفوي', 'أظهر الميم الساكنة'),
  TajwidRuleKind.ghunnahMushaddadah: TajwidHint(
      TajwidRuleKind.ghunnahMushaddadah, 'غنة مشددة', 'أتم غنة النون أو الميم'),
  TajwidRuleKind.qalqalah: TajwidHint(
      TajwidRuleKind.qalqalah, 'قلقلة', 'اقلقِل الحرف الساكن دون إضافة حركة'),
  TajwidRuleKind.qalqalahOnStop: TajwidHint(
      TajwidRuleKind.qalqalahOnStop, 'قلقلة عند الوقف', 'تظهر القلقلة إن وقفت'),
  TajwidRuleKind.lamShamsiyyah:
      TajwidHint(TajwidRuleKind.lamShamsiyyah, 'لام شمسية', 'أدغم لام التعريف'),
  TajwidRuleKind.lamQamariyyah:
      TajwidHint(TajwidRuleKind.lamQamariyyah, 'لام قمرية', 'أظهر لام التعريف'),
  TajwidRuleKind.maddTabii:
      TajwidHint(TajwidRuleKind.maddTabii, 'مد طبيعي', 'يمد حركتين'),
  TajwidRuleKind.maddMuttasil: TajwidHint(
      TajwidRuleKind.maddMuttasil, 'مد متصل', 'المدة حسب طريق ورش المعتمد'),
  TajwidRuleKind.maddMunfasil: TajwidHint(
      TajwidRuleKind.maddMunfasil, 'مد منفصل', 'المدة حسب طريق ورش المعتمد'),
  TajwidRuleKind.maddBadalCandidate: TajwidHint(
      TajwidRuleKind.maddBadalCandidate, 'مد بدل', 'وجه المد مرتبط بطريق ورش'),
  TajwidRuleKind.mimAlJamSilah: TajwidHint(TajwidRuleKind.mimAlJamSilah,
      'صلة ميم الجمع', 'صل الميم بواو قبل همزة القطع'),
  TajwidRuleKind.haPronounSilah: TajwidHint(
      TajwidRuleKind.haPronounSilah, 'صلة هاء الضمير', 'راع صلة هاء الضمير'),
  TajwidRuleKind.noonBeforeHamzatWasl: TajwidHint(
    TajwidRuleKind.noonBeforeHamzatWasl,
    'التقاء مع همزة الوصل',
    'راع حركة الوصل ولا تحقق الهمزة',
  ),
  TajwidRuleKind.naqlLamTarif: TajwidHint(TajwidRuleKind.naqlLamTarif,
      'نقل ورش', 'انقل حركة الهمزة إلى اللام وصلاً'),
};

TajwidHint _hintForBoundary(TajwidBoundaryRule rule) => switch (rule) {
      TajwidBoundaryRule.izharHalqi => _hints[TajwidRuleKind.izharHalqi]!,
      TajwidBoundaryRule.idghamWithGhunnah =>
        _hints[TajwidRuleKind.idghamWithGhunnah]!,
      TajwidBoundaryRule.idghamWithoutGhunnah =>
        _hints[TajwidRuleKind.idghamWithoutGhunnah]!,
      TajwidBoundaryRule.iqlab => _hints[TajwidRuleKind.iqlab]!,
      TajwidBoundaryRule.ikhfaHaqiqi => _hints[TajwidRuleKind.ikhfaHaqiqi]!,
      TajwidBoundaryRule.ikhfaShafawi => _hints[TajwidRuleKind.ikhfaShafawi]!,
      TajwidBoundaryRule.idghamShafawi => _hints[TajwidRuleKind.idghamShafawi]!,
      TajwidBoundaryRule.izharShafawi => _hints[TajwidRuleKind.izharShafawi]!,
      TajwidBoundaryRule.noonBeforeHamzatWasl =>
        _hints[TajwidRuleKind.noonBeforeHamzatWasl]!,
    };

TajwidBoundaryRule? _classifyNoon(int nextBase, {required bool sameWord}) {
  if (sameWord && (nextBase == _waw || nextBase == _yeh)) {
    return null;
  }
  if (_throatLetters.contains(nextBase) || nextBase == _alef) {
    return TajwidBoundaryRule.izharHalqi;
  }
  if (_idghamGhunnahLetters.contains(nextBase)) {
    return TajwidBoundaryRule.idghamWithGhunnah;
  }
  if (nextBase == _lam || nextBase == _ra) {
    return TajwidBoundaryRule.idghamWithoutGhunnah;
  }
  if (nextBase == _ba) return TajwidBoundaryRule.iqlab;
  if (_ikhfaLetters.contains(nextBase)) return TajwidBoundaryRule.ikhfaHaqiqi;
  return null;
}

TajwidBoundaryRule _classifyMim(int nextBase) => nextBase == _ba
    ? TajwidBoundaryRule.ikhfaShafawi
    : nextBase == _mim
        ? TajwidBoundaryRule.idghamShafawi
        : TajwidBoundaryRule.izharShafawi;

class _Unit {
  _Unit(this.base, [Set<int>? marks]) : marks = marks ?? <int>{};

  final int base;
  final Set<int> marks;
}

List<_Unit> _units(String value) {
  final result = <_Unit>[];
  for (final rune in value.runes) {
    if (_isCombiningMark(rune)) {
      if (result.isNotEmpty) result.last.marks.add(rune);
    } else if (_isArabicLetter(rune)) {
      result.add(_Unit(rune));
    }
  }
  return [
    for (final unit in result)
      if (unit.base != _tatweel)
        unit
      else if (unit.marks.any(_hamzaMarks.contains))
        _Unit(_hamza, unit.marks),
  ];
}

_Unit? _firstUnit(String display) {
  final parsed = _units(display);
  return parsed.isEmpty ? null : parsed.first;
}

bool _isArabicLetter(int rune) =>
    (rune >= 0x0621 && rune <= 0x064A) || (rune >= 0x066E && rune <= 0x06D3);

bool _isCombiningMark(int rune) =>
    (rune >= 0x064B && rune <= 0x065F) ||
    rune == 0x0670 ||
    (rune >= 0x06D6 && rune <= 0x06ED);

bool _isSakin(_Unit unit) {
  if (unit.marks.contains(_sukun)) return true;
  return unit.marks.difference(_nonVowelAnnotations).isEmpty;
}

bool _hasWaslSign(_Unit unit) =>
    unit.base == _alef && unit.marks.any(_waslSigns.contains);

bool _isHamzaUnit(_Unit unit) =>
    _hamzaBases.contains(unit.base) ||
    (unit.base == _alef && !_hasWaslSign(unit));

bool _isMaddBadalPair(_Unit current, _Unit? following) {
  if (following == null || !_isHamzaUnit(current)) return false;
  if (following.marks.any(_shortVowels.contains) ||
      following.marks.any(_tanwin.contains) ||
      following.marks.contains(_shadda)) {
    return false;
  }
  return (current.marks.contains(_fatha) &&
          (following.base == _alef || following.base == _alefMaksura)) ||
      (current.marks.contains(_damma) && following.base == _waw) ||
      (current.marks.contains(_kasra) &&
          (following.base == _yeh || following.base == _yehBarree));
}

bool _isMaddUnit(_Unit current, List<_Unit> parsed, int index) {
  if (!_maddLetters.contains(current.base) || index == 0) return false;
  final previous = parsed[index - 1];
  if (current.marks.any(_shortVowels.contains) ||
      current.marks.contains(_shadda)) {
    return false;
  }
  return (current.base == _alef && previous.marks.contains(_fatha)) ||
      (current.base == _alefMaksura && previous.marks.contains(_fatha)) ||
      (current.base == _waw && previous.marks.contains(_damma)) ||
      ((current.base == _yeh || current.base == _yehBarree) &&
          previous.marks.contains(_kasra));
}

int? _articleLetter(String normalized) {
  final runes = normalized.runes.toList(growable: false);
  if (runes.length > 2 && runes[0] == _alef && runes[1] == _lam) {
    return runes[2];
  }
  if (runes.length > 3 &&
      const {_waw, _fa, _ba, _kaf}.contains(runes[0]) &&
      runes[1] == _alef &&
      runes[2] == _lam) {
    return runes[3];
  }
  if (runes.length > 2 && runes[0] == _lam && runes[1] == _lam) {
    return runes[2];
  }
  return null;
}

bool _isLamTarifNaql(QuranWord word) {
  if (word.normalized == 'الا') return false;
  final bases =
      String.fromCharCodes(_units(word.display).map((unit) => unit.base));
  return RegExp(r'^(?:[وف]?(?:ب|ك)?ال|[وف]?لل)ا').hasMatch(bases);
}

const _sukun = 0x0652;
const _shadda = 0x0651;
const _fatha = 0x064E;
const _damma = 0x064F;
const _kasra = 0x0650;
const _maddMark = 0x0653;
const _alef = 0x0627;
const _alefMaksura = 0x0649;
const _hamza = 0x0621;
const _ba = 0x0628;
const _fa = 0x0641;
const _kaf = 0x0643;
const _lam = 0x0644;
const _mim = 0x0645;
const _noon = 0x0646;
const _waw = 0x0648;
const _yeh = 0x064A;
const _ra = 0x0631;
const _tatweel = 0x0640;
const _yehBarree = 0x06D2;

const _tanwin = {0x064B, 0x064C, 0x064D, 0x0656, 0x0657, 0x065E};
const _shortVowels = {_fatha, _damma, _kasra};
const _waslSigns = {0x06DF, 0x06EA, 0x06EC};
const _hamzaMarks = {0x0654, 0x0655};
const _nonVowelAnnotations = {0x06D6, 0x06E2};
const _hamzaBases = {0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626};
const _maddLetters = {_alef, _alefMaksura, _waw, _yeh, _yehBarree};
const _throatLetters = {0x0621, 0x0647, 0x0639, 0x062D, 0x063A, 0x062E};
const _idghamGhunnahLetters = {_yeh, _noon, _mim, _waw};
const _ikhfaLetters = {
  0x062A,
  0x062B,
  0x062C,
  0x062F,
  0x0630,
  0x0632,
  0x0633,
  0x0634,
  0x0635,
  0x0636,
  0x0637,
  0x0638,
  _fa,
  0x0642,
  _kaf,
};
const _qalqalahLetters = {0x0642, 0x0637, _ba, 0x062C, 0x062F};
const _solarLetters = {
  0x062A,
  0x062B,
  0x062F,
  0x0630,
  _ra,
  0x0632,
  0x0633,
  0x0634,
  0x0635,
  0x0636,
  0x0637,
  0x0638,
  _lam,
  _noon,
};
