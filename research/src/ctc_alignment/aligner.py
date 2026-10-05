"""Viterbi forced alignment for a known CTC target sequence.

The implementation deliberately has no model-specific assumptions. It accepts
one matrix of frame-level log probabilities and searches only paths that CTC
collapses to the supplied target sequence.
"""

from __future__ import annotations

from dataclasses import dataclass
from math import exp
from typing import Sequence

import numpy as np
import numpy.typing as npt


class AlignmentError(ValueError):
    """Raised when the inputs are invalid or no complete CTC path exists."""


@dataclass(frozen=True, slots=True)
class WordTokenSpan:
    """A word's half-open interval in the flattened target-token sequence."""

    word_id: str
    start_token: int
    end_token: int
    text: str | None = None


@dataclass(frozen=True, slots=True)
class TokenSpan:
    """Frames assigned to one occurrence of a target token."""

    token_index: int
    token_id: int
    start_frame: int
    end_frame: int
    log_score: float
    mean_log_probability: float

    @property
    def frame_count(self) -> int:
        return self.end_frame - self.start_frame

    @property
    def geometric_mean_probability(self) -> float:
        return exp(self.mean_log_probability)

    def to_dict(self, frame_shift_ms: float | None = None) -> dict[str, object]:
        value: dict[str, object] = {
            "token_index": self.token_index,
            "token_id": self.token_id,
            "start_frame": self.start_frame,
            "end_frame": self.end_frame,
            "frame_count": self.frame_count,
            "log_score": self.log_score,
            "mean_log_probability": self.mean_log_probability,
            "geometric_mean_probability": self.geometric_mean_probability,
        }
        if frame_shift_ms is not None:
            value["start_ms"] = self.start_frame * frame_shift_ms
            value["end_ms"] = self.end_frame * frame_shift_ms
        return value


@dataclass(frozen=True, slots=True)
class WordSpan:
    """Frame range covering the target tokens belonging to one word."""

    word_id: str
    text: str | None
    start_token: int
    end_token: int
    start_frame: int
    end_frame: int
    token_log_score: float
    mean_token_log_probability: float

    def to_dict(self, frame_shift_ms: float | None = None) -> dict[str, object]:
        value: dict[str, object] = {
            "word_id": self.word_id,
            "text": self.text,
            "start_token": self.start_token,
            "end_token": self.end_token,
            "start_frame": self.start_frame,
            "end_frame": self.end_frame,
            "token_log_score": self.token_log_score,
            "mean_token_log_probability": self.mean_token_log_probability,
            "geometric_mean_token_probability": exp(
                self.mean_token_log_probability
            ),
        }
        if frame_shift_ms is not None:
            value["start_ms"] = self.start_frame * frame_shift_ms
            value["end_ms"] = self.end_frame * frame_shift_ms
        return value


@dataclass(frozen=True, slots=True)
class AlignmentResult:
    """The best complete CTC path and its derived token/word boundaries."""

    total_log_score: float
    frame_token_ids: tuple[int, ...]
    frame_state_indices: tuple[int, ...]
    token_spans: tuple[TokenSpan, ...]
    word_spans: tuple[WordSpan, ...]

    @property
    def frame_count(self) -> int:
        return len(self.frame_token_ids)

    @property
    def mean_frame_log_probability(self) -> float:
        return self.total_log_score / self.frame_count

    def to_dict(self, frame_shift_ms: float | None = None) -> dict[str, object]:
        return {
            "total_log_score": self.total_log_score,
            "mean_frame_log_probability": self.mean_frame_log_probability,
            "geometric_mean_frame_probability": exp(
                self.mean_frame_log_probability
            ),
            "frame_count": self.frame_count,
            "frame_token_ids": list(self.frame_token_ids),
            "frame_state_indices": list(self.frame_state_indices),
            "token_spans": [
                span.to_dict(frame_shift_ms) for span in self.token_spans
            ],
            "word_spans": [
                span.to_dict(frame_shift_ms) for span in self.word_spans
            ],
        }


def ctc_viterbi_align(
    log_probabilities: npt.ArrayLike,
    target_tokens: Sequence[int],
    blank_token_id: int,
    word_token_spans: Sequence[WordTokenSpan] = (),
) -> AlignmentResult:
    """Return the highest-scoring complete CTC alignment.

    Args:
        log_probabilities: Matrix shaped ``[acoustic_frames, vocabulary_size]``.
            Values must be log probabilities and therefore may not be positive.
            NaN and positive infinity are rejected; negative infinity is
            allowed for impossible emissions.
        target_tokens: The exact token sequence to align. It must not contain
            the CTC blank ID.
        blank_token_id: Vocabulary ID reserved for the CTC blank label.
        word_token_spans: Optional non-overlapping word intervals over the
            target sequence. Intervals use ``[start_token, end_token)``.

    Standard CTC transitions are used: stay, advance by one expanded state, or
    skip over a blank only when the current token differs from the previous
    target token. That last condition is what makes adjacent repeated tokens
    require an intervening blank frame.
    """

    scores = np.asarray(log_probabilities, dtype=np.float64)
    tokens = tuple(_coerce_token_id(token, "target token") for token in target_tokens)
    _validate_inputs(scores, tokens, blank_token_id, word_token_spans)

    frame_count, _ = scores.shape
    expanded = _expand_target(tokens, blank_token_id)
    state_count = len(expanded)

    dynamic = np.full((frame_count, state_count), -np.inf, dtype=np.float64)
    backpointers = np.full((frame_count, state_count), -1, dtype=np.int32)

    dynamic[0, 0] = scores[0, blank_token_id]
    if tokens:
        dynamic[0, 1] = scores[0, tokens[0]]

    for frame in range(1, frame_count):
        for state, label in enumerate(expanded):
            predecessors = [state]
            if state > 0:
                predecessors.append(state - 1)
            if (
                state > 1
                and state % 2 == 1
                and expanded[state] != expanded[state - 2]
            ):
                predecessors.append(state - 2)

            predecessor = max(
                predecessors,
                key=lambda candidate: (dynamic[frame - 1, candidate], candidate),
            )
            previous_score = dynamic[frame - 1, predecessor]
            if np.isneginf(previous_score):
                continue
            dynamic[frame, state] = previous_score + scores[frame, label]
            backpointers[frame, state] = predecessor

    final_candidates = [0] if not tokens else [state_count - 2, state_count - 1]
    final_state = max(
        final_candidates,
        key=lambda candidate: (dynamic[-1, candidate], candidate),
    )
    total_score = float(dynamic[-1, final_state])
    if np.isneginf(total_score):
        minimum_frames = len(tokens) + sum(
            left == right for left, right in zip(tokens, tokens[1:])
        )
        raise AlignmentError(
            "No complete CTC path exists for the supplied emissions and target "
            f"(minimum structural frame count: {minimum_frames})."
        )

    states = _backtrace(backpointers, final_state)
    frame_labels = tuple(expanded[state] for state in states)
    token_spans = _build_token_spans(scores, tokens, states)
    word_spans = _build_word_spans(token_spans, word_token_spans)

    return AlignmentResult(
        total_log_score=total_score,
        frame_token_ids=frame_labels,
        frame_state_indices=states,
        token_spans=token_spans,
        word_spans=word_spans,
    )


def _coerce_token_id(value: object, label: str) -> int:
    if isinstance(value, bool) or not isinstance(value, (int, np.integer)):
        raise AlignmentError(f"Every {label} must be an integer ID.")
    return int(value)


def _validate_inputs(
    scores: np.ndarray,
    tokens: tuple[int, ...],
    blank_token_id: int,
    word_token_spans: Sequence[WordTokenSpan],
) -> None:
    if scores.ndim != 2:
        raise AlignmentError(
            "log_probabilities must have shape [frames, vocabulary_size]."
        )
    frame_count, vocabulary_size = scores.shape
    if frame_count == 0 or vocabulary_size == 0:
        raise AlignmentError("The emission matrix must contain frames and labels.")
    if np.isnan(scores).any() or np.isposinf(scores).any():
        raise AlignmentError("Emissions may not contain NaN or positive infinity.")
    if np.any(scores > 1e-9):
        raise AlignmentError("Log probabilities may not be positive.")
    if isinstance(blank_token_id, bool) or not isinstance(
        blank_token_id, (int, np.integer)
    ):
        raise AlignmentError("blank_token_id must be an integer ID.")
    blank_token_id = int(blank_token_id)
    if not 0 <= blank_token_id < vocabulary_size:
        raise AlignmentError("blank_token_id is outside the emission vocabulary.")
    if any(token == blank_token_id for token in tokens):
        raise AlignmentError("The target sequence may not contain the CTC blank ID.")
    if any(token < 0 or token >= vocabulary_size for token in tokens):
        raise AlignmentError("A target token is outside the emission vocabulary.")

    previous_end = 0
    for span in word_token_spans:
        if span.start_token < previous_end:
            raise AlignmentError("Word token spans must be ordered and non-overlapping.")
        if not 0 <= span.start_token < span.end_token <= len(tokens):
            raise AlignmentError("A word token span is outside the target sequence.")
        previous_end = span.end_token


def _expand_target(tokens: tuple[int, ...], blank_token_id: int) -> tuple[int, ...]:
    expanded = [blank_token_id]
    for token in tokens:
        expanded.extend((token, blank_token_id))
    return tuple(expanded)


def _backtrace(backpointers: np.ndarray, final_state: int) -> tuple[int, ...]:
    frame_count = backpointers.shape[0]
    states = [final_state]
    for frame in range(frame_count - 1, 0, -1):
        predecessor = int(backpointers[frame, states[-1]])
        if predecessor < 0:
            raise AlignmentError("The Viterbi backtrace is incomplete.")
        states.append(predecessor)
    states.reverse()
    return tuple(states)


def _build_token_spans(
    scores: np.ndarray,
    tokens: tuple[int, ...],
    states: tuple[int, ...],
) -> tuple[TokenSpan, ...]:
    spans: list[TokenSpan] = []
    state_array = np.asarray(states)
    for token_index, token_id in enumerate(tokens):
        target_state = 2 * token_index + 1
        frames = np.flatnonzero(state_array == target_state)
        if frames.size == 0:
            raise AlignmentError("A completed path omitted a target token state.")
        start_frame = int(frames[0])
        end_frame = int(frames[-1]) + 1
        token_scores = scores[frames, token_id]
        log_score = float(np.sum(token_scores))
        spans.append(
            TokenSpan(
                token_index=token_index,
                token_id=token_id,
                start_frame=start_frame,
                end_frame=end_frame,
                log_score=log_score,
                mean_log_probability=log_score / len(frames),
            )
        )
    return tuple(spans)


def _build_word_spans(
    token_spans: tuple[TokenSpan, ...],
    word_token_spans: Sequence[WordTokenSpan],
) -> tuple[WordSpan, ...]:
    output: list[WordSpan] = []
    for word in word_token_spans:
        selected = token_spans[word.start_token : word.end_token]
        log_score = sum(span.log_score for span in selected)
        token_frame_count = sum(span.frame_count for span in selected)
        output.append(
            WordSpan(
                word_id=word.word_id,
                text=word.text,
                start_token=word.start_token,
                end_token=word.end_token,
                start_frame=selected[0].start_frame,
                end_frame=selected[-1].end_frame,
                token_log_score=log_score,
                mean_token_log_probability=log_score / token_frame_count,
            )
        )
    return tuple(output)
