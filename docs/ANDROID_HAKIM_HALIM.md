# Page 82: حكيم / حليم substitution — 2026-11-14

The owner reports reciting `والله عليم حليم` at the end of page 82 and the
app accepting it and turning the page. The bundled page ends with
`والله عليم حكيم` (`4:26:12` through `4:26:14` in this source's numbering).
The owner could not inspect the recognition transcript before the page turn.

## Reproduced cause and narrow correction

The word matcher gives `حكيم` / `حليم` a Levenshtein similarity of 0.75,
above its 0.72 multiword acceptance threshold. Before correction, both an
unanchored phrase and an active final-word cursor accept the substitution.
Generic phrase-boundary cleanup can also rewrite the wrong word as the
expected one before comparison. Three new tracker tests fail on that code.

The matcher now rejects substitution between these two lexical families,
including the article and tanwin spellings in both directions. The same
guard runs before phrase-boundary repairs and covers joined CTC output such
as `عليمحليم`. This is a guard for the reported word pair, not a general
semantic-word classifier or a new acoustic recognition model.

The five-confirmation rule, existing fast-path evidence handling and saved
word handling remain as restored at the owner's request. The withdrawn
two-window/rechecking changes have not been reintroduced. Global similarity
thresholds, Quran text/font/model assets, ARM32 runtime correction, privacy,
network behavior and all other features remain unchanged.

## Verification and packaging

Three tracker regressions cover ordinary/separated/diacritized/joined output,
both substitution directions, article/tanwin forms, the existing five
confirmations, correction and page-end handling. A widget regression uses
the actual page-82 Quran words and simulates audio frames and a recognized
wrong ending. It checks that the reader stays on page 82, the final word is
not saved as revised, a mistake is logged and the native vibration channel
is requested after confirmation. This does not test physical vibration.

Verification: all 127 Flutter tests pass after this correction and the
tafsir/listening navigation follow-up; static analysis of `lib` and `test`
reports no issues. Formatting and `git diff --check` pass. Combined logs:
`build/android-followup-full-tests.log` and
`build/android-followup-analysis.log`. The three tracker regressions failed
before the correction (`build/hakim-halim-before.log`).

This correction is included in the verified `0.1.10+12` AAB at
`release/thabbit-0.1.10-build12.aab`; see `ANDROID_RELEASE_0_1_10.md`.
No Play release has been published by this work. The existing build-11
artifacts do not contain this guard. The original device transcript remains
unknown: if the acoustic recognizer emits `حكيم` when the user says `حليم`,
a text-only guard cannot distinguish that from a correct recitation.
Real-device retesting of the new package is still needed.
