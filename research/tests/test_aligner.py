from __future__ import annotations

import math

import numpy as np
import pytest

from ctc_alignment import AlignmentError, WordTokenSpan, ctc_viterbi_align


def log_probs(best_labels: list[int], vocabulary_size: int) -> np.ndarray:
    """Create deterministic normalized emissions with one dominant label."""

    probabilities = np.full((len(best_labels), vocabulary_size), 0.02)
    for frame, label in enumerate(best_labels):
        probabilities[frame, :] = 0.02 / (vocabulary_size - 1)
        probabilities[frame, label] = 0.98
    return np.log(probabilities)


def test_known_path_returns_token_boundaries_and_total_score() -> None:
    emissions = log_probs([0, 1, 1, 0, 2, 0], vocabulary_size=3)

    result = ctc_viterbi_align(emissions, [1, 2], blank_token_id=0)

    assert result.frame_token_ids == (0, 1, 1, 0, 2, 0)
    assert [(span.start_frame, span.end_frame) for span in result.token_spans] == [
        (1, 3),
        (4, 5),
    ]
    assert result.total_log_score == pytest.approx(6 * math.log(0.98))


def test_adjacent_repeated_tokens_require_and_use_blank_state() -> None:
    emissions = log_probs([1, 0, 1], vocabulary_size=2)

    result = ctc_viterbi_align(emissions, [1, 1], blank_token_id=0)

    assert result.frame_token_ids == (1, 0, 1)
    assert result.frame_state_indices == (1, 2, 3)
    assert [(span.start_frame, span.end_frame) for span in result.token_spans] == [
        (0, 1),
        (2, 3),
    ]


def test_adjacent_repeated_tokens_fail_without_enough_frames() -> None:
    emissions = log_probs([1, 1], vocabulary_size=2)

    with pytest.raises(AlignmentError, match="minimum structural frame count: 3"):
        ctc_viterbi_align(emissions, [1, 1], blank_token_id=0)


def test_word_spans_map_flattened_tokens_to_frame_ranges() -> None:
    emissions = log_probs([1, 1, 2, 0, 3, 3], vocabulary_size=4)
    words = [
        WordTokenSpan("w1", 0, 2, "ab"),
        WordTokenSpan("w2", 2, 3, "c"),
    ]

    result = ctc_viterbi_align(emissions, [1, 2, 3], 0, words)

    assert [(span.word_id, span.start_frame, span.end_frame) for span in result.word_spans] == [
        ("w1", 0, 3),
        ("w2", 4, 6),
    ]
    assert result.word_spans[0].text == "ab"
    assert result.word_spans[0].token_log_score == pytest.approx(
        3 * math.log(0.98)
    )


def test_empty_target_aligns_every_frame_to_blank() -> None:
    emissions = log_probs([0, 0, 0], vocabulary_size=2)

    result = ctc_viterbi_align(emissions, [], blank_token_id=0)

    assert result.frame_token_ids == (0, 0, 0)
    assert result.token_spans == ()
    assert result.word_spans == ()


@pytest.mark.parametrize(
    ("emissions", "target", "blank", "message"),
    [
        (np.zeros((2, 2, 1)), [1], 0, "shape"),
        (np.array([[0.0, np.nan]]), [1], 0, "NaN"),
        (np.array([[0.0, 0.1]]), [1], 0, "may not be positive"),
        (np.zeros((2, 2)), [0], 0, "blank ID"),
        (np.zeros((2, 2)), [2], 0, "outside"),
    ],
)
def test_invalid_inputs_are_rejected(
    emissions: np.ndarray,
    target: list[int],
    blank: int,
    message: str,
) -> None:
    with pytest.raises(AlignmentError, match=message):
        ctc_viterbi_align(emissions, target, blank)


def test_ties_are_resolved_deterministically_toward_progress() -> None:
    emissions = np.log(np.full((3, 3), 1 / 3))

    first = ctc_viterbi_align(emissions, [1, 2], blank_token_id=0)
    second = ctc_viterbi_align(emissions, [1, 2], blank_token_id=0)

    assert first.frame_state_indices == second.frame_state_indices
    assert first.frame_state_indices == (1, 3, 4)
