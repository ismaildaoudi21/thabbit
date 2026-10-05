"""Audio decoding contract shared by training and inference."""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np

SAMPLE_RATE_HZ = 16_000


def load_audio(path: str | Path, target_sample_rate: int = SAMPLE_RATE_HZ) -> np.ndarray:
    """Decode, mix to mono, resample, and validate finite float32 audio."""

    import soundfile as sf
    from scipy.signal import resample_poly

    waveform, sample_rate = sf.read(Path(path), dtype="float32", always_2d=True)
    if waveform.shape[0] == 0:
        raise ValueError(f"Audio is empty: {path}.")
    mono = waveform.mean(axis=1, dtype=np.float32)
    if sample_rate != target_sample_rate:
        divisor = math.gcd(sample_rate, target_sample_rate)
        mono = resample_poly(
            mono,
            target_sample_rate // divisor,
            sample_rate // divisor,
        ).astype(np.float32, copy=False)
    if not np.isfinite(mono).all():
        raise ValueError(f"Audio contains NaN or infinity: {path}.")
    peak = float(np.max(np.abs(mono)))
    if peak > 1.001:
        raise ValueError(f"Decoded audio exceeds normalized PCM range: {path}.")
    return np.ascontiguousarray(mono, dtype=np.float32)
