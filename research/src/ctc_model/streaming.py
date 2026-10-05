"""Windowed inference helpers for mobile-style CTC recognition."""

from __future__ import annotations


def window_starts(total_samples: int, window_samples: int, hop_samples: int) -> tuple[int, ...]:
    if total_samples <= 0 or window_samples <= 0 or hop_samples <= 0:
        raise ValueError("Sample and window sizes must be positive.")
    if hop_samples > window_samples:
        raise ValueError("Hop cannot exceed the inference window.")
    if total_samples <= window_samples:
        return (0,)
    starts = list(range(0, total_samples - window_samples + 1, hop_samples))
    final_start = total_samples - window_samples
    if starts[-1] != final_start:
        starts.append(final_start)
    return tuple(starts)


def merge_word_hypotheses(accumulated: str, current: str) -> str:
    """Merge overlapping decoded windows using their longest exact word overlap."""
    left = accumulated.split()
    right = current.split()
    if not left:
        return " ".join(right)
    if not right:
        return " ".join(left)
    overlap = 0
    for size in range(1, min(len(left), len(right)) + 1):
        if left[-size:] == right[:size]:
            overlap = size
    return " ".join(left + right[overlap:])
