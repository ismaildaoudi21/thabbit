"""Generate CTC log probabilities and optional forced alignment from audio."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Sequence

import numpy as np

from .audio import SAMPLE_RATE_HZ, load_audio
from .vocabulary import CtcVocabulary


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-infer",
        description="Run a trained checkpoint and save frame-level CTC emissions.",
    )
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--audio", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--device", choices=("auto", "cpu", "cuda"), default="auto")
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--alignment-output", type=Path)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    if (arguments.reference is None) != (arguments.alignment_output is None):
        parser.error("--reference and --alignment-output must be supplied together.")
    try:
        run_inference(
            arguments.model,
            arguments.audio,
            arguments.output,
            device_name=arguments.device,
            reference_path=arguments.reference,
            alignment_output=arguments.alignment_output,
        )
    except (OSError, RuntimeError, ValueError) as error:
        parser.error(str(error))
    return 0


def run_inference(
    model_path: str | Path,
    audio_path: str | Path,
    output_path: str | Path,
    *,
    device_name: str = "auto",
    reference_path: str | Path | None = None,
    alignment_output: str | Path | None = None,
) -> dict[str, object]:
    import torch
    from transformers import Wav2Vec2ForCTC, Wav2Vec2Processor

    model_dir = Path(model_path)
    vocabulary = CtcVocabulary.load(model_dir / "vocab.json")
    processor = Wav2Vec2Processor.from_pretrained(model_dir)
    model = Wav2Vec2ForCTC.from_pretrained(model_dir)
    device = _resolve_device(device_name, torch)
    model.to(device).eval()

    waveform = load_audio(audio_path)
    encoded = processor.feature_extractor(
        waveform,
        sampling_rate=SAMPLE_RATE_HZ,
        return_attention_mask=True,
        return_tensors="pt",
    )
    inputs = {
        "input_values": encoded.input_values.to(device),
        "attention_mask": encoded.attention_mask.to(device),
    }
    with torch.inference_mode():
        logits = model(**inputs).logits
        log_probabilities = logits.log_softmax(dim=-1)[0].cpu().numpy().astype(np.float32)
    greedy_ids = logits.argmax(dim=-1)[0].cpu().tolist()
    ratio = int(getattr(model.config, "inputs_to_logits_ratio", 320))
    frame_shift_ms = ratio * 1000 / SAMPLE_RATE_HZ

    destination = Path(output_path)
    destination.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(destination, log_probabilities=log_probabilities)
    payload: dict[str, object] = {
        "schema_version": 1,
        "model": str(model_dir.resolve()),
        "audio": str(Path(audio_path).resolve()),
        "emissions": str(destination.resolve()),
        "audio_duration_seconds": waveform.size / SAMPLE_RATE_HZ,
        "emission_frames": int(log_probabilities.shape[0]),
        "vocabulary_size": int(log_probabilities.shape[1]),
        "frame_shift_ms": frame_shift_ms,
        "greedy_token_ids": greedy_ids,
        "greedy_text": vocabulary.decode_ctc(greedy_ids),
    }
    metadata_path = destination.with_suffix(".json")
    metadata_path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    if reference_path is not None and alignment_output is not None:
        from ctc_alignment import ctc_viterbi_align
        from ctc_alignment.reference import load_reference

        reference = load_reference(reference_path)
        if reference.blank_token_id != vocabulary.blank_id:
            raise ValueError("Reference and model blank token IDs differ.")
        result = ctc_viterbi_align(
            log_probabilities,
            reference.target_tokens,
            reference.blank_token_id,
            reference.word_token_spans,
        )
        alignment_payload = {
            "schema_version": 1,
            "model": str(model_dir.resolve()),
            "audio": str(Path(audio_path).resolve()),
            "reference": str(Path(reference_path).resolve()),
            "frame_shift_ms": frame_shift_ms,
            "alignment": result.to_dict(frame_shift_ms),
        }
        alignment_destination = Path(alignment_output)
        alignment_destination.parent.mkdir(parents=True, exist_ok=True)
        alignment_destination.write_text(
            json.dumps(alignment_payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        payload["alignment"] = str(alignment_destination.resolve())
    return payload


def _resolve_device(name: str, torch: object) -> object:
    if name == "auto":
        name = "cuda" if torch.cuda.is_available() else "cpu"
    if name == "cuda" and not torch.cuda.is_available():
        raise ValueError("CUDA was requested but is not available.")
    return torch.device(name)


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
