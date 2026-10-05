# Full-Quran tajwid and Warsh reading audit

**Corpus:** KFGQPC Warsh Unicode data v0.10 bundled with this project  
**Coverage:** 114 surahs, 6,214 ayahs, 77,427 word tokens  
**Generated inventory:** `research/model_data/full_tajweed_audit.json`  
**Status:** engineering inventory pending review by a qualified teacher of Warsh

## What this audit proves—and what it does not

The audit checks every encoded word in the bundled Quran and records every
context that the source letters and Quranic marks let software identify
reliably. It does **not** certify a person's tajwid and it is not an ijazah.
Text can tell us that a nūn sākinah meets a mīm; only audio can tell us whether
the reader produced the ghunnah, makhraj, timing, and transition correctly.

“Warsh” is also not enough to choose one sound for every location. A complete
public specification must name the route, such as al-Azraq through the
Shatibiyyah, and preserve the valid dependencies between faces. For example,
badal, fatḥ/taqlīl, rāʾ, and lām choices cannot always be selected
independently. The app source currently identifies the narration and corpus,
but its automated output remains marked as pending qualified Warsh review.

The JSON contains 57,017 rule annotations. They overlap: one word can contain
ghunnah, a solar lām, and a madd candidate, so this is not a count of 57,017
distinct words or mistakes.

## Whole-corpus results

| Detected context | Occurrences | How it is read |
|---|---:|---|
| Iẓhār ḥalqī | 3,019 | Keep nūn/tanwīn clear before ء ه ع ح غ خ. |
| Idghām with ghunnah | 4,860 | Merge nūn/tanwīn into ي ن م و with nasalization. |
| Idghām without ghunnah | 1,154 | Merge nūn/tanwīn into ل or ر without the prolonged nasal sound. |
| Iqlāb | 270 | Before ب, change nūn/tanwīn to a concealed mīm with ghunnah. |
| Ikhfāʾ ḥaqīqī | 5,775 | Hide nūn/tanwīn between full clarity and full merging before the 15 ikhfāʾ letters. |
| Iẓhār muṭlaq inside a word | 125 | Keep nūn clear before و/ي in words such as الدنيا; do not apply ordinary cross-word idghām. |
| Ikhfāʾ shafawī | 496 | Hide mīm sākinah before ب with ghunnah. |
| Idghām shafawī | 833 | Merge mīm sākinah into the following م with ghunnah. |
| Iẓhār shafawī | 5,584 | Pronounce mīm sākinah clearly before all other letters; take special care before و and ف. |
| Nūn/mīm mushaddadah | 7,335 | Hold the required ghunnah; duration must be judged from audio, not text. |
| Explicit qalqalah | 3,304 | Give ق ط ب ج د a controlled rebound when sākin, without adding a vowel. |
| Qalqalah if stopping at an ayah end | 415 | A final qalqalah letter becomes sākin on waqf and receives the appropriate rebound. |
| Solar lām | 6,756 | Do not pronounce the article lām; merge it into the following solar letter. |
| Lunar lām | 7,635 | Pronounce the article lām clearly. |
| Source-marked connected madd candidates | 2,406 | A madd letter and hamza occur in the same word; the duration depends on the selected Warsh route. |
| Source-marked separated madd candidates | 2,050 | A word-final madd meets hamza in the next word; the duration depends on the route. |
| Other source-marked madd candidates | 113 | Includes special and opening-letter contexts requiring a dedicated reading table. |
| Warsh badal candidates | 1,619 | Hamza precedes a compatible madd letter; do not assign 2/4/6 mechanically without the selected route and face dependencies. |
| Warsh mīm al-jam ṣilah candidates | 887 | The source writes the connecting wāw where this Warsh transition is present before hamzat al-qaṭʿ. |
| Pronoun hāʾ ṣilah candidates | 217 | Connect the pronoun hāʾ according to its vowel and following context; verify exceptions by route. |
| Nūn/tanwīn before hamzat al-waṣl | 167 | A special connected-reading transition; do not classify it as ordinary iẓhār merely because the written token begins with alif. |
| Tanwīn whose sound changes on waqf | 1,997 | Stopping removes the connected tanwīn sound; fatḥatayn generally becomes an alif-like stop, while ḍammatayn/kasratayn stop with sukūn, subject to orthographic exceptions. |

The detector understands the extra KFGQPC Warsh marks used for the three tanwīn
forms. It also distinguishes silent hamzat al-waṣl signs from hamzat al-qaṭʿ;
otherwise thousands of cross-word rules would be classified incorrectly.

## The five nūn sākinah and tanwīn rules

### 1. Iẓhār ḥalqī

Letters: **ء ه ع ح غ خ**. Keep the nūn sound distinct, with no assimilation into
the following throat letter. Corpus example: `أَنْعَمْتَ` (1:6).

### 2. Idghām with ghunnah

Letters: **ي ن م و**. The nūn/tanwīn merges into the next letter and is heard
with ghunnah. Corpus example: `مَنْ يَّقُولُ` (2:7).

The user's reported phrase `أَفَإِيْن مَّاتَ` (3:144) belongs here: the final
nūn meets mīm. It is **not iqlāb**. A rough diagnostic spelling may resemble
`أفإيمّات`, but the Quran text must remain unchanged. If an ASR model emits
`أفا مات`, that is a recognition error, not the tajwid spelling.

### 3. Idghām without ghunnah

Letters: **ل ر**. Merge the nūn/tanwīn directly into the next letter without
the two-count nasalization used above. Example: `هُدىٗ لِّلْمُتَّقِينَ` (2:1).

### 4. Iqlāb

Letter: **ب** only. Nūn sākinah or tanwīn changes to a concealed mīm, with
ghunnah, before bāʾ. Example: `مِنۢ بَعْدِ` (2:26). This is the rule that can
sound approximately like “mim baʿd”; it must not be confused with nūn before
mīm.

### 5. Ikhfāʾ ḥaqīqī

Letters: **ت ث ج د ذ ز س ش ص ض ط ظ ف ق ك**. Hide the nūn sound while keeping
ghunnah; its resonance moves toward the articulation of the following letter.
Example: the nūn in `يُنفِقُونَ` (2:2).

### Iẓhār muṭlaq exception

Inside the same word, nūn sākinah before wāw or yāʾ remains clear in the known
forms such as `الدُّنْيَا`, `بُنْيَان`, `صِنْوَان`, and `قِنْوَان`. Applying the
ordinary cross-word idghām here would be wrong.

## Mīm sākinah and ghunnah

- Before **ب**: ikhfāʾ shafawī; conceal the mīm with ghunnah.
- Before **م**: idghām shafawī; merge into one emphasized mīm with ghunnah.
- Before every other letter: iẓhār shafawī; articulate the lips clearly. Avoid
  accidental hiding before **ف** and **و**, because their articulation is near
  the lips.
- A mushaddad **نّ** or **مّ** carries obligatory ghunnah. Whether its timing,
  nasal quality, and makhraj are correct is an acoustic question.

## Qalqalah

Letters: **ق ط ب ج د**. Qalqalah occurs when one of them is sākin, including
when stopping makes a final letter sākin. It is a brief rebound of the
consonant—not a new fatḥah, kasrah, or ḍammah. The inventory separates explicit
sukūn from ayah-final stopping candidates because the latter applies only if
the reader actually stops.

## Definite lām

- Solar letters: **ت ث د ذ ر ز س ش ص ض ط ظ ل ن**. The article lām is silent and
  assimilates into the next letter, which is emphasized by shaddah.
- Lunar letters: **ء ب ج ح خ ع غ ف ق ك م ه و ي**. The article lām remains clear.

This is different from Warsh's separate **taghlīẓ of an open lām** after
certain ṣād/ṭāʾ/ẓāʾ contexts. The latter has exceptions and correlations with
fatḥ/taqlīl and therefore remains in the qualified-review queue.

## Madd: why the app must not choose one number blindly

The source marks 2,406 same-word and 2,050 cross-word hamza/madd contexts, plus
1,619 preliminary badal candidates. These locations can be inventoried from
text; their exact duration cannot be finalized until the application declares
the route and the chosen valid face.

For a production pronunciation graph, record at least:

1. madd type: natural, badal, muttaṣil, munfaṣil, lāzim, ʿāriḍ li-s-sukūn,
   līn, or special opening-letter case;
2. connected or stopped reading;
3. selected Warsh route;
4. permitted durations for that route;
5. dependencies on fatḥ/taqlīl, rāʾ, and lām choices.

The Warsh principles reference records multiple badal faces and explicitly
documents correlations, so generating every combination independently would
create invalid readings. The al-Azraq and al-Aṣbahānī routes also do not have
the same madd inventory. See the sources below.

## Warsh-specific rules still requiring a reviewed pronunciation graph

The following cannot be certified by the present character-level pass:

- naql and its exceptions, including lām al-taʿrīf and connected word pairs;
- hamza substitution, facilitation, and the two-hamza chapters;
- fatḥ, taqlīl, and imālah, including the eleven surah-ending groups;
- Warsh rāʾ tarqīq/tafkhīm and its lexical exceptions;
- open-lām taghlīẓ after ṣād/ṭāʾ/ẓāʾ and its correlated faces;
- yāʾ al-iḍāfah and yāʾ al-zawāʾid;
- consonant assimilations specific to the route;
- disconnected opening letters, especially `عين` and route-dependent lengths;
- complete waqf and ibtidāʾ: where a stop is permitted, preferred, forbidden,
  or changes the phonetic rule;
- makhārij, ṣifāt, tafashshī, istiṭālah, istiʿlāʾ, itbāq, and the severity of an
  observed recitation error.

The existing [Warsh pronunciation-risk audit](WARSH_PRONUNCIATION_AUDIT.md)
already inventories 1,301 lām-al-taʿrīf naql sites, 1,794 cross-word naql
candidates, and 347 fused-vocative ASR risks. Those candidates complement this
file; they are not duplicated as automatically certified rules here.

## What the current model can assess

### Runtime integration added on 2026-08-28

The app now runs a compact page-level analyzer directly over the bundled
KFGQPC text. It identifies textual boundary context internally; the rule is no
longer shown in the reader UI. The progress tracker receives the exact
boundary rules for that page and permits only three reviewed transformations:

- terminal nūn assimilation at an idghām boundary;
- terminal nūn-to-mīm realization at an iqlāb boundary before bāʾ;
- collapse of repeated mīm at an idghām shafawī boundary.

The same acoustic string is not accepted at an unrelated boundary. For
example, deleting nūn at an ikhfāʾ boundary remains an error. This scoped
design improves recognition of readings such as `أفإين مات` without turning
the audit into a global list of permissive aliases.

The on-device CTC model predicts Arabic character sequences from short audio
windows. The progress tracker aligns those predictions to the known Quran page
and contains pronunciation-aware aliases to prevent known correct Warsh forms
from being rejected.

It can help answer: “Did the acoustic evidence broadly match this expected
word sequence?” It currently cannot prove:

- the reader held madd for the required number of counts;
- ghunnah had the correct duration or nasal resonance;
- a letter came from the correct makhraj;
- rāʾ or lām had the correct degree of heaviness;
- the reader selected a valid, internally consistent Warsh face;
- a stop/start was semantically and recitationally valid.

Therefore, the 57,017 text annotations must not be converted into permissive
string aliases wholesale. That would make recognition easier by accepting
wrong readings. The correct architecture is a reviewed pronunciation graph
plus timestamped phoneme/acoustic scoring and reciter-reviewed evaluation.

## Reproducing and reviewing the audit

Run:

```powershell
python research/scripts/audit_full_tajweed.py `
  --pack assets/quran/warsh/warsh_quran_v10.json `
  --output research/model_data/full_tajweed_audit.json

research\.venv\Scripts\python.exe -m pytest `
  research\tests\test_full_tajweed_audit.py -q
```

Each JSON site includes the rule, reading mode, word ID (`surah:ayah:word`),
display spelling, normalized spelling, unit index, and—when applicable—the
next word. Targeted tests cover known examples for every principal nūn/mīm
class, both lām types, qalqalah, muttaṣil/munfaṣil candidates, and the
`أفإين مات`/`مِنۢ بَعْد` distinction.

Before publishing a “tajwid correction” feature, a qualified Warsh reviewer
should approve each rule family, the declared route, exception tables, and a
speaker-disjoint audio evaluation set. Corrections should then be reported at
phoneme/time-span level, not inferred solely from a possibly misspelled ASR
transcript.

## Sources

- [King Fahd Complex: Warsh narration and computer font](https://qurancomplex.gov.sa/warsh/)
- [King Fahd Complex Quran developer platform](https://qurancomplex.gov.sa/en/techquran/dev/)
- [Warsh principles and route-dependent reading rules](https://www.nquran.com/ar/view/16681)
- [Warsh through al-Aṣbahānī, showing that route choices change madd rules](https://www.nquran.com/ar/view/16684/)
- [Al-Jazariyyah tajwid text and explanatory translation](https://www.abouttajweed.com/Jazaria.pdf)

These sources guide the rule taxonomy. The generated counts come only from
the pinned local KFGQPC v0.10 corpus and the reproducible audit script.
