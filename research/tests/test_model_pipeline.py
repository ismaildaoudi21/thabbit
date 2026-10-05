import json
from pathlib import Path

import pytest
import numpy as np

from ctc_model.audit_base_model import comparison_normalize
from ctc_model.audit_audio import classify_audio
from ctc_model.manifest import ManifestError, load_manifest, validate_splits
from ctc_model.fetch_warsh import (
    BASMALA_NUMBERED_SEGMENTS,
    BOUNDARY_SCHEMES,
    NATIVE_WARSH_SEGMENTS,
    RECITERS,
    WarshFetchError,
    audio_url,
    build_manifest_rows,
    load_fatiha_transcripts,
    recording_id,
    segment_transcript,
)
from ctc_model.experimental_split import stratified_sample
from ctc_model.evaluate_onnx import _normalize_waveform
from ctc_model.full_corpus import (
    boundary_key,
    normalize_display_candidate,
    parse_upstream_md5,
)
from ctc_model.init_student import select_teacher_layers
from ctc_model.streaming import merge_word_hypotheses, window_starts
from ctc_model.normalization import canonicalize_transcript
from ctc_model.prepare import main as prepare_main
from ctc_model.reference import build_reference
from ctc_model.train import TrainConfig
from ctc_model.vocabulary import CtcVocabulary


def test_compact_student_selects_even_teacher_blocks() -> None:
    assert select_teacher_layers(24, 6) == (3, 7, 11, 15, 19, 23)
    assert select_teacher_layers(24, 4) == (5, 11, 17, 23)
    with pytest.raises(ValueError, match="more encoder layers"):
        select_teacher_layers(4, 6)


def test_streaming_windows_cover_tail_without_cropping() -> None:
    assert window_starts(160_000, 96_000, 32_000) == (0, 32_000, 64_000)
    assert window_starts(100_000, 96_000, 32_000) == (0, 4_000)
    assert window_starts(80_000, 96_000, 32_000) == (0,)


def test_streaming_hypotheses_merge_longest_word_overlap() -> None:
    assert merge_word_hypotheses("بسم الله الرحمان", "الله الرحمان الرحيم") == (
        "بسم الله الرحمان الرحيم"
    )
    assert merge_word_hypotheses("ملك يوم", "يوم الدين") == "ملك يوم الدين"


def _row(
    recording_id: str,
    split: str,
    reciter: str,
    *,
    verified: bool = True,
) -> dict[str, object]:
    return {
        "id": recording_id,
        "audio": f"{recording_id}.wav",
        "text": "بسم  الله",
        "split": split,
        "reciter_id": reciter,
        "qiraat": "warsh-an-nafi",
        "license": "test-only",
        "verified": verified,
        "source": "unit-test",
    }


def _write_manifest(path: Path, rows: list[dict[str, object]]) -> None:
    path.write_text(
        "".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows),
        encoding="utf-8",
    )


def test_audio_audit_classification_preserves_training_contract() -> None:
    common = {"finite": True, "min_seconds": 0.25, "max_seconds": 40.0}
    assert classify_audio(duration_seconds=10.0, peak=0.8, **common) == (
        "usable_duration_candidate"
    )
    assert classify_audio(duration_seconds=41.0, peak=0.8, **common) == "too_long"
    assert classify_audio(duration_seconds=10.0, peak=1.01, **common) == (
        "peak_out_of_range"
    )


def test_experimental_sample_is_deterministic_and_keeps_priority_surahs() -> None:
    rows = [
        {"id": f"r-{surah}", "source_surah": surah}
        for surah in range(1, 10)
    ]
    first = stratified_sample(rows, 4, 42)
    second = stratified_sample(list(reversed(rows)), 4, 42)
    assert [row["id"] for row in first] == [row["id"] for row in second]
    assert "r-1" in {row["id"] for row in first}


def test_onnx_waveform_normalization_matches_feature_extractor_contract() -> None:
    normalized = _normalize_waveform(np.array([-1.0, 0.0, 1.0], dtype=np.float32))
    assert normalized.dtype == np.float32
    assert float(np.mean(normalized)) == pytest.approx(0.0, abs=1e-7)
    assert float(np.var(normalized)) == pytest.approx(1.0, rel=1e-5)


def test_transcript_canonicalization_preserves_arabic_and_normalizes_space() -> None:
    assert canonicalize_transcript("  مَلِكِ   يَوْمِ  ") == "مَلِكِ يَوْمِ"


def test_audit_comparison_normalization_is_loose_but_non_mutating() -> None:
    assert comparison_normalize("إِيَّاكَ نَعْبُدُ") == "اياك نعبد"


def test_full_corpus_candidate_normalization_is_phonetic_and_keeps_warsh_malik() -> None:
    assert normalize_display_candidate("اِ۬لْعَٰلَمِينَ") == "العالمين"
    assert normalize_display_candidate("اِ۬لرَّحْمَٰنِ") == "الرحمان"
    assert normalize_display_candidate("مَلِكِ يَوْمِ اِ۬لدِّينِۖ") == "ملك يوم الدين"
    assert normalize_display_candidate("اَ۬لضَّآلِّينَۖ ٧") == "الضالين"


def test_full_corpus_boundary_key_handles_warsh_rasm_variants() -> None:
    assert boundary_key("خلاق") == boundary_key("خلق")
    assert boundary_key("أعمالا") == boundary_key("اعملا")
    assert boundary_key("شييا") == boundary_key("شيا")
    assert boundary_key("عبادي") == boundary_key("عبدے")
    assert boundary_key("به") == boundary_key("بهۦ")


def test_everyayah_md5_parser_is_strict() -> None:
    assert parse_upstream_md5(
        "302d7df611ac082b00a4178343e001ef  001001.mp3\n"
    ) == {"001001.mp3": "302d7df611ac082b00a4178343e001ef"}
    with pytest.raises(ValueError, match="Malformed upstream MD5"):
        parse_upstream_md5("not-a-checksum  001001.mp3\n")
    with pytest.raises(ValueError, match="control"):
        canonicalize_transcript("ملك\nيوم")


def test_vocabulary_encodes_words_and_obeys_repeated_ctc_rule() -> None:
    vocabulary = CtcVocabulary.build(["الله لله"])
    labels = vocabulary.encode("الله لله")
    assert vocabulary.decode_labels(labels) == "الله لله"

    lam = vocabulary.token_to_id["ل"]
    path = [lam, lam, vocabulary.blank_id, lam]
    assert vocabulary.decode_ctc(path) == "لل"


def test_manifest_requires_verified_rows_and_speaker_disjoint_splits(tmp_path: Path) -> None:
    manifest = tmp_path / "manifest.jsonl"
    rows = [
        _row("train", "train", "speaker-a"),
        _row("validation", "validation", "speaker-b"),
        _row("test", "test", "speaker-c"),
    ]
    _write_manifest(manifest, rows)
    loaded = load_manifest(manifest, require_audio=False)
    validate_splits(loaded)

    rows[2]["reciter_id"] = "speaker-a"
    _write_manifest(manifest, rows)
    with pytest.raises(ManifestError, match="leakage"):
        validate_splits(load_manifest(manifest, require_audio=False))

    rows[2]["reciter_id"] = "speaker-c"
    rows[0]["verified"] = False
    _write_manifest(manifest, rows)
    with pytest.raises(ManifestError, match="verified=true"):
        load_manifest(manifest, require_audio=False)
    experimental = load_manifest(
        manifest,
        require_audio=False,
        require_verified=False,
    )
    assert experimental[0].verified is False


def test_preparation_writes_vocab_report_and_explicit_reference(tmp_path: Path) -> None:
    manifest = tmp_path / "manifest.jsonl"
    _write_manifest(
        manifest,
        [
            _row("train", "train", "speaker-a"),
            _row("validation", "validation", "speaker-b"),
            _row("test", "test", "speaker-c"),
        ],
    )
    quran_pack = tmp_path / "pack.json"
    quran_pack.write_text(
        json.dumps(
            {
                "packId": "test-pack",
                "words": [
                    {"id": "0:1", "display": "بِسْمِ", "normalized": "بسم"},
                    {"id": "0:2", "display": "اللَّهِ", "normalized": "الله"},
                ],
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    output = tmp_path / "prepared"
    assert (
        prepare_main(
            [
                "--manifest",
                str(manifest),
                "--output-dir",
                str(output),
                "--quran-pack",
                str(quran_pack),
                "--skip-audio-existence-check",
            ]
        )
        == 0
    )

    vocabulary = CtcVocabulary.load(output / "vocab.json")
    report = json.loads((output / "dataset_report.json").read_text(encoding="utf-8"))
    reference = json.loads((output / "reference.json").read_text(encoding="utf-8"))
    assert report["recordings"] == 3
    assert report["split_reciters"] == {"train": 1, "validation": 1, "test": 1}
    assert reference["blank_token_id"] == 0
    assert reference["word_separator_token"] == "|"
    assert reference["words"][1]["tokens"] == vocabulary.encode("الله")


def test_reference_rejects_model_text_outside_vocabulary(tmp_path: Path) -> None:
    vocabulary = CtcVocabulary.build(["بسم"])
    pack = tmp_path / "pack.json"
    pack.write_text(
        json.dumps(
            {
                "words": [
                    {"id": "x", "display": "اللَّهِ", "normalized": "الله"}
                ]
            },
            ensure_ascii=False,
        ),
        encoding="utf-8",
    )
    with pytest.raises(ValueError, match="outside vocabulary"):
        build_reference(pack, vocabulary)


def test_actual_al_fatiha_pack_maps_all_29_words() -> None:
    project_root = Path(__file__).resolve().parents[2]
    pack_path = project_root / "assets/quran/warsh/al_fatiha.json"
    pack = json.loads(pack_path.read_text(encoding="utf-8"))
    vocabulary = CtcVocabulary.build(
        [" ".join(word["normalized"] for word in pack["words"])]
    )

    reference = build_reference(pack_path, vocabulary)

    assert len(reference["words"]) == 29
    malik = next(word for word in reference["words"] if word["id"] == "3:1")
    assert malik["normalized"] == "ملك"
    assert vocabulary.decode_labels(malik["tokens"]) == "ملك"


def test_training_config_resolves_paths_and_validates_precision(tmp_path: Path) -> None:
    config_path = tmp_path / "train.json"
    config_path.write_text(
        json.dumps(
            {
                "manifest": "data/manifest.jsonl",
                "vocabulary": "artifacts/vocab.json",
                "output_dir": "artifacts/model",
                "base_model": "example/model",
                "base_model_revision": "pinned-revision",
                "precision": "fp32",
                "distillation_teacher": "artifacts/teacher",
                "distillation_ctc_weight": 0.7,
            }
        ),
        encoding="utf-8",
    )

    config = TrainConfig.load(config_path)

    assert config.manifest == (tmp_path / "data/manifest.jsonl").resolve()
    assert config.output_dir == (tmp_path / "artifacts/model").resolve()
    assert config.distillation_teacher == (tmp_path / "artifacts/teacher").resolve()
    assert config.precision == "fp32"

    invalid = json.loads(config_path.read_text(encoding="utf-8"))
    invalid.pop("distillation_teacher")
    config_path.write_text(json.dumps(invalid), encoding="utf-8")
    with pytest.raises(ValueError, match="distillation_teacher is required"):
        TrainConfig.load(config_path)


def test_fatiha_fetcher_uses_source_locked_warsh_transcripts() -> None:
    project_root = Path(__file__).resolve().parents[2]
    transcripts = load_fatiha_transcripts(
        project_root / "assets/quran/warsh/al_fatiha.json"
    )

    assert set(transcripts) == set(range(0, 8))
    assert transcripts[0] == "بسم الله الرحمن الرحيم"
    assert transcripts[1] == "الحمد لله رب العالمين"
    assert transcripts[3] == "ملك يوم الدين"
    assert "مالك" not in transcripts[3]


def test_fatiha_fetcher_builds_unreviewed_speaker_disjoint_audit_rows(
    tmp_path: Path,
) -> None:
    project_root = Path(__file__).resolve().parents[2]
    transcripts = load_fatiha_transcripts(
        project_root / "assets/quran/warsh/al_fatiha.json"
    )
    manifest_path = tmp_path / "manifest.audit.jsonl"
    metadata = {}
    for reciter in RECITERS:
        for segment in BOUNDARY_SCHEMES[reciter.boundary_scheme]:
            source_ayah = segment.source_ayah
            item_id = recording_id(reciter.id, source_ayah)
            metadata[item_id] = (
                tmp_path / "audio" / reciter.id / f"001{source_ayah:03d}.mp3",
                "a" * 64,
                4096,
            )

    rows = build_manifest_rows(transcripts, metadata, manifest_path)

    assert len(rows) == 21
    assert {row["split"] for row in rows} == {"train", "validation", "test"}
    assert all(row["verified"] is False for row in rows)
    assert len({row["reciter_id"] for row in rows}) == 3
    abdul = [row for row in rows if row["reciter_id"] == RECITERS[0].id]
    ibrahim = [row for row in rows if row["reciter_id"] == RECITERS[1].id]
    assert abdul[0]["text"] == transcripts[1]
    assert abdul[0]["warsh_ayahs"] == [1]
    assert abdul[-1]["text"] == transcripts[7]
    assert abdul[-1]["warsh_ayahs"] == [7]
    assert abdul[2]["critical_review_checks"] == [
        "confirm Warsh مَلِكِ (maliki), not Hafs مَالِكِ (maaliki)"
    ]
    assert abdul[1]["critical_review_checks"] == []
    assert ibrahim[0]["text"] == transcripts[0]
    assert ibrahim[0]["warsh_ayahs"] == []
    assert ibrahim[-1]["text"] == f"{transcripts[6]} {transcripts[7]}"
    assert ibrahim[-1]["warsh_ayahs"] == [6, 7]
    with pytest.raises(ManifestError, match="verified=true"):
        _write_manifest(manifest_path, rows)
        load_manifest(manifest_path, require_audio=False)


def test_fatiha_fetcher_rejects_non_fatiha_audio_urls() -> None:
    assert audio_url("warsh-abdul-basit", 4).endswith("/surah/1/ayah/4")
    with pytest.raises(WarshFetchError, match="limited to Al-Fatihah"):
        audio_url("warsh-abdul-basit", 8)


def test_fatiha_audio_segments_use_source_verified_warsh_boundaries() -> None:
    project_root = Path(__file__).resolve().parents[2]
    transcripts = load_fatiha_transcripts(
        project_root / "assets/quran/warsh/al_fatiha.json"
    )

    assert [segment.source_ayah for segment in NATIVE_WARSH_SEGMENTS] == list(range(1, 8))
    assert [segment.warsh_ayahs for segment in NATIVE_WARSH_SEGMENTS] == [
        (ayah,) for ayah in range(1, 8)
    ]
    assert segment_transcript(NATIVE_WARSH_SEGMENTS[0], transcripts) == transcripts[1]
    assert segment_transcript(NATIVE_WARSH_SEGMENTS[-1], transcripts) == transcripts[7]
    assert segment_transcript(BASMALA_NUMBERED_SEGMENTS[0], transcripts) == transcripts[0]
    assert segment_transcript(BASMALA_NUMBERED_SEGMENTS[-1], transcripts) == (
        f"{transcripts[6]} {transcripts[7]}"
    )
