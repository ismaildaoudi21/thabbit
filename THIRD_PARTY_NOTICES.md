# Third-party notices and public-release review

**Reviewed:** 2026-08-23

This file records engineering provenance and the licensing questions that must
be resolved before publishing every current repository asset. It is not legal
advice and does not replace permission from the relevant rights holders.

## Project code

The repository currently has **no top-level `LICENSE` file**. Consequently,
the code is not yet an open-source distribution even if it is visible on a
public host. The project owner must choose a licence and add its complete text
before inviting reuse. MIT and Apache-2.0 are common permissive options, but
that choice belongs to the project owner.

A project code licence applies only to original project code and documentation.
It cannot relicense Quran data, fonts, recordings, pretrained models, or other
third-party material.

## Component matrix

| Component | Source / declared licence | Current use | Public-release action |
|---|---|---|---|
| KFGQPC Warsh Unicode v0.10 and font | [Developer mirror](https://github.com/thetruetruth/quran-data-kfgqpc); README describes permitted use, but no formal repository `LICENSE` was found in this audit | Display text and font | Preserve attribution and hashes; confirm the authoritative KFGQPC terms. If redistribution is uncertain, generate/fetch during setup instead of committing the assets. |
| `quran-center/quran-meta` 6.0.17 | [GitHub repository](https://github.com/quran-center/quran-meta), MIT | Offline hizb/thumun boundary navigation mapped onto the KFGQPC Warsh page labels | Retain the MIT notice and provenance. The upstream Warsh list notes that Qalun subdivision data fills locations where separate Warsh metadata was unavailable, so boundaries should receive qualified review before being represented as authoritative. |
| Abdul Basit Warsh recordings | [EveryAyah catalogue](https://everyayah.com/recitations_ayat.html); no clear recording-rights grant found | Training split | Do not publish audio or derivative weights until permission/rights are confirmed. |
| Ibrahim Al-Dosary Warsh recordings | [EveryAyah catalogue](https://everyayah.com/recitations_ayat.html); no clear recording-rights grant found | Validation split | Do not publish audio or derivative weights until permission/rights are confirmed. |
| Yassin Al-Jazaery Warsh recordings | EveryAyah test input; a [separate QuranHub mirror](https://github.com/QuranHub/quran-audio-warsh-aljazaery) declares GPL-3.0 | Test split | Do not assume the mirror settles every input-copy or derivative-weight question. Preserve GPL notice if distributing material obtained under that repository. |
| `mohammed/fastconformer-quran-ar` | [Hugging Face model card](https://huggingface.co/mohammed/fastconformer-quran-ar), CC BY 4.0 | Starting acoustic checkpoint | Attribute model author/source and comply with CC BY 4.0 for any permitted derivative-weight distribution. Pin the exact snapshot in the next reproducible run. |
| NVIDIA NeMo / source architecture | [NVIDIA NeMo](https://github.com/NVIDIA/NeMo), Apache-2.0 | Training and export tooling | Retain notices required by Apache-2.0 when distributing copied or modified NeMo code. |
| `jonatasgrosman/wav2vec2-large-xlsr-53-arabic` | [Hugging Face model](https://huggingface.co/jonatasgrosman/wav2vec2-large-xlsr-53-arabic), Apache-2.0 | Earlier desktop experiment | Preserve attribution and Apache-2.0 notice if distributing that branch or its derivative artifacts. |
| `tarteel-ai/everyayah` | [Hugging Face dataset card](https://huggingface.co/datasets/tarteel-ai/everyayah), currently marked MIT | Declared upstream training data of the source FastConformer | Do not conflate this upstream dataset with the three raw Warsh archives used by this project. |
| ONNX Runtime | [Microsoft repository](https://github.com/microsoft/onnxruntime), MIT | Mobile inference runtime | Retain the MIT notice in binary/source distributions as required. |
| `flutter_onnxruntime` 1.8.3 | [pub.dev package](https://pub.dev/packages/flutter_onnxruntime), MIT | Flutter binding | Retain its MIT notice. |
| `record` 7.1.1 | [pub.dev package](https://pub.dev/packages/record), 3-clause BSD-style licence in the installed package | Microphone capture | Retain copyright, conditions, and disclaimer in source/binary distributions. |
| Flutter and Dart dependencies | Their respective SDK/package licences | Application framework | Generate a complete dependency notice from the final release lockfile. |

## Fine-tuned checkpoint and ONNX graph

The current NeMo checkpoint and `assets/models/warsh_ctc_mobile/model.int8.onnx`
are derivatives of a CC BY 4.0 starting model and were fine-tuned using the
three recitation sources above. CC BY attribution is necessary but may not be
sufficient: the recording-rights status of the experimental Warsh corpus also
needs to permit the intended derivative-model distribution.

Until that review is complete, the conservative public-release policy is:

- publish training/evaluation code and machine-readable manifest schemas;
- publish hashes, metrics, split logic, and reproducibility instructions;
- do not publish raw recordings;
- do not commit the trainable checkpoint or the current ONNX graph;
- make the app show a clear “model not installed” setup state, or provide a
  separately authorised download when one exists.

Non-commercial intent does not by itself grant permission to copy or
redistribute copyrighted recordings or derived weights.

## Required attribution for a future model release

A future authorised model card should include at least:

- project name and model version;
- exact SHA-256 of every released file;
- exact base-model name, author, URL, revision, and CC BY 4.0 notice;
- reciters, archive URLs, checksums, retrieval dates, and permission basis;
- Quran text source, commit, file hash, and font attribution;
- boundary-map source and hashes;
- training configuration, random seed, hardware, software/container versions;
- validation/test composition and denominators;
- intended use, prohibited/misleading uses, known difficult words, and the
  statement that the model is not a tajwid or qira'at authority.

## Before making the repository public

- [ ] Add a licence for original project code.
- [ ] Add copyright-holder information for original work.
- [ ] Decide whether documentation uses the same or a separate licence.
- [ ] Confirm KFGQPC text/font redistribution conditions.
- [ ] Obtain/record permission for training recordings and derivative weights.
- [ ] Remove ignored caches, environments, recordings, credentials, and large
  research artifacts from the public history.
- [ ] Remove the current ONNX file unless its release is authorised.
- [ ] Preserve dependency notices and generate a binary notice bundle.
- [ ] Pin the base FastConformer snapshot and release environment.
- [ ] Add a `CITATION.cff` and a complete model card.
- [ ] Run secret scanning and verify the public archive from a clean clone.
