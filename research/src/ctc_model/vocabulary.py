"""Versioned character vocabulary and deterministic CTC decoding."""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable, Sequence

from .normalization import NORMALIZATION_VERSION, canonicalize_transcript

BLANK_TOKEN = "<pad>"
UNKNOWN_TOKEN = "<unk>"
WORD_DELIMITER_TOKEN = "|"


@dataclass(frozen=True, slots=True)
class CtcVocabulary:
    token_to_id: dict[str, int]
    normalization_version: str = NORMALIZATION_VERSION

    def __post_init__(self) -> None:
        ids = sorted(self.token_to_id.values())
        if ids != list(range(len(ids))):
            raise ValueError("Vocabulary IDs must be unique and contiguous from zero.")
        required = {BLANK_TOKEN: 0, UNKNOWN_TOKEN: 1, WORD_DELIMITER_TOKEN: 2}
        for token, token_id in required.items():
            if self.token_to_id.get(token) != token_id:
                raise ValueError(f"Vocabulary must map {token!r} to ID {token_id}.")
        if " " in self.token_to_id:
            raise ValueError("Use the word-delimiter token instead of a space token.")

    @classmethod
    def build(cls, transcripts: Iterable[str]) -> "CtcVocabulary":
        characters: set[str] = set()
        found = False
        for transcript in transcripts:
            found = True
            characters.update(canonicalize_transcript(transcript).replace(" ", ""))
        if not found:
            raise ValueError("Cannot build a vocabulary without transcripts.")
        reserved = {BLANK_TOKEN, UNKNOWN_TOKEN, WORD_DELIMITER_TOKEN}
        if characters & reserved:
            raise ValueError("Transcript contains a reserved vocabulary token.")
        mapping = {BLANK_TOKEN: 0, UNKNOWN_TOKEN: 1, WORD_DELIMITER_TOKEN: 2}
        for character in sorted(characters, key=ord):
            mapping[character] = len(mapping)
        return cls(mapping)

    @classmethod
    def load(cls, path: str | Path) -> "CtcVocabulary":
        source = Path(path)
        try:
            raw = json.loads(source.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as error:
            raise ValueError(f"Could not read vocabulary: {error}") from error
        if not isinstance(raw, dict) or not all(
            isinstance(token, str)
            and isinstance(token_id, int)
            and not isinstance(token_id, bool)
            for token, token_id in raw.items()
        ):
            raise ValueError("Vocabulary JSON must map strings to integer IDs.")
        return cls({str(token): int(token_id) for token, token_id in raw.items()})

    @property
    def blank_id(self) -> int:
        return self.token_to_id[BLANK_TOKEN]

    @property
    def delimiter_id(self) -> int:
        return self.token_to_id[WORD_DELIMITER_TOKEN]

    @property
    def tokens(self) -> tuple[str, ...]:
        ordered = sorted(self.token_to_id.items(), key=lambda item: item[1])
        return tuple(token for token, _ in ordered)

    def encode(self, transcript: str) -> list[int]:
        text = canonicalize_transcript(transcript).replace(" ", WORD_DELIMITER_TOKEN)
        unknown = sorted({character for character in text if character not in self.token_to_id})
        if unknown:
            raise ValueError(f"Transcript contains tokens outside vocabulary: {unknown!r}.")
        return [self.token_to_id[character] for character in text]

    def decode_labels(self, token_ids: Iterable[int]) -> str:
        tokens = self.tokens
        decoded: list[str] = []
        for token_id in token_ids:
            if token_id < 0 or token_id >= len(tokens):
                raise ValueError(f"Token ID outside vocabulary: {token_id}.")
            if token_id == self.blank_id:
                continue
            decoded.append(tokens[token_id])
        return "".join(decoded).replace(WORD_DELIMITER_TOKEN, " ").strip()

    def decode_ctc(self, token_ids: Sequence[int]) -> str:
        collapsed: list[int] = []
        previous: int | None = None
        for token_id in token_ids:
            if token_id != previous and token_id != self.blank_id:
                collapsed.append(token_id)
            previous = token_id
        return self.decode_labels(collapsed)

    def save(self, path: str | Path) -> None:
        destination = Path(path)
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(
            json.dumps(self.token_to_id, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
