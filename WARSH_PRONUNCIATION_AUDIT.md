# Warsh pronunciation-risk audit

**Generated:** 2026-08-23  
**Source:** bundled KFGQPC Warsh v0.10 pack  
**Status:** source-derived engineering candidates pending qualified Warsh review

This audit was created after connected Warsh recitation of `الأكمه` and
`والأبرص` was rejected while a Hafs-like realised hamza was accepted. It also
investigates the ASR boundary problem for `يا مريم` and `يا عيسى`.

The complete machine-readable result is
[`research/model_data/warsh_pronunciation_audit.json`](research/model_data/warsh_pronunciation_audit.json).
It contains every detected Quran location, not only the summary below.

## Confirmed reported locations

| Feature | KFGQPC display | Locations |
|---|---|---|
| Warsh نقل in `الأكمه` | `اُ۬لَاكْمَهَ` | 3:48, 5:112 |
| Warsh نقل in `والأبرص` | `وَالَابْرَصَ` | 3:48, 5:112 |
| Fused `يا مريم` token | `يَٰمَرْيَمُ` | 3:37, 3:42, 3:43, 3:45, 19:26 |
| Fused `يا عيسى` token | `يَٰعِيسَى` | 5:112, 5:114, 5:118 |
| Fused source variant | `يَٰعِيس۪ىٰٓ` | 3:54 |

## Rule being audited

In Warsh, نقل transfers the initial hamza vowel to the preceding sound and
removes the hamza in connected performance. The general rule covers a sound
consonant at the end of the preceding word followed by hamzat al-qaṭʿ, includes
tanwin, and also applies to lām al-ta'rif despite its written attachment to the
word. Mīm al-jamʿ before hamza is handled by ṣilah rather than this transfer.

The rule and examples are documented in the [Warsh principles reference at
nquran.com](https://www.nquran.com/ar/index.php?group=view&id=16681) and in
*Fawḥ al-ʿiṭr*, pp. 63–65:
<https://books.quranonlinelibrary.com/books/5448/Fawh-aleatr-min-talkhis-usul-alqiraat-aleashr-min-tariq-alshaatibiat-waldura.pdf>.

The latter also records two possible starting faces for words affected through
lām al-ta'rif. Therefore the application rejects the audited Hafs-like surface
only when a preceding word establishes **connected phrase context**. It does
not claim to distinguish that pronunciation from transcript spelling when the
user begins directly at the affected word.

## Whole-corpus results

| Risk class | Occurrences | Distinct forms/pairs |
|---|---:|---:|
| Lām al-ta'rif نقل encoded in a single KFGQPC token | 1,301 | 220 word forms |
| Cross-word نقل candidates | 1,794 | 1,123 word pairs |
| Fused vocative tokens that ASR may split | 347 | 54 word forms |

The lām al-ta'rif count excludes the lexical particle `ألا`, which resembles
the stripped spelling pattern but is not an al-ta'rif word.

High-frequency lām al-ta'rif forms include:

| Normalised form | Occurrences |
|---|---:|
| `الارض` | 287 |
| `والارض` | 157 |
| `الاخرة` | 71 |
| `الانسان` | 58 |
| `الانهار` | 43 |
| `الامر` | 32 |
| `الايات` | 31 |
| `الاولين` | 31 |
| `الاخر` | 29 |
| `بالاخرة` | 21 |
| `والاخرة` | 19 |
| `الالباب` | 16 |
| `الانعام` | 14 |
| `الاولىا` | 14 |
| `الاخرين` | 13 |
| `الامور` | 13 |

Frequent cross-word candidates include:

| Normalised pair | Occurrences |
|---|---:|
| `عذاب اليم` | 37 |
| `قل ان` | 25 |
| `من الاه` | 17 |
| `قل انما` | 16 |
| `ولقد ااتينا` | 15 |
| `ولقد ارسلنا` | 15 |
| `من اهل` | 14 |
| `عذابا اليما` | 13 |
| `من اامن` | 11 |
| `من اجر` | 10 |

The fused-vocative class is much broader than the two reported names. It
includes `ياايها` (142), `ياقوم` (38), `ياموسىا` (21), `يابني` (20),
`يااهل` (13), `يامريم` (5), and `ياعيسى` (3), among others.

## Why the current model can confuse them

The training manifest is graphemic: its labels come from Quran text, not a
phoneme-level transcription of every Warsh performance rule. The preliminary
normaliser also removes hamza-seat distinctions. A Hafs-oriented pretrained
model can consequently output the written source-like token when it hears a
realised hamza, while producing a deletion or another spelling for the valid
Warsh transfer.

That creates two distinct problems:

1. **False rejection:** the correct Warsh acoustic form has greater edit
   distance from the written model label.
2. **False acceptance:** the Hafs-like acoustic form produces the exact written
   label and therefore looks perfect to a text-only matcher.

Text edit distance cannot solve this reliably across the Quran. The durable
solution is pronunciation-aware training/evaluation: a Warsh phoneme or rule
layer, explicit connected/starting context, acoustic scores for competing
pronunciations, and qualified review.

## App changes made from this audit

- `يا مريم` and `يا عيسى` model tokens are merged only when their exact fused
  form exists on the current source page. The same safe mechanism covers the
  other fused vocatives.
- In connected phrase context, exact Hafs-like `الاكمه` and `والابرص` model
  surfaces are no longer accepted.
- Observed Warsh-model outputs such as `لكمه`/`لكهما` and
  `والبرص`/`وبرص` remain narrowly accepted for the two audited words.
- The start-anywhere behaviour remains: the rejection needs preceding word
  evidence because ibtidā' cannot be inferred safely from text alone.
- Global fuzzy thresholds were not weakened.

The 2026-08-28 matcher pass generalised the safe part of this work: all 20,189
eligible corpus boundaries whose following normalised word begins with alif
are exercised by an automated connected-boundary regression. The repair works
on the concatenated acoustic text, so it tolerates either a missing space or a
shifted space without permitting the progress cursor to skip forward. This is
text-level ASR tolerance; it does not claim to replace a qualified acoustic
assessment of every Warsh naql performance face.

## Reproduce the audit

```sh
python research/scripts/audit_warsh_pronunciation.py \
  --pack assets/quran/warsh/warsh_quran_v10.json \
  --output research/model_data/warsh_pronunciation_audit.json
```

Generated JSON identity:

- Size: 828,106 bytes
- SHA-256:
  `fcda4ba45d7c78954a0cce9a485ca03650cf2eaebcc84a715b79f36a996f2494`

The cross-word list is deliberately labelled “candidates.” It is a review
queue derived from KFGQPC Unicode signals and rule exclusions, not a replacement
for a qualified reciter checking every performance context.
