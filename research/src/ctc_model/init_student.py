"""Initialize a compact Wav2Vec2 CTC student from a trained teacher."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
from copy import deepcopy
from pathlib import Path
from typing import Sequence


_ENCODER_LAYER = re.compile(r"^(wav2vec2\.encoder\.layers\.)(\d+)(\..+)$")


def select_teacher_layers(source_layers: int, student_layers: int) -> tuple[int, ...]:
    """Select the final layer of each equal-depth teacher block."""
    if source_layers <= 0 or student_layers <= 0:
        raise ValueError("Layer counts must be positive.")
    if student_layers > source_layers:
        raise ValueError("Student cannot have more encoder layers than its teacher.")
    return tuple(
        ((index + 1) * source_layers // student_layers) - 1
        for index in range(student_layers)
    )


def initialize_student(
    teacher_path: str | Path,
    output_dir: str | Path,
    *,
    student_layers: int,
) -> dict[str, object]:
    import torch
    from transformers import AutoProcessor, Wav2Vec2ForCTC

    source = Path(teacher_path).resolve()
    destination = Path(output_dir).resolve()
    if not source.is_dir():
        raise ValueError(f"Teacher checkpoint does not exist: {source}")
    destination.mkdir(parents=True, exist_ok=True)

    teacher = Wav2Vec2ForCTC.from_pretrained(source).cpu().eval()
    source_layers = len(teacher.wav2vec2.encoder.layers)
    selected_layers = select_teacher_layers(source_layers, student_layers)
    student_config = deepcopy(teacher.config)
    student_config.num_hidden_layers = student_layers
    student = Wav2Vec2ForCTC(student_config).cpu()

    teacher_state = teacher.state_dict()
    mapped_state: dict[str, object] = {}
    for student_key in student.state_dict():
        match = _ENCODER_LAYER.match(student_key)
        teacher_key = student_key
        if match:
            student_index = int(match.group(2))
            teacher_key = (
                f"{match.group(1)}{selected_layers[student_index]}{match.group(3)}"
            )
        if teacher_key not in teacher_state:
            raise RuntimeError(
                f"Could not initialize student tensor {student_key!r} "
                f"from teacher tensor {teacher_key!r}."
            )
        mapped_state[student_key] = teacher_state[teacher_key].detach().clone()
    student.load_state_dict(mapped_state, strict=True)
    student.save_pretrained(destination, safe_serialization=True)
    AutoProcessor.from_pretrained(source).save_pretrained(destination)

    teacher_parameters = sum(parameter.numel() for parameter in teacher.parameters())
    student_parameters = sum(parameter.numel() for parameter in student.parameters())
    weights = destination / "model.safetensors"
    report: dict[str, object] = {
        "schema_version": 1,
        "status": "compact_student_initialized_from_experimental_teacher",
        "teacher": str(source),
        "teacher_encoder_layers": source_layers,
        "student_encoder_layers": student_layers,
        "selected_teacher_layers": list(selected_layers),
        "teacher_parameters": teacher_parameters,
        "student_parameters": student_parameters,
        "parameter_ratio": student_parameters / teacher_parameters,
        "weights_bytes": weights.stat().st_size,
        "weights_sha256": _sha256(weights),
        "accuracy_status": "requires_distillation_and_held_out_evaluation",
        "not_for_quran_guidance": True,
    }
    (destination / "student_initialization_report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    source_manifest = source / "model_manifest.json"
    if source_manifest.is_file():
        manifest = json.loads(source_manifest.read_text(encoding="utf-8"))
        manifest.update(
            {
                "status": report["status"],
                "weights_sha256": report["weights_sha256"],
                "teacher": str(source),
                "teacher_encoder_layers": source_layers,
                "student_encoder_layers": student_layers,
                "selected_teacher_layers": list(selected_layers),
                "accuracy_status": report["accuracy_status"],
                "not_for_quran_guidance": True,
            }
        )
        (destination / "model_manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    del teacher, student, teacher_state, mapped_state
    if torch.cuda.is_available():
        torch.cuda.empty_cache()
    return report


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="warsh-ctc-init-student")
    parser.add_argument("--teacher", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--student-layers", required=True, type=int)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        report = initialize_student(
            arguments.teacher,
            arguments.output_dir,
            student_layers=arguments.student_layers,
        )
    except (OSError, RuntimeError, ValueError) as error:
        parser.error(str(error))
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


def entrypoint() -> None:
    raise SystemExit(main())


if __name__ == "__main__":
    entrypoint()
