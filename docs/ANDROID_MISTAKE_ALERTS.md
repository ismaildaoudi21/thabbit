# Android mistake-alert investigation — 2026-11-14

## Current status: local correction reverted at the owner's request

The owner explicitly requested restoring the code to its state before the
local mistake-alert changes. The tracker again requires five confirmations,
uses its original fast-path evidence handling and excludes already accepted
words from new error evidence. The earlier reread/historical-progress order
is restored. The four added tracker tests, two added widget tests and the
additional walkthrough wording have been removed; existing tests are restored.

The native ARM32 startup correction, previous performance/readability work,
tafsir, downloads, listening, navigation and privacy behavior are retained.
Version remains `0.1.9+11`; no new APK/AAB or release has been created. The
existing build-11 artifacts were never replaced by the withdrawn correction.
The sections below are a historical record of the investigation and withdrawn
implementation, not a description of the current tracker.

Rollback verification: all 119 Flutter tests pass; static analysis of `lib`
and `test` reports no issues. Formatting and `git diff --check` pass. Logs:
`build/recognition-rollback-tests.log` and
`build/recognition-rollback-analysis.log`.

A later, separate correction, now packaged in the `0.1.10+12` AAB, protects the reported page-82
`حكيم` / `حليم` substitution. It retains this rollback and the five-confirmation
rule; see [`ANDROID_HAKIM_HALIM.md`](ANDROID_HAKIM_HALIM.md).

## Device feedback

The owner forwarded a tester's message saying that التسميع now runs, after
the ARM32 initialization correction. She reports no mistake alerts despite
enabling vibration in the app. The email does not reconfirm the version number.
The owner supplied a screenshot of a successful detection on his own phone:
a red word, the Arabic possible-mistake warning and a 185 ms inference time.
This is evidence for his phone, not for detection or vibration on hers.

Her device's exact failure is still unconfirmed. Ask whether the Settings
button `تجربة تنبيه الاهتزاز` vibrates, and whether an intentionally changed
word produces a red word / `خطأ محتمل`. Obtain the ayah and changed/skipped
word if detection itself fails. The app's toggle being enabled does not
establish that the phone physically vibrates.

## Historical investigation and withdrawn correction

- Default error confirmation required five consecutive recognition windows.
  The fast path also discarded the first trailing mismatch when accepting
  its correct preceding words. A mismatch can therefore disappear from the
  rolling audio context before confirmation, especially with slower inference.
  The tracker now retains that first observation and confirms after two
  consecutive anchored mismatch observations.
- Saved revision coverage suppressed error evidence at already revised word
  indices. Earlier rereads could also return as historical progress before
  checking a mismatch. Both paths now check the current utterance, preserving
  saved coverage while allowing a fresh red warning and mistake-log entry.
- Two preceding matching words still provide the anchor. An isolated mismatch
  does not confirm an error; unrelated text resets unconfirmed evidence;
  correction clears the warning. The UI requests vibration once when an error
  becomes confirmed and respects the vibration preference.

These changes address reproduced tracker weaknesses; they do not establish
the cause of this tester's missing alert. Native vibration behavior and the
ARM32 runtime fix are unchanged. Acoustic transcription can still miss or
normalize a mistake. This is text-based revision assistance, not a complete
pronunciation/tajwid assessment.

The walkthrough now explains the red-warning versus missing-vibration check.
There is no new data storage, permission, network request or privacy behavior.
Protected Quran/model/font data and the three reciters are unchanged.

## Historical verification before rollback

Four tracker regressions cover two-window confirmation, saved coverage,
earlier rereading and a skipped word. Two widget regressions exercise
audio frames → recognition → saved-word red warning → local mistake log →
native vibration-channel request, with vibration enabled and disabled.
They also verify no repeated vibration for an unresolved error and that
correcting the word clears it. The new two-window and saved-coverage tests
failed on the previous implementation.

The full Flutter suite passes 125 tests; static analysis is clean. Logs:
`build/recognition-detection-full-tests.log` and
`build/recognition-detection-analysis.log`.

The withdrawn follow-up existed only in source. No new APK/AAB was built,
version incremented, Play release created or website deployed. The existing
`release/thabbit-0.1.9-build11.aab` predates that correction. Physical vibration
and the tester's exact deliberate mistake still need device confirmation.
