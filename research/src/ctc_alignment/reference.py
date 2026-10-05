"""Reference JSON loading and deterministic token/word mapping."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Mapping, Sequence

from .aligner import AlignmentError, WordTokenSpan


@dataclass(frozen=True, slots=True)
class ReferenceSequence:
    blank_token_id: int
    target_tokens: tuple[int, ...]
    word_token_spans: tuple[WordTokenSpan, ...]
    vocabulary: tuple[str, ...] | None


def load_reference(path: str | Path) -> ReferenceSequence:
    """Load a versioned reference JSON file used by the alignment CLI.

    Each word should provide explicit ``tokens`` for production experiments.
    For character baselines, ``normalized`` may be used instead and each Unicode
    code point is looked up in the top-level vocabulary.
    """

    source_path = Path(path)
    try:
        data = json.loads(source_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        raise AlignmentError(f"Could not read reference JSON: {error}") from error
    if not isinstance(data, dict):
        raise AlignmentError("Reference JSON must contain an object at its root.")

    vocabulary, token_to_id = _load_vocabulary(data.get("vocabulary"))
    blank_token_id = _integer(data.get("blank_token_id"), "blank_token_id")
    words = data.get("words")
    if not isinstance(words, list) or not words:
        raise AlignmentError("Reference JSON must contain a non-empty words list.")

    separator_value = data.get("word_separator_token")
    separator_id = (
        _resolve_token(separator_value, token_to_id)
        if separator_value is not None
        else None
    )

    target: list[int] = []
    spans: list[WordTokenSpan] = []
    for index, raw_word in enumerate(words):
        if not isinstance(raw_word, dict):
            raise AlignmentError("Every reference word must be a JSON object.")
        word_id = raw_word.get("id")
        if not isinstance(word_id, str) or not word_id:
            raise AlignmentError("Every reference word needs a non-empty string ID.")
        word_tokens = _load_word_tokens(raw_word, token_to_id)
        start = len(target)
        target.extend(word_tokens)
        if separator_id is not None and index < len(words) - 1:
            target.append(separator_id)
        spans.append(
            WordTokenSpan(
                word_id=word_id,
                text=_optional_string(raw_word.get("display")),
                start_token=start,
                end_token=len(target),
            )
        )

    return ReferenceSequence(
        blank_token_id=blank_token_id,
        target_tokens=tuple(target),
        word_token_spans=tuple(spans),
        vocabulary=vocabulary,
    )


def _load_vocabulary(value: object) -> tuple[tuple[str, ...] | None, dict[str, int]]:
    if value is None:
        return None, {}
    if isinstance(value, list) and all(isinstance(token, str) for token in value):
        vocabulary = tuple(value)
        if len(set(vocabulary)) != len(vocabulary):
            raise AlignmentError("Vocabulary entries must be unique.")
        return vocabulary, {token: index for index, token in enumerate(vocabulary)}
    if isinstance(value, dict) and all(
        isinstance(token, str)
        and isinstance(token_id, int)
        and not isinstance(token_id, bool)
        for token, token_id in value.items()
    ):
        ids = list(value.values())
        if len(set(ids)) != len(ids):
            raise AlignmentError("Vocabulary IDs must be unique.")
        return None, {str(token): int(token_id) for token, token_id in value.items()}
    raise AlignmentError("vocabulary must be a string list or token-to-ID object.")


def _load_word_tokens(word: Mapping[str, Any], token_to_id: Mapping[str, int]) -> list[int]:
    explicit = word.get("tokens")
    if isinstance(explicit, list) and explicit:
        return [_resolve_token(token, token_to_id) for token in explicit]
    normalized = word.get("normalized")
    if not isinstance(normalized, str) or not normalized:
        raise AlignmentError("Each word needs non-empty tokens or normalized text.")
    if not token_to_id:
        raise AlignmentError(
            "Character tokenization requires a top-level vocabulary mapping."
        )
    return [_resolve_token(character, token_to_id) for character in normalized]


def _resolve_token(value: object, token_to_id: Mapping[str, int]) -> int:
    if isinstance(value, bool):
        raise AlignmentError("Boolean values are not valid token IDs.")
    if isinstance(value, int):
        return value
    if isinstance(value, str) and value in token_to_id:
        return token_to_id[value]
    raise AlignmentError(f"Unknown reference token: {value!r}.")


def _integer(value: object, field: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise AlignmentError(f"{field} must be an integer.")
    return value


def _optional_string(value: object) -> str | None:
    return value if isinstance(value, str) else None
