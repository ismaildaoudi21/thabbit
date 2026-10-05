"""PyTorch dataset and dynamic CTC batch padding."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Sequence

from .audio import SAMPLE_RATE_HZ, load_audio
from .manifest import ManifestRow
from .vocabulary import CtcVocabulary


class WarshAudioDataset:
    def __init__(
        self,
        rows: Sequence[ManifestRow],
        vocabulary: CtcVocabulary,
        *,
        min_audio_seconds: float,
        max_audio_seconds: float,
    ) -> None:
        self.rows = tuple(rows)
        self.vocabulary = vocabulary
        self.min_samples = round(min_audio_seconds * SAMPLE_RATE_HZ)
        self.max_samples = round(max_audio_seconds * SAMPLE_RATE_HZ)

    def __len__(self) -> int:
        return len(self.rows)

    def __getitem__(self, index: int) -> dict[str, Any]:
        row = self.rows[index]
        waveform = load_audio(row.audio_path)
        if not self.min_samples <= waveform.size <= self.max_samples:
            duration = waveform.size / SAMPLE_RATE_HZ
            raise ValueError(
                f"Recording {row.id!r} duration {duration:.2f}s is outside the "
                f"configured range. Do not crop audio without changing its transcript."
            )
        return {
            "id": row.id,
            "input_values": waveform,
            "labels": self.vocabulary.encode(row.text),
            "text": row.text,
        }


@dataclass(slots=True)
class CtcBatchCollator:
    feature_extractor: Any

    def __call__(self, examples: list[dict[str, Any]]) -> dict[str, Any]:
        import torch

        inputs = [example["input_values"] for example in examples]
        encoded = self.feature_extractor(
            inputs,
            sampling_rate=SAMPLE_RATE_HZ,
            padding=True,
            return_attention_mask=True,
            return_tensors="pt",
        )
        max_labels = max(len(example["labels"]) for example in examples)
        labels = torch.full((len(examples), max_labels), -100, dtype=torch.long)
        for row_index, example in enumerate(examples):
            values = torch.tensor(example["labels"], dtype=torch.long)
            labels[row_index, : values.numel()] = values
        return {
            "input_values": encoded.input_values,
            "attention_mask": encoded.attention_mask,
            "labels": labels,
            "ids": [example["id"] for example in examples],
            "texts": [example["text"] for example in examples],
        }
