#!/usr/bin/env python3
"""Fine-tune a Quran FastConformer with CTC-only loss on the Warsh corpus.

The source checkpoint is a hybrid RNNT/CTC model.  Only the encoder and CTC
head are optimized because the mobile export uses the deterministic CTC path.
"""

from __future__ import annotations

import argparse
import json
import math
import time
from pathlib import Path

import torch
from omegaconf import OmegaConf


def edit_distance(reference: str, hypothesis: str) -> int:
    previous = list(range(len(hypothesis) + 1))
    for row, reference_character in enumerate(reference, start=1):
        current = [row]
        for column, hypothesis_character in enumerate(hypothesis, start=1):
            current.append(
                min(
                    current[-1] + 1,
                    previous[column] + 1,
                    previous[column - 1] + (reference_character != hypothesis_character),
                )
            )
        previous = current
    return previous[-1]


def data_config(manifest: Path, *, batch_size: int, shuffle: bool) -> object:
    return OmegaConf.create(
        {
            "manifest_filepath": str(manifest.resolve()),
            "sample_rate": 16000,
            "batch_size": batch_size,
            "shuffle": shuffle,
            "num_workers": 6,
            "pin_memory": True,
            "max_duration": 30.0,
            "min_duration": 0.5,
            "use_start_end_token": False,
            "bucketing_strategy": "fully_randomized" if shuffle else "synced_randomized",
        }
    )


@torch.inference_mode()
def evaluate(model, loader, device: torch.device, split: str) -> dict[str, object]:
    model.eval()
    errors = 0
    characters = 0
    records = 0
    details: list[dict[str, object]] = []
    started = time.perf_counter()
    for batch in loader:
        signal, signal_len, transcript, transcript_len = [item.to(device) for item in batch]
        with torch.autocast(device_type="cuda", dtype=torch.bfloat16):
            encoded, encoded_len = model(input_signal=signal, input_signal_length=signal_len)
            log_probs = model.ctc_decoder(encoder_output=encoded)
        predictions = model.ctc_decoding.ctc_decoder_predictions_tensor(
            log_probs.float(), encoded_len, return_hypotheses=True
        )
        for index, hypothesis in enumerate(predictions):
            prediction = hypothesis.text
            reference = model.tokenizer.ids_to_text(
                transcript[index, : transcript_len[index]].tolist()
            )
            distance = edit_distance(reference, prediction)
            errors += distance
            characters += len(reference)
            records += 1
            details.append(
                {
                    "reference": reference,
                    "prediction": prediction,
                    "character_errors": distance,
                    "reference_characters": len(reference),
                }
            )
    return {
        "split": split,
        "records": records,
        "character_errors": errors,
        "reference_characters": characters,
        "character_error_rate": errors / max(characters, 1),
        "elapsed_seconds": time.perf_counter() - started,
        "results": details,
    }


def set_trainable(model, *, full_encoder: bool) -> None:
    for parameter in model.parameters():
        parameter.requires_grad = False
    for parameter in model.ctc_decoder.parameters():
        parameter.requires_grad = True
    layers = model.encoder.layers if full_encoder else model.encoder.layers[-6:]
    for layer in layers:
        for parameter in layer.parameters():
            parameter.requires_grad = True
    if full_encoder:
        for name in ("pre_encode", "post_encode"):
            module = getattr(model.encoder, name, None)
            if module is not None:
                for parameter in module.parameters():
                    parameter.requires_grad = True


def optimizer_for(model, *, encoder_lr: float, head_lr: float):
    head_parameters = [p for p in model.ctc_decoder.parameters() if p.requires_grad]
    head_ids = {id(p) for p in head_parameters}
    encoder_parameters = [
        p for p in model.encoder.parameters() if p.requires_grad and id(p) not in head_ids
    ]
    return torch.optim.AdamW(
        [
            {"params": encoder_parameters, "lr": encoder_lr},
            {"params": head_parameters, "lr": head_lr},
        ],
        betas=(0.9, 0.98),
        weight_decay=0.001,
    )


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--manifests", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--epochs", type=int, default=4)
    parser.add_argument("--batch-size", type=int, default=6)
    parser.add_argument("--accumulation", type=int, default=2)
    parser.add_argument("--encoder-lr", type=float, default=1e-5)
    parser.add_argument("--head-lr", type=float, default=5e-5)
    parser.add_argument("--seed", type=int, default=20260822)
    args = parser.parse_args()

    import nemo.collections.asr as nemo_asr

    torch.manual_seed(args.seed)
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    device = torch.device("cuda")
    model = nemo_asr.models.ASRModel.restore_from(str(args.model.resolve()), map_location=device)
    model.change_decoding_strategy(decoder_type="ctc")
    model.setup_training_data(
        data_config(args.manifests / "train.jsonl", batch_size=args.batch_size, shuffle=True)
    )
    model.setup_validation_data(
        data_config(args.manifests / "validation.jsonl", batch_size=args.batch_size, shuffle=False)
    )
    train_loader = model._train_dl
    validation_loader = model._validation_dl

    metrics_path = output / "metrics.jsonl"
    initial = evaluate(model, validation_loader, device, "validation-before-finetune")
    metrics_path.write_text(
        json.dumps({k: v for k, v in initial.items() if k != "results"}) + "\n",
        encoding="utf-8",
    )
    (output / "validation-before-finetune.json").write_text(
        json.dumps(initial, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps({k: v for k, v in initial.items() if k != "results"}), flush=True)

    best_cer = float(initial["character_error_rate"])
    best_epoch = 0
    total_updates = math.ceil(len(train_loader) / args.accumulation) * args.epochs
    update = 0
    for epoch in range(1, args.epochs + 1):
        set_trainable(model, full_encoder=epoch >= 2)
        optimizer = optimizer_for(model, encoder_lr=args.encoder_lr, head_lr=args.head_lr)
        model.train()
        optimizer.zero_grad(set_to_none=True)
        loss_sum = 0.0
        batches = 0
        epoch_started = time.perf_counter()
        for batch_index, batch in enumerate(train_loader, start=1):
            signal, signal_len, transcript, transcript_len = [item.to(device) for item in batch]
            with torch.autocast(device_type="cuda", dtype=torch.bfloat16):
                encoded, encoded_len = model(input_signal=signal, input_signal_length=signal_len)
                log_probs = model.ctc_decoder(encoder_output=encoded)
                loss = model.ctc_loss(
                    log_probs=log_probs,
                    targets=transcript,
                    input_lengths=encoded_len,
                    target_lengths=transcript_len,
                )
                scaled_loss = loss / args.accumulation
            scaled_loss.backward()
            loss_sum += float(loss.detach())
            batches += 1
            if batch_index % args.accumulation == 0 or batch_index == len(train_loader):
                torch.nn.utils.clip_grad_norm_(
                    [p for p in model.parameters() if p.requires_grad], 1.0
                )
                optimizer.step()
                optimizer.zero_grad(set_to_none=True)
                update += 1
                progress = update / max(total_updates, 1)
                multiplier = 0.5 * (1.0 + math.cos(math.pi * progress))
                for group, base_lr in zip(
                    optimizer.param_groups, (args.encoder_lr, args.head_lr), strict=True
                ):
                    group["lr"] = max(base_lr * multiplier, base_lr * 0.1)
            if batch_index % 100 == 0:
                print(
                    f"epoch={epoch} batch={batch_index}/{len(train_loader)} "
                    f"loss={loss_sum / batches:.5f}",
                    flush=True,
                )

        report = evaluate(model, validation_loader, device, f"validation-epoch-{epoch}")
        summary = {
            "epoch": epoch,
            "train_loss": loss_sum / max(batches, 1),
            "train_seconds": time.perf_counter() - epoch_started,
            **{k: v for k, v in report.items() if k != "results"},
        }
        with metrics_path.open("a", encoding="utf-8") as metrics_file:
            metrics_file.write(json.dumps(summary) + "\n")
        (output / f"validation-epoch-{epoch}.json").write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
        )
        model.save_to(str(output / "last.nemo"))
        if float(report["character_error_rate"]) < best_cer:
            best_cer = float(report["character_error_rate"])
            best_epoch = epoch
            model.save_to(str(output / "best.nemo"))
        print(json.dumps(summary), flush=True)

    final = {"best_epoch": best_epoch, "best_validation_cer": best_cer}
    (output / "training-summary.json").write_text(
        json.dumps(final, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps(final), flush=True)


if __name__ == "__main__":
    main()
