import 'dart:math' as math;

import 'tajwid_context.dart';

class RecitationTrackingUpdate {
  RecitationTrackingUpdate({
    required Set<int> acceptedWordIndices,
    required Set<int> errorWordIndices,
    required this.activeWordIndex,
    required this.relocated,
    this.reachedPageEnd = false,
  })  : acceptedWordIndices = Set.unmodifiable(acceptedWordIndices),
        errorWordIndices = Set.unmodifiable(errorWordIndices);

  final Set<int> acceptedWordIndices;
  final Set<int> errorWordIndices;
  final int? activeWordIndex;
  final bool relocated;

  /// The ending was heard in this update, independently of saved coverage.
  final bool reachedPageEnd;

  int get acceptedWordCount => acceptedWordIndices.length;
  bool get hasPossibleMistake => errorWordIndices.isNotEmpty;
}

/// Locates rolling ASR text anywhere on a known Quran page.
///
/// Accepted words are stored as a set rather than one monotonic prefix. This
/// lets a reciter begin anywhere, return to a previous ayah, and fill gaps
/// without losing already accepted evidence. Once a credible mismatch is
/// observed, however, new words after that position remain blocked until the
/// reciter corrects it. Regular revision can explicitly allow recognition of
/// the ending for page navigation; any skipped gap remains unaccepted.
class RecitationProgressTracker {
  RecitationProgressTracker(
    Iterable<String> referenceWords, {
    Iterable<TajwidBoundaryRule?>? boundaryRules,
    Iterable<int> initiallyAcceptedWordIndices = const <int>[],
    this.minimumSimilarity = 0.68,
    this.minimumWordSimilarity = 0.72,
    this.maximumEvidenceWords = 10,
    this.errorConfirmations = 5,
    int? startWordIndex,
  })  : _reference =
            referenceWords.map(normalizeArabic).toList(growable: false),
        _boundaryRules =
            List.unmodifiable(boundaryRules ?? const <TajwidBoundaryRule?>[]),
        _accepted = initiallyAcceptedWordIndices.toSet() {
    if (startWordIndex != null) {
      if (startWordIndex < 0 || startWordIndex >= _reference.length) {
        throw RangeError.index(startWordIndex, _reference, 'startWordIndex');
      }
      _startWordIndex = startWordIndex;
      _activeWordIndex = startWordIndex;
    }
    if (_boundaryRules.isNotEmpty &&
        _boundaryRules.length != math.max(0, _reference.length - 1)) {
      throw ArgumentError.value(
        _boundaryRules.length,
        'boundaryRules',
        'Must contain exactly one entry between each reference word.',
      );
    }
    _accepted.removeWhere(
      (index) => index < 0 || index >= _reference.length,
    );
    if (_accepted.isNotEmpty && startWordIndex == null) {
      _activeWordIndex = Iterable<int>.generate(_reference.length).firstWhere(
        (index) => !_accepted.contains(index),
        orElse: () => -1,
      );
      if (_activeWordIndex == -1) _activeWordIndex = null;
    }
  }

  final List<String> _reference;
  final List<TajwidBoundaryRule?> _boundaryRules;
  final double minimumSimilarity;
  final double minimumWordSimilarity;
  final int maximumEvidenceWords;
  final int errorConfirmations;

  final Set<int> _accepted;
  final Set<int> _errors = <int>{};
  final Map<int, int> _errorEvidence = <int, int>{};
  int? _activeWordIndex;
  int? _blockingWordIndex;
  int? _startWordIndex;
  bool _reachedPageEnd = false;

  Set<int> get acceptedWordIndices => Set.unmodifiable(_accepted);
  Set<int> get errorWordIndices => Set.unmodifiable(_errors);
  int? get activeWordIndex => _activeWordIndex;

  /// Legacy prefix-style value retained for simple callers and tests.
  int get completedWords =>
      _accepted.isEmpty ? 0 : _accepted.reduce(math.max) + 1;

  int accept(String transcript) {
    track(transcript);
    return completedWords;
  }

  RecitationTrackingUpdate track(String transcript,
      {bool allowPageEndRelocation = false}) {
    _reachedPageEnd = false;
    final recognized = _recognizedWords(transcript);
    final update = _trackRecognized(recognized);
    // Regular revision can leave a page at its ending, even if an earlier
    // word was skipped or missed by ASR. Keep ordinary cursor/mistake tracking
    // first so this fallback does not discard evidence from a fluent run.
    if (allowPageEndRelocation &&
        !_reachedPageEnd &&
        _acceptPageEnding(recognized)) {
      return _snapshot(true);
    }
    return update;
  }

  bool _acceptPageEnding(List<String> recognized) {
    const minimumContext = 3;
    if (_reference.length < minimumContext) return false;
    final maximumLength = math.min(
        maximumEvidenceWords, math.min(_reference.length, recognized.length));
    for (var length = maximumLength; length >= minimumContext; length--) {
      final start = _reference.length - length;
      bool matches(List<String> words, int offset) {
        for (var i = 0; i < length; i++) {
          if (words[offset + i] != _reference[start + i]) return false;
        }
        return true;
      }

      // A phrase also found earlier on this page cannot locate its ending.
      if (Iterable<int>.generate(start)
          .any((offset) => matches(_reference, offset))) {
        continue;
      }
      for (var offset = 0; offset + length <= recognized.length; offset++) {
        if (!matches(recognized, offset)) continue;
        for (var index = math.max(start, _startWordIndex ?? 0);
            index < _reference.length;
            index++) {
          _acceptIndex(index);
        }
        _activeWordIndex = _reference.length - 1;
        return true;
      }
    }
    return false;
  }

  RecitationTrackingUpdate _trackRecognized(List<String> recognized) {
    if (_reference.isEmpty || recognized.isEmpty) return _snapshot(false);

    final warshMalik = _reference.indexOf('ملك');
    if (warshMalik >= (_startWordIndex ?? 0) && recognized.contains('مالك')) {
      _observePotentialErrors({warshMalik});
      _activeWordIndex = warshMalik;
      return _snapshot(false);
    }

    // Saved page progress restores the cursor at the first unrevised word.
    // Accept a clearly recognized active word immediately, even when it is the
    // only word in the transcript. Longer anchored runs are still preferred
    // when available because they disambiguate repeated words on the page.
    if (recognized.length == 1 &&
        _acceptAnchoredSingleWord(recognized.single)) {
      return _snapshot(false);
    }

    if (_acceptDirectRunFromActiveWord(recognized)) {
      return _snapshot(false);
    }

    final candidates = <_TrackingCandidate>[];
    final similarityCache = <(String, String), double>{};
    for (var referenceStart = 0;
        referenceStart < _reference.length;
        referenceStart++) {
      if (_startWordIndex != null && referenceStart < _startWordIndex!) {
        continue;
      }
      final blocked = _blockingWordIndex;
      if (blocked != null && referenceStart > blocked) continue;
      final active = _activeWordIndex;
      if (_startWordIndex != null &&
          active != null &&
          referenceStart < active - recognized.length - maximumEvidenceWords) {
        continue;
      }
      // The first phrase may establish an anchor anywhere on the page. Once
      // anchored, a later phrase may not jump over the active word. Earlier
      // phrases remain eligible so a reciter can highlight a previous ayah.
      if (active != null && referenceStart > active) continue;
      for (var recognizedStart = 0;
          recognizedStart < recognized.length;
          recognizedStart++) {
        final maximumLength = math.min(
          maximumEvidenceWords,
          math.min(
            _reference.length - referenceStart,
            recognized.length - recognizedStart,
          ),
        );
        for (var length = 1; length <= maximumLength; length++) {
          final expected = _reference.sublist(
            referenceStart,
            referenceStart + length,
          );
          final actual = recognized.sublist(
            recognizedStart,
            recognizedStart + length,
          );
          if (expected.contains('ملك') && actual.contains('مالك')) continue;

          final connectedHafsNaqlOffsets = <int>{
            for (var offset = 1; offset < length; offset++)
              if (_isRejectedHafsNaqlSurface(
                    expected[offset],
                    actual[offset],
                  ) &&
                  _hasDirectWordEvidence(
                    expected[offset - 1],
                    actual[offset - 1],
                    minimumWordSimilarity,
                  ))
                offset,
          };
          final similarities = <double>[
            for (var offset = 0; offset < length; offset++)
              connectedHafsNaqlOffsets.contains(offset)
                  ? 0
                  : similarityCache.putIfAbsent(
                      (expected[offset], actual[offset]),
                      () => _wordSimilarity(expected[offset], actual[offset]),
                    ),
          ];
          final evidenceThreshold = length == 1
              ? math.max(minimumWordSimilarity, .84)
              : minimumWordSimilarity;
          final acceptedOffsets = <int>{
            for (var offset = 0; offset < length; offset++)
              if (!connectedHafsNaqlOffsets.contains(offset) &&
                  _hasDirectWordEvidence(
                    expected[offset],
                    actual[offset],
                    evidenceThreshold,
                  ))
                offset,
          };
          final mismatchCount = length - acceptedOffsets.length;
          final minimumEvidence = length == 1 ? 1 : 2;
          if (mismatchCount > 1 || acceptedOffsets.length < minimumEvidence) {
            continue;
          }

          final expectedPhrase = expected.join(' ');
          final actualPhrase = actual.join(' ');
          final phraseSimilarity = math.max(
            _stringSimilarity(expectedPhrase, actualPhrase),
            similarities.reduce((left, right) => left + right) / length,
          );
          if (phraseSimilarity < minimumSimilarity) continue;

          var continuityBonus = 0.0;
          final active = _activeWordIndex;
          if (active != null) {
            final distance = (referenceStart - active).abs();
            if (referenceStart <= active + 2 &&
                referenceStart + length >= active - 5) {
              continuityBonus = .08;
            } else if (distance <= 10) {
              continuityBonus = .03;
            }
          }
          final score = phraseSimilarity +
              acceptedOffsets.length / length * .35 +
              math.min(length, 6) * .04 +
              continuityBonus;
          candidates.add(
            _TrackingCandidate(
              referenceStart: referenceStart,
              recognizedStart: recognizedStart,
              length: length,
              score: score,
              similarities: similarities,
              acceptedOffsets: acceptedOffsets,
            ),
          );
        }
      }
    }

    if (candidates.isEmpty) {
      _observePotentialErrors(const {});
      return _snapshot(false);
    }
    candidates.sort((left, right) => right.compareTo(left));
    final best = candidates.first;
    final activeBefore = _activeWordIndex;
    final alignedRecognizedEnd =
        best.referenceStart + (recognized.length - best.recognizedStart);
    final historicalEvidence = activeBefore != null &&
        best.referenceStart + best.length <= activeBefore &&
        alignedRecognizedEnd <= activeBefore;
    if (historicalEvidence) {
      for (var offset = 0; offset < best.length; offset++) {
        if (best.acceptedOffsets.contains(offset)) {
          _acceptIndex(best.referenceStart + offset);
        }
      }
      _observePotentialErrors(const {});
      // Highlight earlier recitation without moving the live cursor backward.
      _activeWordIndex = activeBefore;
      return _snapshot(false);
    }
    final mismatch = _findCredibleMismatch(best, recognized);
    if (mismatch != null &&
        (_blockingWordIndex == null ||
            _blockingWordIndex == mismatch.referenceIndex)) {
      for (final index in mismatch.matchedReferenceIndices) {
        _acceptIndex(index);
      }
      _observePotentialErrors({mismatch.referenceIndex});
      if (_errors.contains(mismatch.referenceIndex)) {
        _setBlockingWord(mismatch.referenceIndex);
      }
      _activeWordIndex = mismatch.referenceIndex;
      return _snapshot(false);
    }

    final runnerUp = candidates.cast<_TrackingCandidate?>().skip(1).firstWhere(
          (candidate) =>
              candidate != null &&
              candidate.recognizedStart == best.recognizedStart &&
              candidate.length == best.length &&
              (candidate.referenceStart - best.referenceStart).abs() >
                  (best.length == 1 ? 0 : 1),
          orElse: () => null,
        );
    final farFromCurrent =
        activeBefore == null || (best.referenceStart - activeBefore).abs() > 10;
    if (runnerUp != null &&
        farFromCurrent &&
        (best.score - runnerUp.score).abs() < .025) {
      // A short phrase can occur more than once on a page. Wait for more
      // context instead of jumping to an arbitrary occurrence.
      return _snapshot(false);
    }

    final firstMismatchOffset = Iterable<int>.generate(best.length).firstWhere(
      (offset) => !best.acceptedOffsets.contains(offset),
      orElse: () => best.length,
    );
    final observedErrors = <int>{};
    for (var offset = 0; offset < firstMismatchOffset; offset++) {
      final index = best.referenceStart + offset;
      _acceptIndex(index);
    }

    if (firstMismatchOffset == best.length) {
      for (var offset = 0; offset < best.length; offset++) {
        _acceptIndex(best.referenceStart + offset);
      }
    } else {
      final mismatchIndex = best.referenceStart + firstMismatchOffset;
      final hasWindowContext = firstMismatchOffset >= 2;
      final hasAcceptedContext = mismatchIndex >= 2 &&
          _accepted.contains(mismatchIndex - 1) &&
          _accepted.contains(mismatchIndex - 2);
      final confirmsExistingBlock = _blockingWordIndex == mismatchIndex;
      if (hasWindowContext || hasAcceptedContext || confirmsExistingBlock) {
        if (_blockingWordIndex == null || confirmsExistingBlock) {
          observedErrors.add(mismatchIndex);
        }
      }
    }
    _observePotentialErrors(observedErrors);
    for (final index in observedErrors) {
      if (_errors.contains(index)) _setBlockingWord(index);
    }

    final firstMismatch =
        observedErrors.isEmpty ? null : observedErrors.reduce(math.min);
    _activeWordIndex = firstMismatch ??
        _nextUnacceptedFrom(
          activeBefore ?? best.referenceStart,
        );
    final relocated = activeBefore == null && best.referenceStart > 0;
    return _snapshot(relocated);
  }

  int _nextUnacceptedFrom(int start) {
    for (var index = start; index < _reference.length; index++) {
      if (!_accepted.contains(index)) return index;
    }
    return _reference.length - 1;
  }

  bool _acceptAnchoredSingleWord(String recognized) {
    final active = _activeWordIndex;
    if (active == null) return false;
    if (_hasDirectWordEvidence(
      _reference[active],
      recognized,
      math.max(minimumWordSimilarity, .84),
    )) {
      _acceptIndex(active);
      _observePotentialErrors(const {});
      _activeWordIndex = _nextUnacceptedFrom(active);
      return true;
    }
    // Never accept a nearby later word while the active word is unresolved.
    // The previous fallback searched active + 1/+2 and could leave isolated
    // hidden holes inside an otherwise highlighted passage.
    return false;
  }

  bool _acceptDirectRunFromActiveWord(List<String> recognized) {
    final active = _activeWordIndex;
    if (active == null || recognized.length < 2) return false;

    for (var recognizedStart = 0;
        recognizedStart < recognized.length;
        recognizedStart++) {
      var referenceIndex = active;
      var recognizedIndex = recognizedStart;
      final matched = <int>[];
      while (referenceIndex < _reference.length &&
          recognizedIndex < recognized.length &&
          _hasDirectWordEvidence(
            _reference[referenceIndex],
            recognized[recognizedIndex],
            minimumWordSimilarity,
          )) {
        matched.add(referenceIndex);
        referenceIndex++;
        recognizedIndex++;
      }
      // A rolling window often ends with just the NEW active word. Accept it
      // when the preceding two reference words provide exact local context.
      // This avoids waiting for the next word, without accepting an isolated
      // repeated token from a different ayah.
      final hasPriorContext = matched.length == 1 &&
          active >= 2 &&
          recognizedStart >= 2 &&
          recognized[recognizedStart - 2] == _reference[active - 2] &&
          recognized[recognizedStart - 1] == _reference[active - 1];
      if (matched.length < 2 && !hasPriorContext) continue;

      for (final index in matched) {
        _acceptIndex(index);
      }
      _observePotentialErrors(const {});
      _activeWordIndex = _nextUnacceptedFrom(active);
      return true;
    }
    return false;
  }

  _MismatchEvidence? _findCredibleMismatch(
    _TrackingCandidate anchor,
    List<String> recognized,
  ) {
    final referenceOffset = anchor.referenceStart - anchor.recognizedStart;
    final matched = <int>[];
    var consecutiveMatches = 0;
    for (var recognizedIndex = 0;
        recognizedIndex < recognized.length;
        recognizedIndex++) {
      final referenceIndex = recognizedIndex + referenceOffset;
      if (referenceIndex < 0 || referenceIndex >= _reference.length) {
        consecutiveMatches = 0;
        continue;
      }
      final connectedHafsNaql = consecutiveMatches > 0 &&
          _isRejectedHafsNaqlSurface(
            _reference[referenceIndex],
            recognized[recognizedIndex],
          );
      if (!connectedHafsNaql &&
          _hasDirectWordEvidence(
            _reference[referenceIndex],
            recognized[recognizedIndex],
            minimumWordSimilarity,
          )) {
        matched.add(referenceIndex);
        consecutiveMatches++;
        continue;
      }
      if (consecutiveMatches >= 2 && !_accepted.contains(referenceIndex)) {
        return _MismatchEvidence(
          referenceIndex: referenceIndex,
          matchedReferenceIndices: matched,
        );
      }
      // Evidence after this mismatch must not be accepted: doing so would
      // highlight later words while leaving the current word hidden.
      break;
    }
    return null;
  }

  List<String> _recognizedWords(String transcript) {
    final words = normalizeArabic(transcript)
        .split(' ')
        .where((word) => word.isNotEmpty)
        .toList(growable: true);
    if (words.isEmpty) return const [];

    // CTC can occasionally remove the space between two otherwise correct
    // words (for example "يا مريم" becomes "يامريم"). Split only when the
    // joined token has one unambiguous decomposition on this Quran page.
    final adjacentPairs = <String, List<String>?>{};
    for (var index = 0; index + 1 < _reference.length; index++) {
      final pair = [_reference[index], _reference[index + 1]];
      final joined = pair.join();
      final existing = adjacentPairs[joined];
      if (!adjacentPairs.containsKey(joined)) {
        adjacentPairs[joined] = pair;
      } else if (existing != null &&
          (existing[0] != pair[0] || existing[1] != pair[1])) {
        // More than one split produces this joined token. Keep it ambiguous
        // even if a third occurrence is encountered later on the page.
        adjacentPairs[joined] = null;
      }
    }

    // Observed CTC output for Al-Baqarah 2:141 in the bundled Warsh numbering
    // can both join the boundary and
    // omit the weak middle sound: `ما ولياهم` -> `ماولهم`. Register these
    // aliases only when their exact Quran pair exists unambiguously on the
    // current page. This prevents the shorter form from becoming a global
    // synonym for unrelated occurrences of `ولهم`.
    const knownJoinedModelForms = <String, Set<String>>{
      'ماولياهم': {'ماولاهم', 'ماوليهم', 'ماولهم'},
    };
    for (final entry in knownJoinedModelForms.entries) {
      final expectedPair = adjacentPairs[entry.key];
      if (expectedPair == null) continue;
      for (final observed in entry.value) {
        final existing = adjacentPairs[observed];
        if (!adjacentPairs.containsKey(observed)) {
          adjacentPairs[observed] = expectedPair;
        } else if (existing != null &&
            (existing[0] != expectedPair[0] ||
                existing[1] != expectedPair[1])) {
          adjacentPairs[observed] = null;
        }
      }
    }

    final repaired = <String>[];
    for (final word in words) {
      final split = adjacentPairs[word];
      if (!_reference.contains(word) && split != null) {
        repaired.addAll(split);
      } else {
        repaired.add(word);
      }
    }

    // KFGQPC also stores the vocative and its addressee as one lexical token
    // (for example "يامريم" and "ياعيسى"), while SentencePiece can emit
    // "يا مريم" or "يا عيسى". Repair that opposite boundary direction only
    // when the exact joined form occurs on this Quran page.
    final merged = <String>[];
    for (var index = 0; index < repaired.length; index++) {
      if (index + 1 < repaired.length) {
        final joined = repaired[index] + repaired[index + 1];
        if (_reference.contains(joined)) {
          merged.add(joined);
          index++;
          continue;
        }
      }
      merged.add(repaired[index]);
    }
    // On Al-Balad 90:8, the exact word «ألم» is acoustically identical to the
    // nearby tajwid boundary «أن لم» in 90:7. Prefer a complete exact Quran
    // slice—or an exact run anchored at the saved cursor—before contextual
    // tajwid repair. Otherwise the recognizer's correct «ألم نجعل له عينين»
    // can be rewritten into the previous ayah's «أن لم ...».
    if (_matchesExactReferenceSlice(merged) ||
        _containsDirectRunFromActiveWord(merged)) {
      return merged;
    }
    return _repairRecognitionBoundaries(merged);
  }

  bool _matchesExactReferenceSlice(List<String> recognized) {
    if (recognized.length < 2 || recognized.length > _reference.length) {
      return false;
    }
    for (var referenceStart = 0;
        referenceStart + recognized.length <= _reference.length;
        referenceStart++) {
      var exact = true;
      for (var offset = 0; offset < recognized.length; offset++) {
        if (_reference[referenceStart + offset] != recognized[offset]) {
          exact = false;
          break;
        }
      }
      if (exact) return true;
    }
    return false;
  }

  bool _containsDirectRunFromActiveWord(List<String> recognized) {
    final active = _activeWordIndex;
    if (active == null || recognized.length < 2) return false;
    for (var recognizedStart = 0;
        recognizedStart + 1 < recognized.length;
        recognizedStart++) {
      var matched = 0;
      while (active + matched < _reference.length &&
          recognizedStart + matched < recognized.length &&
          _hasDirectWordEvidence(
            _reference[active + matched],
            recognized[recognizedStart + matched],
            minimumWordSimilarity,
          )) {
        matched++;
      }
      if (matched >= 2) return true;
    }
    return false;
  }

  List<String> _repairRecognitionBoundaries(List<String> words) {
    final repaired = <String>[];
    var recognizedStart = 0;
    while (recognizedStart < words.length) {
      _BoundaryRepair? best;
      final maximumActualLength = math.min(5, words.length - recognizedStart);
      for (var actualLength = 1;
          actualLength <= maximumActualLength;
          actualLength++) {
        final actual = words.sublist(
          recognizedStart,
          recognizedStart + actualLength,
        );
        final actualJoined = actual.join();
        for (var referenceStart = 0;
            referenceStart < _reference.length;
            referenceStart++) {
          final active = _activeWordIndex;
          if (active != null &&
              (referenceStart < math.max(0, active - 12) ||
                  referenceStart > active + 2)) {
            continue;
          }
          final maximumReferenceLength =
              math.min(3, _reference.length - referenceStart);
          for (var referenceLength = 1;
              referenceLength <= maximumReferenceLength;
              referenceLength++) {
            final expected = _reference.sublist(
              referenceStart,
              referenceStart + referenceLength,
            );
            final expectedJoined = expected.join();
            // Phrase-level spelling repair must not turn a distinct word
            // such as حليم into حكيم, including a joined CTC token.
            if (expected.any(
              (word) => _isRejectedLexicalSubstitution(word, actualJoined),
            )) {
              continue;
            }
            final isMuqatta = _isMuqattaRecognition(
              expected,
              actual,
            );
            final isKnownBoundary = _isKnownBoundaryEquivalent(
                  expectedJoined,
                  actualJoined,
                ) ||
                _isContextualTajwidBoundaryEquivalent(
                  referenceStart,
                  referenceLength,
                  expected,
                  actualJoined,
                ) ||
                _isLikelyNaqlBoundary(expected, actual);
            final similarity = _stringSimilarity(expectedJoined, actualJoined);
            final hasBoundaryDifference = referenceLength != actualLength ||
                !_sameWords(expected, actual);
            final protectsTajwidBoundary =
                _hasTajwidBoundary(referenceStart, referenceLength) &&
                    expectedJoined != actualJoined;
            if (!hasBoundaryDifference) continue;
            if (expected.contains('ملك') && actual.contains('مالك')) continue;
            if (expected.any(
              (word) => const {'الاكمه', 'والابرص'}.contains(word),
            )) {
              // Preserve the acoustic surface so the dedicated Warsh naql
              // rule can distinguish it from the unchanged Hafs surface.
              continue;
            }
            final smallCharacterDelta =
                (expectedJoined.length - actualJoined.length).abs() <= 1;
            if (!isMuqatta &&
                !isKnownBoundary &&
                !(similarity >= .86 &&
                    smallCharacterDelta &&
                    !protectsTajwidBoundary &&
                    (referenceLength > 1 || actualLength > 1))) {
              continue;
            }
            final score = (isMuqatta || isKnownBoundary ? 2.0 : similarity) +
                math.min(referenceLength, actualLength) * .01;
            final candidate = _BoundaryRepair(
              actualLength: actualLength,
              expected: expected,
              score: score,
            );
            if (best == null || candidate.score > best.score) best = candidate;
          }
        }
      }
      if (best == null) {
        repaired.add(words[recognizedStart]);
        recognizedStart++;
      } else {
        repaired.addAll(best.expected);
        recognizedStart += best.actualLength;
      }
    }
    return repaired;
  }

  bool _isContextualTajwidBoundaryEquivalent(
    int referenceStart,
    int referenceLength,
    List<String> expected,
    String actualJoined,
  ) {
    if (_boundaryRules.isEmpty || referenceLength < 2) return false;
    final expectedJoined = expected.join();
    var joinedOffset = 0;
    for (var offset = 0; offset + 1 < referenceLength; offset++) {
      final boundaryIndex = referenceStart + offset;
      if (boundaryIndex < 0 || boundaryIndex >= _boundaryRules.length) break;
      final rule = _boundaryRules[boundaryIndex];
      final left = expected[offset];
      final right = expected[offset + 1];
      if (rule == null || left.isEmpty || right.isEmpty) {
        joinedOffset += left.length;
        continue;
      }
      final finalIndex = joinedOffset + left.length - 1;
      String? surface;
      switch (rule) {
        case TajwidBoundaryRule.idghamWithGhunnah:
        case TajwidBoundaryRule.idghamWithoutGhunnah:
          if (left.endsWith('ن')) {
            surface =
                expectedJoined.replaceRange(finalIndex, finalIndex + 1, '');
          }
          break;
        case TajwidBoundaryRule.iqlab:
          if (right.startsWith('ب')) {
            final boundaryOffset = joinedOffset + left.length;
            final surfaces = <String>{expectedJoined};
            if (left.endsWith('ن')) {
              surfaces.add(
                expectedJoined.replaceRange(finalIndex, finalIndex + 1, 'م'),
              );
              // Greedy CTC often collapses the converted mīm with the nasal
              // transition before bāʾ and emits one shorter token.
              surfaces.add(
                expectedJoined.replaceRange(finalIndex, finalIndex + 1, ''),
              );
            } else {
              // Tanwīn is removed by text normalization, while an acoustic
              // transcript may retain its iqlāb as an explicit mīm.
              surfaces.add(
                expectedJoined.replaceRange(
                    boundaryOffset, boundaryOffset, 'م'),
              );
            }
            if (surfaces.contains(actualJoined)) return true;
          }
          break;
        case TajwidBoundaryRule.idghamShafawi:
          if (left.endsWith('م') && right.startsWith('م')) {
            surface =
                expectedJoined.replaceRange(finalIndex, finalIndex + 1, '');
          }
          break;
        case TajwidBoundaryRule.izharHalqi:
        case TajwidBoundaryRule.ikhfaHaqiqi:
        case TajwidBoundaryRule.ikhfaShafawi:
        case TajwidBoundaryRule.izharShafawi:
        case TajwidBoundaryRule.noonBeforeHamzatWasl:
          break;
      }
      if (surface == actualJoined) return true;
      joinedOffset += left.length;
    }
    return false;
  }

  bool _hasTajwidBoundary(int referenceStart, int referenceLength) {
    if (_boundaryRules.isEmpty || referenceLength < 2) return false;
    final lastBoundary = math.min(
      _boundaryRules.length - 1,
      referenceStart + referenceLength - 2,
    );
    for (var index = referenceStart; index <= lastBoundary; index++) {
      if (index >= 0 && _boundaryRules[index] != null) return true;
    }
    return false;
  }

  void _acceptIndex(int index) {
    _accepted.add(index);
    if (index == _reference.length - 1) _reachedPageEnd = true;
    _errors.remove(index);
    _errorEvidence.remove(index);
    if (_blockingWordIndex == index) _blockingWordIndex = null;
  }

  void _setBlockingWord(int index) {
    _blockingWordIndex ??= index;
    if (_blockingWordIndex != index) return;
    _errors.removeWhere((errorIndex) => errorIndex != index);
    _errorEvidence.removeWhere((errorIndex, _) => errorIndex != index);
  }

  void _observePotentialErrors(Set<int> observed) {
    final known = _errorEvidence.keys.toList(growable: false);
    for (final index in known) {
      if (!observed.contains(index)) {
        if (_errors.contains(index)) continue;
        // Unconfirmed ASR guesses must be consecutive. Resetting instead of
        // slowly decaying prevents intermittent short-window errors from
        // accumulating into a red marker several seconds later.
        _errorEvidence.remove(index);
        if (_blockingWordIndex == index) _blockingWordIndex = null;
      }
    }
    for (final index in observed) {
      if (_accepted.contains(index)) continue;
      final evidence = (_errorEvidence[index] ?? 0) + 1;
      _errorEvidence[index] = evidence;
      if (evidence >= errorConfirmations) _errors.add(index);
    }
  }

  RecitationTrackingUpdate _snapshot(bool relocated) {
    return RecitationTrackingUpdate(
      acceptedWordIndices: _accepted,
      errorWordIndices: _errors,
      activeWordIndex: _activeWordIndex,
      relocated: relocated,
      reachedPageEnd: _reachedPageEnd,
    );
  }

  void reset() {
    _accepted.clear();
    _errors.clear();
    _errorEvidence.clear();
    _activeWordIndex = _startWordIndex;
    _blockingWordIndex = null;
    _reachedPageEnd = false;
  }
}

class _BoundaryRepair {
  const _BoundaryRepair({
    required this.actualLength,
    required this.expected,
    required this.score,
  });

  final int actualLength;
  final List<String> expected;
  final double score;
}

class _TrackingCandidate {
  const _TrackingCandidate({
    required this.referenceStart,
    required this.recognizedStart,
    required this.length,
    required this.score,
    required this.similarities,
    required this.acceptedOffsets,
  });

  final int referenceStart;
  final int recognizedStart;
  final int length;
  final double score;
  final List<double> similarities;
  final Set<int> acceptedOffsets;

  int compareTo(_TrackingCandidate other) {
    final byScore = score.compareTo(other.score);
    if (byScore != 0) return byScore;
    final byEvidence = length.compareTo(other.length);
    if (byEvidence != 0) return byEvidence;
    return similarities.reduce(math.min).compareTo(
          other.similarities.reduce(math.min),
        );
  }
}

class _MismatchEvidence {
  const _MismatchEvidence({
    required this.referenceIndex,
    required this.matchedReferenceIndices,
  });

  final int referenceIndex;
  final List<int> matchedReferenceIndices;
}

String normalizeArabic(String value) => value
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
    .replaceAll('ـ', '')
    // The Warsh source can retain a silent orthographic alif after alif
    // maqsura (for example "قضىا"), while ASR normally emits "قضى".
    .replaceAll(RegExp(r'ىا(?= |$)'), 'ى')
    .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll('ء', '')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'[^ا-ي ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

bool _hasDirectWordEvidence(
  String expected,
  String actual,
  double threshold,
) {
  if (expected == actual) return true;
  if (_isKnownAsrEquivalent(expected, actual)) return true;
  if (math.min(expected.length, actual.length) <= 2) return false;
  return _wordSimilarity(expected, actual) >= threshold;
}

double _wordSimilarity(String expected, String actual) {
  if (_isRejectedLexicalSubstitution(expected, actual)) return 0;
  return _isKnownAsrEquivalent(expected, actual)
      ? 1
      : _stringSimilarity(expected, actual);
}

bool _isRejectedLexicalSubstitution(String expected, String actual) {
  // These distinct words share 75% of their letters, above the ordinary
  // tolerance for acoustic spelling errors. Protect both directions and
  // their article/tanwin forms without changing global matching thresholds.
  // `actual` can be a complete joined phrase during boundary repair.
  const hakimForms = {'حكيم', 'حكيما', 'الحكيم'};
  const halimForms = {'حليم', 'حليما', 'الحليم'};
  if (hakimForms.contains(expected)) {
    return actual.contains('حليم') && !actual.contains('حكيم');
  }
  if (halimForms.contains(expected)) {
    return actual.contains('حكيم') && !actual.contains('حليم');
  }
  return false;
}

bool _isRejectedHafsNaqlSurface(String expected, String actual) {
  // In these two audited positions (3:48 and 5:112), Warsh transfers the
  // hamza vowel to the lām and drops the hamza in connected recitation. The
  // bundled Hafs-biased recognizer emits the unchanged normalized source form
  // when the hamza is realized. In connected phrase context, do not let that
  // exact form pass merely because it is orthographically identical to the
  // immutable display reference. At the start of an utterance the app cannot
  // infer the permitted ibtidā' face from transcript spelling alone, so this
  // helper is intentionally applied only after preceding word evidence.
  const auditedNaqlWords = <String>{'الاكمه', 'والابرص'};
  return expected == actual && auditedNaqlWords.contains(expected);
}

bool _isKnownAsrEquivalent(String expected, String actual) {
  // KFGQPC encodes the pronoun's small connecting waw in normalized forms
  // such as "لهو", while a conventional ASR transcript emits "له".
  if (expected != 'اللهو' &&
      expected.length > 2 &&
      expected.endsWith('هو') &&
      actual == expected.substring(0, expected.length - 1)) {
    return true;
  }

  // Stable errors observed from the bundled acoustic model for 3:48. Keep
  // these page-word mappings narrow instead of weakening Arabic matching for
  // every word.
  const knownModelForms = <String, Set<String>>{
    // Observed outputs for the Warsh naql realization of 3:48 / 5:112.
    'الاكمه': {'الكمه', 'لكمه', 'لكهما'},
    'والابرص': {'الابرص', 'والبرص', 'وبرص'},
    'واحي': {'واحيي', 'وحيي'},
    'غزي': {'غزا'},
    'الامين': {'الاميين'},
    'الربواا': {'الربوا', 'الربا'},
    'والاذيا': {'والاذي'},
    // In 2:141 the Warsh rasm is normalized as ولياهم, while the acoustic
    // model commonly emits the spoken surface ولاهم/وليهم and, on this
    // device, reduced it further to ولهم. The expected form is unique in the
    // bundled corpus, so this does not relax matching for ordinary ولهم.
    'ولياهم': {'ولاهم', 'وليهم', 'ولهم'},
    // The Warsh rasm stores 4:15 as والتي, while the spoken surface and the
    // acoustic model use واللاتي (sometimes tokenized as "و اللاتي").
    'والتي': {'واللاتي'},
  };
  return knownModelForms[expected]?.contains(actual) ?? false;
}

bool _sameWords(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

bool _isMuqattaRecognition(List<String> expected, List<String> actual) {
  if (expected.length != 1 || actual.length < 2) return false;
  const spokenLetters = <String, String>{
    'الفلامميم': 'الم',
    'الفلامميمصاد': 'المص',
    'الفلامرا': 'الر',
    'الفلامميمرا': 'المر',
    'كافهاياعينصاد': 'كهيعص',
    'طاها': 'طه',
    'طاسينميم': 'طسم',
    'طاسين': 'طس',
    'ياسين': 'يس',
    'حاميم': 'حم',
    'عينسينقاف': 'عسق',
  };
  return spokenLetters[actual.join()] == expected.single;
}

bool _isKnownBoundaryEquivalent(String expected, String actual) {
  const forms = <String, Set<String>>{
    'منانتامنه': {'مننتامنه', 'منتمانه'},
    'اذاوي': {'اذاوي', 'اذاوا'},
    // In 3:144 the acoustic model can absorb the nūn sākinah into the
    // following mīm and emit "أفا مات". Keep this phrase-scoped: "أفا" is
    // not accepted as a general spelling of "أفإين" elsewhere.
    'افاينمات': {'افانمات', 'افامات', 'افاممات'},
    'كمااتيناهم': {'كمااتيناهم'},
    'والتيياتينالفاحشه': {'واللاتيياتينالفاحشه'},
    'والتي': {'واللاتي'},
    'انيتبتالان': {'انيتبتلان'},
    'منامركم': {'منمركم'},
    'فاتتاكلها': {'فاتتكلها', 'اتتكلها'},
    'فابواان': {'فابوين'},
    // The same 2:141 output can arrive with the preceding ما fused into a
    // single CTC token. Keep the repair on this exact Quran boundary.
    'ماولياهم': {'ماولاهم', 'ماوليهم', 'ماولهم'},
    // Phrase-scoped acoustic confusions observed in the Warsh model. These
    // remain boundary rules so "نحوى" and "تجعل" are not accepted globally.
    'فجعلهغثاءاحوي': {'فجعلهغثاءنحوي'},
    // The mobile CTC model may either confuse ن/ت or collapse the two lams at
    // the boundary نجعلْ لَهُ. Keep every repair scoped to the complete
    // three-word phrase so نجعله is not accepted as نجعل له elsewhere.
    'المنجعلله': {
      'المتجعلله',
      'المنجعله',
      'المتجعله',
    },
  };
  final normalizedActual = actual.replaceAll('ـ', '');
  return forms[expected]?.contains(normalizedActual) ?? false;
}

bool _isLikelyNaqlBoundary(List<String> expected, List<String> actual) {
  if (expected.length < 2) return false;
  final actualJoined = actual.join();
  var prefixLength = expected.first.length;
  final expectedJoined = expected.join();
  for (var index = 1; index < expected.length; index++) {
    final word = expected[index];
    if (word.length > 1 && word.startsWith('ا')) {
      final withoutInitialHamza = expectedJoined.replaceRange(
        prefixLength,
        prefixLength + 1,
        '',
      );
      if (withoutInitialHamza == actualJoined) return true;
    }
    prefixLength += word.length;
  }
  return false;
}

double _stringSimilarity(String expected, String actual) {
  final denominator = math.max(expected.length, actual.length);
  return denominator == 0
      ? 1
      : 1 - _editDistance(expected, actual) / denominator;
}

int _editDistance(String left, String right) {
  if (left == right) return 0;
  if (left.isEmpty) return right.length;
  if (right.isEmpty) return left.length;
  var previous = List<int>.generate(right.length + 1, (index) => index);
  for (var leftIndex = 0; leftIndex < left.length; leftIndex++) {
    final current = List<int>.filled(right.length + 1, 0);
    current[0] = leftIndex + 1;
    for (var rightIndex = 0; rightIndex < right.length; rightIndex++) {
      final substitution = previous[rightIndex] +
          (left.codeUnitAt(leftIndex) == right.codeUnitAt(rightIndex) ? 0 : 1);
      current[rightIndex + 1] = math.min(
        math.min(previous[rightIndex + 1] + 1, current[rightIndex] + 1),
        substitution,
      );
    }
    previous = current;
  }
  return previous.last;
}
