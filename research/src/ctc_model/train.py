"""Fine-tune an Arabic Wav2Vec2/XLSR encoder for Warsh character CTC."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Sequence

import numpy as np

from .audio import SAMPLE_RATE_HZ
from .dataset import CtcBatchCollator, WarshAudioDataset
from .manifest import ManifestRow, load_manifest, validate_splits
from .normalization import NORMALIZATION_VERSION
from .vocabulary import (
    BLANK_TOKEN,
    UNKNOWN_TOKEN,
    WORD_DELIMITER_TOKEN,
    CtcVocabulary,
)


@dataclass(frozen=True, slots=True)
class TrainConfig:
    manifest: Path
    vocabulary: Path
    output_dir: Path
    base_model: str
    base_model_revision: str
    seed: int = 42
    epochs: int = 20
    train_batch_size: int = 2
    eval_batch_size: int = 2
    gradient_accumulation_steps: int = 8
    learning_rate: float = 3e-5
    weight_decay: float = 0.01
    warmup_ratio: float = 0.1
    max_grad_norm: float = 1.0
    min_audio_seconds: float = 0.25
    max_audio_seconds: float = 40.0
    freeze_feature_encoder: bool = True
    gradient_checkpointing: bool = True
    precision: str = "fp16"
    num_workers: int = 0
    early_stopping_patience: int = 4
    allow_unverified_experimental: bool = False
    transfer_base_ctc_head: bool = True
    distillation_teacher: Path | None = None
    distillation_ctc_weight: float = 1.0
    distillation_temperature: float = 2.0

    @classmethod
    def load(cls, path: str | Path) -> "TrainConfig":
        config_path = Path(path).resolve()
        try:
            raw = json.loads(config_path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as error:
            raise ValueError(f"Could not read training config: {error}") from error
        if not isinstance(raw, dict):
            raise ValueError("Training config must be a JSON object.")
        base = config_path.parent
        for key in ("manifest", "vocabulary", "output_dir"):
            value = raw.get(key)
            if not isinstance(value, str) or not value:
                raise ValueError(f"Training config needs string {key!r}.")
            candidate = Path(value)
            raw[key] = candidate if candidate.is_absolute() else (base / candidate).resolve()
        teacher = raw.get("distillation_teacher")
        if teacher is not None:
            if not isinstance(teacher, str) or not teacher:
                raise ValueError("distillation_teacher must be a non-empty path string.")
            candidate = Path(teacher)
            raw["distillation_teacher"] = (
                candidate if candidate.is_absolute() else (base / candidate).resolve()
            )
        try:
            config = cls(**raw)
        except TypeError as error:
            raise ValueError(f"Invalid training config fields: {error}") from error
        config.validate()
        return config

    def validate(self) -> None:
        if self.precision not in {"fp32", "fp16", "bf16"}:
            raise ValueError("precision must be fp32, fp16, or bf16.")
        positive = {
            "epochs": self.epochs,
            "train_batch_size": self.train_batch_size,
            "eval_batch_size": self.eval_batch_size,
            "gradient_accumulation_steps": self.gradient_accumulation_steps,
            "learning_rate": self.learning_rate,
            "max_grad_norm": self.max_grad_norm,
            "max_audio_seconds": self.max_audio_seconds,
            "early_stopping_patience": self.early_stopping_patience,
        }
        invalid = [name for name, value in positive.items() if value <= 0]
        if invalid:
            raise ValueError(f"Training values must be positive: {', '.join(invalid)}.")
        if not 0 <= self.warmup_ratio < 1:
            raise ValueError("warmup_ratio must be in [0, 1).")
        if self.min_audio_seconds < 0 or self.min_audio_seconds >= self.max_audio_seconds:
            raise ValueError("Audio duration bounds are invalid.")
        if not 0 < self.distillation_ctc_weight <= 1:
            raise ValueError("distillation_ctc_weight must be in (0, 1].")
        if self.distillation_temperature <= 0:
            raise ValueError("distillation_temperature must be positive.")
        if self.distillation_ctc_weight < 1 and self.distillation_teacher is None:
            raise ValueError(
                "distillation_teacher is required when distillation_ctc_weight < 1."
            )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="warsh-ctc-train",
        description="Fine-tune a Wav2Vec2 CTC model on licensed Warsh audio.",
    )
    parser.add_argument("--config", required=True, type=Path)
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    parser = build_parser()
    arguments = parser.parse_args(argv)
    try:
        train(TrainConfig.load(arguments.config))
    except (OSError, RuntimeError, ValueError) as error:
        parser.error(str(error))
    return 0


def train(config: TrainConfig) -> dict[str, float]:
    import torch
    from jiwer import cer
    from torch.utils.data import DataLoader
    from transformers import (
        Wav2Vec2CTCTokenizer,
        Wav2Vec2FeatureExtractor,
        Wav2Vec2ForCTC,
        Wav2Vec2Processor,
        get_linear_schedule_with_warmup,
    )

    _set_seed(config.seed, torch)
    rows = load_manifest(
        config.manifest,
        require_verified=not config.allow_unverified_experimental,
    )
    validate_splits(rows)
    vocabulary = CtcVocabulary.load(config.vocabulary)
    split_rows = {
        split: tuple(row for row in rows if row.split == split)
        for split in ("train", "validation", "test")
    }

    feature_extractor = Wav2Vec2FeatureExtractor.from_pretrained(
        config.base_model,
        revision=config.base_model_revision,
        sampling_rate=SAMPLE_RATE_HZ,
        return_attention_mask=True,
        do_normalize=True,
    )
    tokenizer = Wav2Vec2CTCTokenizer(
        str(config.vocabulary),
        unk_token=UNKNOWN_TOKEN,
        pad_token=BLANK_TOKEN,
        word_delimiter_token=WORD_DELIMITER_TOKEN,
        bos_token=None,
        eos_token=None,
    )
    processor = Wav2Vec2Processor(
        feature_extractor=feature_extractor,
        tokenizer=tokenizer,
    )
    model = Wav2Vec2ForCTC.from_pretrained(
        config.base_model,
        revision=config.base_model_revision,
        ctc_loss_reduction="mean",
        ctc_zero_infinity=True,
    )
    transferred_tokens = 0
    if config.transfer_base_ctc_head:
        base_tokenizer = Wav2Vec2CTCTokenizer.from_pretrained(
            config.base_model,
            revision=config.base_model_revision,
        )
        transferred_tokens = _replace_ctc_head_with_token_transfer(
            model,
            vocabulary,
            base_tokenizer.get_vocab(),
            torch,
        )
    elif model.lm_head.out_features != len(vocabulary.token_to_id):
        model.lm_head = torch.nn.Linear(
            model.lm_head.in_features,
            len(vocabulary.token_to_id),
        )
        model._init_weights(model.lm_head)
    model.config.vocab_size = len(vocabulary.token_to_id)
    model.config.pad_token_id = vocabulary.blank_id
    if config.freeze_feature_encoder:
        if hasattr(model, "freeze_feature_encoder"):
            model.freeze_feature_encoder()
        else:
            model.wav2vec2.feature_extractor._freeze_parameters()
    if config.gradient_checkpointing:
        model.gradient_checkpointing_enable()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    if config.precision != "fp32" and device.type != "cuda":
        raise ValueError(
            f"precision={config.precision} requires CUDA; use fp32 on {device.type}."
        )
    model.to(device)
    teacher_model = None
    if config.distillation_teacher is not None:
        teacher_model = Wav2Vec2ForCTC.from_pretrained(
            config.distillation_teacher,
            attn_implementation="eager",
        ).to(device)
        teacher_model.eval()
        teacher_model.requires_grad_(False)
        if teacher_model.lm_head.out_features != model.lm_head.out_features:
            raise ValueError(
                "Teacher and student vocabularies have different output dimensions."
            )

    collator = CtcBatchCollator(feature_extractor)
    train_loader = _make_loader(
        split_rows["train"], config, vocabulary, collator, DataLoader, train=True
    )
    validation_loader = _make_loader(
        split_rows["validation"],
        config,
        vocabulary,
        collator,
        DataLoader,
        train=False,
    )
    test_loader = _make_loader(
        split_rows["test"], config, vocabulary, collator, DataLoader, train=False
    )

    optimizer = torch.optim.AdamW(
        (parameter for parameter in model.parameters() if parameter.requires_grad),
        lr=config.learning_rate,
        weight_decay=config.weight_decay,
    )
    update_steps_per_epoch = math.ceil(
        len(train_loader) / config.gradient_accumulation_steps
    )
    total_steps = update_steps_per_epoch * config.epochs
    warmup_steps = round(total_steps * config.warmup_ratio)
    scheduler = get_linear_schedule_with_warmup(
        optimizer,
        num_warmup_steps=warmup_steps,
        num_training_steps=total_steps,
    )

    config.output_dir.mkdir(parents=True, exist_ok=True)
    (config.output_dir / "resolved_config.json").write_text(
        json.dumps(_serializable_config(config), ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    (config.output_dir / "initialization_report.json").write_text(
        json.dumps(
            {
                "transfer_base_ctc_head": config.transfer_base_ctc_head,
                "transferred_tokens": transferred_tokens,
                "target_vocabulary_size": len(vocabulary.token_to_id),
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    metrics_path = config.output_dir / "metrics.jsonl"
    best_dir = config.output_dir / "best"
    best_cer = math.inf
    epochs_without_improvement = 0
    global_step = 0
    use_fp16 = config.precision == "fp16"
    amp_dtype = torch.float16 if use_fp16 else torch.bfloat16
    scaler = torch.amp.GradScaler("cuda", enabled=use_fp16)

    for epoch in range(1, config.epochs + 1):
        model.train()
        optimizer.zero_grad(set_to_none=True)
        train_loss = 0.0
        train_ctc_loss = 0.0
        train_distillation_loss = 0.0
        for batch_index, batch in enumerate(train_loader, start=1):
            model_inputs = _model_inputs(batch, device)
            with torch.autocast(
                device_type=device.type,
                dtype=amp_dtype,
                enabled=config.precision != "fp32",
            ):
                output = model(**model_inputs)
                ctc_loss = output.loss
                distillation_loss = torch.zeros((), device=device)
                if teacher_model is not None and config.distillation_ctc_weight < 1:
                    # Keep the frozen teacher in FP32. On Blackwell, the large
                    # XLSR teacher can emit non-finite logits under FP16
                    # autocast even when the smaller student's CTC loss is
                    # finite. Stable targets matter more than teacher speed.
                    with torch.no_grad(), torch.autocast(
                        device_type=device.type,
                        enabled=False,
                    ):
                        teacher_output = teacher_model(
                            input_values=model_inputs["input_values"],
                            attention_mask=model_inputs["attention_mask"],
                        )
                    distillation_loss = _distillation_loss(
                        output.logits,
                        teacher_output.logits,
                        model_inputs["attention_mask"],
                        model,
                        config.distillation_temperature,
                        torch,
                    )
                loss = (
                    config.distillation_ctc_weight * ctc_loss
                    + (1 - config.distillation_ctc_weight) * distillation_loss
                )
                scaled_loss = loss / config.gradient_accumulation_steps
            scaler.scale(scaled_loss).backward()
            train_loss += float(loss.detach().cpu())
            train_ctc_loss += float(ctc_loss.detach().cpu())
            train_distillation_loss += float(distillation_loss.detach().cpu())
            should_step = (
                batch_index % config.gradient_accumulation_steps == 0
                or batch_index == len(train_loader)
            )
            if should_step:
                scaler.unscale_(optimizer)
                torch.nn.utils.clip_grad_norm_(model.parameters(), config.max_grad_norm)
                scale_before = scaler.get_scale()
                scaler.step(optimizer)
                scaler.update()
                optimizer_ran = scaler.get_scale() >= scale_before
                if optimizer_ran:
                    scheduler.step()
                    global_step += 1
                optimizer.zero_grad(set_to_none=True)

        validation = _evaluate(
            model,
            validation_loader,
            vocabulary,
            device,
            config.precision,
            cer,
            torch,
        )
        epoch_metrics = {
            "epoch": epoch,
            "global_step": global_step,
            "train_loss": train_loss / len(train_loader),
            "train_ctc_loss": train_ctc_loss / len(train_loader),
            "train_distillation_loss": train_distillation_loss / len(train_loader),
            "validation_loss": validation["loss"],
            "validation_cer": validation["cer"],
            "learning_rate": scheduler.get_last_lr()[0],
        }
        with metrics_path.open("a", encoding="utf-8") as stream:
            stream.write(json.dumps(epoch_metrics, ensure_ascii=False) + "\n")
        print(json.dumps(epoch_metrics, ensure_ascii=False), flush=True)

        if validation["cer"] < best_cer:
            best_cer = validation["cer"]
            epochs_without_improvement = 0
            model.save_pretrained(best_dir, safe_serialization=True)
            processor.save_pretrained(best_dir)
            vocabulary.save(best_dir / "vocab.json")
        else:
            epochs_without_improvement += 1
            if epochs_without_improvement >= config.early_stopping_patience:
                break

    if not best_dir.is_dir():
        raise RuntimeError("Training did not produce a best checkpoint.")
    best_model = Wav2Vec2ForCTC.from_pretrained(best_dir).to(device)
    test = _evaluate(
        best_model,
        test_loader,
        vocabulary,
        device,
        config.precision,
        cer,
        torch,
    )
    final_metrics = {
        "best_validation_cer": best_cer,
        "test_loss": test["loss"],
        "test_cer": test["cer"],
    }
    (config.output_dir / "final_metrics.json").write_text(
        json.dumps(final_metrics, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    _write_model_manifest(best_model, vocabulary, config, best_dir)
    return final_metrics


def _make_loader(
    rows: Sequence[ManifestRow],
    config: TrainConfig,
    vocabulary: CtcVocabulary,
    collator: CtcBatchCollator,
    data_loader_class: Any,
    *,
    train: bool,
) -> Any:
    dataset = WarshAudioDataset(
        rows,
        vocabulary,
        min_audio_seconds=config.min_audio_seconds,
        max_audio_seconds=config.max_audio_seconds,
    )
    return data_loader_class(
        dataset,
        batch_size=config.train_batch_size if train else config.eval_batch_size,
        shuffle=train,
        num_workers=config.num_workers,
        collate_fn=collator,
        pin_memory=True,
    )


def _model_inputs(batch: dict[str, Any], device: Any) -> dict[str, Any]:
    return {
        "input_values": batch["input_values"].to(device, non_blocking=True),
        "attention_mask": batch["attention_mask"].to(device, non_blocking=True),
        "labels": batch["labels"].to(device, non_blocking=True),
    }


def _replace_ctc_head_with_token_transfer(
    model: Any,
    vocabulary: CtcVocabulary,
    source_vocabulary: dict[str, int],
    torch: Any,
) -> int:
    old_head = model.lm_head
    new_head = torch.nn.Linear(old_head.in_features, len(vocabulary.token_to_id))
    model._init_weights(new_head)
    transferred = 0
    with torch.no_grad():
        for token, target_id in vocabulary.token_to_id.items():
            source_id = source_vocabulary.get(token)
            if source_id is None or source_id >= old_head.out_features:
                continue
            new_head.weight[target_id].copy_(old_head.weight[source_id])
            new_head.bias[target_id].copy_(old_head.bias[source_id])
            transferred += 1
    model.lm_head = new_head
    return transferred


def _evaluate(
    model: Any,
    loader: Any,
    vocabulary: CtcVocabulary,
    device: Any,
    precision: str,
    cer_function: Any,
    torch: Any,
) -> dict[str, float]:
    model.eval()
    losses: list[float] = []
    predictions: list[str] = []
    references: list[str] = []
    dtype = torch.float16 if precision == "fp16" else torch.bfloat16
    with torch.inference_mode():
        for batch in loader:
            inputs = _model_inputs(batch, device)
            with torch.autocast(
                device_type=device.type,
                dtype=dtype,
                enabled=precision != "fp32",
            ):
                output = model(**inputs)
            losses.append(float(output.loss.detach().cpu()))
            predicted_ids = output.logits.argmax(dim=-1).detach().cpu().tolist()
            label_ids = batch["labels"].tolist()
            predictions.extend(vocabulary.decode_ctc(ids) for ids in predicted_ids)
            references.extend(
                vocabulary.decode_labels([token for token in ids if token != -100])
                for ids in label_ids
            )
    return {
        "loss": float(np.mean(losses)),
        "cer": float(cer_function(references, predictions)),
    }


def _distillation_loss(
    student_logits: Any,
    teacher_logits: Any,
    input_attention_mask: Any,
    student_model: Any,
    temperature: float,
    torch: Any,
) -> Any:
    if student_logits.shape != teacher_logits.shape:
        raise RuntimeError(
            "Teacher/student logits must have identical shapes for frame distillation: "
            f"{teacher_logits.shape} versus {student_logits.shape}."
        )
    for name, logits in (("student", student_logits), ("teacher", teacher_logits)):
        non_finite = int((~torch.isfinite(logits)).sum().detach().cpu())
        if non_finite:
            raise RuntimeError(
                f"{name} produced {non_finite} non-finite logits during distillation."
            )
    student = student_logits.float() / temperature
    teacher = teacher_logits.float() / temperature
    # Soft-target cross entropy has the same student gradient as KL divergence,
    # while avoiding the 0 * log(0) edge that can produce NaNs for extremely
    # confident CTC teacher distributions.
    teacher_probabilities = torch.nn.functional.softmax(teacher, dim=-1)
    student_log_probabilities = torch.nn.functional.log_softmax(student, dim=-1)
    per_frame = -(teacher_probabilities * student_log_probabilities).sum(dim=-1)
    frame_mask = student_model._get_feature_vector_attention_mask(
        student_logits.shape[1],
        input_attention_mask,
    ).to(per_frame.dtype)
    loss = (per_frame * frame_mask).sum() / frame_mask.sum().clamp_min(1) * (
        temperature**2
    )
    if not bool(torch.isfinite(loss).detach().cpu()):
        raise RuntimeError("Distillation loss became non-finite after masking.")
    return loss


def _set_seed(seed: int, torch: Any) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def _serializable_config(config: TrainConfig) -> dict[str, object]:
    values = asdict(config)
    for key, value in list(values.items()):
        if isinstance(value, Path):
            values[key] = str(value)
    return values


def _write_model_manifest(
    model: Any,
    vocabulary: CtcVocabulary,
    config: TrainConfig,
    best_dir: Path,
) -> None:
    weights = best_dir / "model.safetensors"
    checksum = _sha256(weights) if weights.is_file() else None
    ratio = int(getattr(model.config, "inputs_to_logits_ratio", 320))
    payload = {
        "schema_version": 1,
        "status": (
            "experimental_trained_on_unverified_machine_mapped_audio"
            if config.allow_unverified_experimental
            else "trained_on_qualified_review_verified_audio"
        ),
        "architecture": model.config.model_type,
        "base_model": config.base_model,
        "base_model_revision": config.base_model_revision,
        "distillation_teacher": (
            str(config.distillation_teacher)
            if config.distillation_teacher is not None
            else None
        ),
        "distillation_ctc_weight": config.distillation_ctc_weight,
        "distillation_temperature": config.distillation_temperature,
        "weights_sha256": checksum,
        "sample_rate_hz": SAMPLE_RATE_HZ,
        "channels": 1,
        "input": "normalized_float32_waveform",
        "vocabulary": vocabulary.token_to_id,
        "blank_token_id": vocabulary.blank_id,
        "normalization_version": NORMALIZATION_VERSION,
        "inputs_to_logits_ratio": ratio,
        "emission_frame_shift_ms": ratio * 1000 / SAMPLE_RATE_HZ,
        "runtime": "pytorch",
        "accuracy_status": "must_be_measured_on_held_out_verified_warsh_data",
        "not_for_quran_guidance": config.allow_unverified_experimental,
    }
    (best_dir / "model_manifest.json").write_text(
        json.dumps(payload, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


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
