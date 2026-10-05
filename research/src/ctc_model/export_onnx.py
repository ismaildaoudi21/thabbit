"""Export a trained Wav2Vec2 CTC checkpoint to validated ONNX."""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
from pathlib import Path
from typing import Sequence

import numpy as np

from .audio import SAMPLE_RATE_HZ


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-export",
        description="Export and numerically validate a Warsh CTC ONNX model.",
    )
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--opset", type=int, default=18)
    parser.add_argument("--quantize-int8", action="store_true")
    parser.add_argument("--atol", type=float, default=1e-3)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        export_model(
            arguments.model,
            arguments.output_dir,
            opset=arguments.opset,
            quantize_int8=arguments.quantize_int8,
            atol=arguments.atol,
        )
    except (OSError, RuntimeError, ValueError) as error:
        parser.error(str(error))
    return 0


def export_model(
    model_path: str | Path,
    output_dir: str | Path,
    *,
    opset: int = 18,
    quantize_int8: bool = False,
    atol: float = 1e-3,
) -> dict[str, object]:
    import onnx
    import onnxruntime as ort
    import torch
    from transformers import Wav2Vec2ForCTC

    source = Path(model_path).resolve()
    destination = Path(output_dir).resolve()
    destination.mkdir(parents=True, exist_ok=True)
    # Eager attention is required for a faithful legacy ONNX trace. SDPA uses
    # Python-side causal-mask decisions that become constants during tracing.
    model = Wav2Vec2ForCTC.from_pretrained(
        source,
        attn_implementation="eager",
    ).cpu().eval()
    folded_parametrizations = 0
    for module in model.modules():
        parametrizations = getattr(module, "parametrizations", None)
        if parametrizations is not None and "weight" in parametrizations:
            torch.nn.utils.parametrize.remove_parametrizations(
                module,
                "weight",
                leave_parametrized=True,
            )
            folded_parametrizations += 1

    class ExportWrapper(torch.nn.Module):
        def __init__(self, wrapped: object) -> None:
            super().__init__()
            self.wrapped = wrapped

        def forward(self, input_values: object) -> object:
            # Mobile inference uses one unpadded waveform at a time. Omitting the
            # padding mask also avoids tracing Python-side mask-shape decisions.
            return self.wrapped(input_values=input_values).logits

    wrapper = ExportWrapper(model).eval()
    generator = torch.Generator().manual_seed(42)
    input_values = torch.randn((1, SAMPLE_RATE_HZ), generator=generator)
    onnx_path = destination / "model.onnx"
    torch.onnx.export(
        wrapper,
        (input_values,),
        onnx_path,
        input_names=["input_values"],
        output_names=["logits"],
        dynamic_axes={
            "input_values": {0: "batch", 1: "audio_samples"},
            "logits": {0: "batch", 1: "emission_frames"},
        },
        opset_version=opset,
        do_constant_folding=True,
        dynamo=False,
    )
    onnx.checker.check_model(onnx.load(onnx_path, load_external_data=False))
    exported_path = onnx_path
    quantization_status = "none"
    if quantize_int8:
        from onnxruntime.quantization import QuantType, quantize_dynamic

        quantized_path = destination / "model.int8.onnx"
        quantize_dynamic(
            onnx_path,
            quantized_path,
            weight_type=QuantType.QInt8,
            per_channel=True,
            nodes_to_exclude=["/wrapped/lm_head/MatMul"],
        )
        onnx.checker.check_model(
            onnx.load(quantized_path, load_external_data=False)
        )
        exported_path = quantized_path
        quantization_status = (
            "dynamic_per_channel_int8_with_fp32_ctc_head_unvalidated_for_accuracy"
        )

    session = ort.InferenceSession(str(exported_path), providers=["CPUExecutionProvider"])
    wrapper.eval()
    parity_errors: dict[str, float] = {}
    parity_generator = torch.Generator().manual_seed(123)
    for sample_count in (8_000, 16_000, 48_000):
        parity_input = torch.randn((1, sample_count), generator=parity_generator)
        with torch.inference_mode():
            expected = wrapper(parity_input).numpy()
        actual = session.run(
            [session.get_outputs()[0].name],
            {"input_values": parity_input.numpy()},
        )[0]
        if expected.shape != actual.shape:
            raise RuntimeError(
                f"ONNX output shape mismatch at {sample_count} samples: "
                f"PyTorch {expected.shape}, ONNX {actual.shape}."
            )
        parity_errors[str(sample_count)] = float(np.max(np.abs(expected - actual)))
    max_absolute_error = max(parity_errors.values())
    if not quantize_int8 and max_absolute_error > atol:
        raise RuntimeError(
            f"ONNX parity failed: max absolute error {max_absolute_error} > {atol}."
        )

    for name in (
        "vocab.json",
        "preprocessor_config.json",
        "tokenizer_config.json",
        "special_tokens_map.json",
        "model_manifest.json",
    ):
        candidate = source / name
        if candidate.is_file():
            shutil.copy2(candidate, destination / name)

    ratio = int(getattr(model.config, "inputs_to_logits_ratio", 320))
    report = {
        "schema_version": 1,
        "source_model": str(source),
        "model_file": exported_path.name,
        "model_sha256": _sha256(exported_path),
        "runtime": "onnxruntime",
        "opset": opset,
        "folded_weight_parametrizations": folded_parametrizations,
        "quantization": quantization_status,
        "sample_rate_hz": SAMPLE_RATE_HZ,
        "input_names": [item.name for item in session.get_inputs()],
        "output_names": [item.name for item in session.get_outputs()],
        "inputs_to_logits_ratio": ratio,
        "emission_frame_shift_ms": ratio * 1000 / SAMPLE_RATE_HZ,
        "parity_max_absolute_error": max_absolute_error,
        "parity_absolute_error_by_audio_samples": parity_errors,
        "parity_tolerance": None if quantize_int8 else atol,
        "accuracy_status": "requires_full_held_out_alignment_evaluation_after_export",
    }
    (destination / "export_report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return report


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
