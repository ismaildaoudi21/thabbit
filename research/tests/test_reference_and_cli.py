from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from ctc_alignment.cli import main
from ctc_alignment.reference import load_reference


def write_reference(path: Path) -> None:
    path.write_text(
        json.dumps(
            {
                "schema_version": 1,
                "blank_token_id": 0,
                "vocabulary": ["<blank>", "a", "b"],
                "words": [
                    {"id": "first", "display": "A", "normalized": "a"},
                    {"id": "second", "display": "B", "tokens": [2]},
                ],
            }
        ),
        encoding="utf-8",
    )


def test_reference_loader_builds_tokens_and_word_intervals(tmp_path: Path) -> None:
    reference_path = tmp_path / "reference.json"
    write_reference(reference_path)

    reference = load_reference(reference_path)

    assert reference.blank_token_id == 0
    assert reference.target_tokens == (1, 2)
    assert [
        (span.word_id, span.start_token, span.end_token)
        for span in reference.word_token_spans
    ] == [("first", 0, 1), ("second", 1, 2)]


def test_cli_reads_npy_and_writes_word_timestamps(tmp_path: Path) -> None:
    reference_path = tmp_path / "reference.json"
    emissions_path = tmp_path / "emissions.npy"
    output_path = tmp_path / "alignment.json"
    write_reference(reference_path)
    probabilities = np.array(
        [
            [0.01, 0.98, 0.01],
            [0.98, 0.01, 0.01],
            [0.01, 0.01, 0.98],
        ]
    )
    np.save(emissions_path, np.log(probabilities))

    exit_code = main(
        [
            "--emissions",
            str(emissions_path),
            "--reference",
            str(reference_path),
            "--output",
            str(output_path),
            "--frame-shift-ms",
            "20",
            "--pretty",
        ]
    )

    assert exit_code == 0
    output = json.loads(output_path.read_text(encoding="utf-8"))
    assert output["schema_version"] == 1
    assert output["alignment"]["frame_token_ids"] == [1, 0, 2]
    assert output["alignment"]["word_spans"] == [
        {
            "word_id": "first",
            "text": "A",
            "start_token": 0,
            "end_token": 1,
            "start_frame": 0,
            "end_frame": 1,
            "token_log_score": output["alignment"]["word_spans"][0][
                "token_log_score"
            ],
            "mean_token_log_probability": output["alignment"]["word_spans"][0][
                "mean_token_log_probability"
            ],
            "geometric_mean_token_probability": output["alignment"]["word_spans"][0][
                "geometric_mean_token_probability"
            ],
            "start_ms": 0.0,
            "end_ms": 20.0,
        },
        {
            "word_id": "second",
            "text": "B",
            "start_token": 1,
            "end_token": 2,
            "start_frame": 2,
            "end_frame": 3,
            "token_log_score": output["alignment"]["word_spans"][1][
                "token_log_score"
            ],
            "mean_token_log_probability": output["alignment"]["word_spans"][1][
                "mean_token_log_probability"
            ],
            "geometric_mean_token_probability": output["alignment"]["word_spans"][1][
                "geometric_mean_token_probability"
            ],
            "start_ms": 40.0,
            "end_ms": 60.0,
        },
    ]
