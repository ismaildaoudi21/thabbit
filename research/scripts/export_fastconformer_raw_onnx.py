#!/usr/bin/env python3
"""Export the accepted FastConformer CTC path with its raw-audio frontend."""

from __future__ import annotations

import argparse
import math
from pathlib import Path

import torch
import torch.nn.functional as functional


class OnnxMelFrontend(torch.nn.Module):
    """NeMo FilterbankFeatures expressed with ONNX-portable real operators."""

    def __init__(self, preprocessor: torch.nn.Module) -> None:
        super().__init__()
        featurizer = preprocessor.featurizer
        n_fft = int(featurizer.n_fft)
        window = torch.zeros(n_fft, dtype=torch.float32)
        offset = (n_fft - int(featurizer.win_length)) // 2
        window[offset : offset + int(featurizer.win_length)] = featurizer.window.float()
        sample = torch.arange(n_fft, dtype=torch.float32)
        frequency = torch.arange(n_fft // 2 + 1, dtype=torch.float32).unsqueeze(1)
        phase = 2.0 * math.pi * frequency * sample.unsqueeze(0) / n_fft
        self.register_buffer("real_kernel", (torch.cos(phase) * window).unsqueeze(1))
        self.register_buffer("imag_kernel", (-torch.sin(phase) * window).unsqueeze(1))
        self.register_buffer("filterbank", featurizer.fb[0].float().unsqueeze(0))
        self.hop_length = int(featurizer.hop_length)
        self.pad = n_fft // 2
        self.preemphasis = float(featurizer.preemph)
        self.log_guard = float(featurizer.log_zero_guard_value)

    def forward(self, waveform: torch.Tensor) -> torch.Tensor:
        emphasized = torch.cat(
            (
                waveform[:, :1],
                waveform[:, 1:] - self.preemphasis * waveform[:, :-1],
            ),
            dim=1,
        )
        padded = functional.pad(emphasized.unsqueeze(1), (self.pad, self.pad), mode="reflect")
        real = functional.conv1d(padded, self.real_kernel, stride=self.hop_length)
        imaginary = functional.conv1d(padded, self.imag_kernel, stride=self.hop_length)
        power = real.square() + imaginary.square()
        mel = torch.matmul(self.filterbank, power)
        logged = torch.log(mel + self.log_guard)
        mean = logged.mean(dim=2, keepdim=True)
        standard_deviation = logged.std(dim=2, keepdim=True, unbiased=True) + 1e-5
        return (logged - mean) / standard_deviation


class RawAudioCtc(torch.nn.Module):
    def __init__(self, model: torch.nn.Module) -> None:
        super().__init__()
        self.preprocessor = OnnxMelFrontend(model.preprocessor)
        self.encoder = model.encoder
        self.decoder = model.ctc_decoder

    def forward(self, input_values: torch.Tensor) -> torch.Tensor:
        features = self.preprocessor(input_values)
        feature_lengths = torch.ones(
            input_values.shape[0], dtype=torch.int64, device=input_values.device
        ) * features.shape[2]
        encoded, _ = self.encoder(audio_signal=features, length=feature_lengths)
        return self.decoder(encoder_output=encoded)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    import nemo.collections.asr as nemo_asr

    model = nemo_asr.models.ASRModel.restore_from(
        str(args.model.resolve()), map_location="cuda"
    )
    wrapper = RawAudioCtc(model).to("cuda").eval()
    torch.manual_seed(20260822)
    example = torch.randn(1, 32000, device="cuda", dtype=torch.float32) * 0.02
    with torch.inference_mode():
        expected, _ = model.preprocessor(
            input_signal=example,
            length=torch.tensor([example.shape[1]], device="cuda", dtype=torch.int64),
        )
        actual = wrapper.preprocessor(example)
    maximum_frontend_error = float((expected - actual).abs().max())
    mean_frontend_error = float((expected - actual).abs().mean())
    if mean_frontend_error > 0.05:
        raise RuntimeError(
            "portable frontend parity failed: "
            f"mean={mean_frontend_error}, max={maximum_frontend_error}"
        )
    print(
        f"mean_frontend_error={mean_frontend_error} "
        f"maximum_frontend_error={maximum_frontend_error}",
        flush=True,
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with torch.inference_mode():
        torch.onnx.export(
            wrapper,
            (example,),
            str(args.output.resolve()),
            input_names=["input_values"],
            output_names=["logprobs"],
            dynamic_axes={
                "input_values": {0: "batch", 1: "samples"},
                "logprobs": {0: "batch", 1: "frames"},
            },
            opset_version=17,
            do_constant_folding=True,
            dynamo=False,
        )
    print(args.output.resolve())


if __name__ == "__main__":
    main()
