"""Offline feasibility experiment. Requires 16 kHz mono PCM16 WAV and local model weights."""
import argparse
import csv
import hashlib
import itertools
import json
from pathlib import Path
import wave

import numpy as np
import torch
from transformers import Wav2Vec2ForCTC

WEIGHTS_SHA256 = "3173bde9e9ce490fa0f989e413c42f25bc1820c020adc1e6b9b87025b3cfcc5e"
TARGET = {"ç": "ich", "x": "ach", "χ": "ach", "ʃ": "sch", "tʃ": "tsch"}


def target_sound(sequence):
    """Classify single-target words only. Reject ambiguous segments and weak evidence."""
    candidates = []
    previous = ("", 0)
    for symbol, confidence in sequence:
        if symbol == "ʃ" and previous[0] == "t":
            candidates.append(("tsch", min(confidence, previous[1])))
        elif symbol in TARGET:
            candidates.append((TARGET[symbol], confidence))
        previous = symbol, confidence
    if len(candidates) != 1 or candidates[0][1] < 0.65:
        return "uncertain"
    return candidates[0][0]


def samples(path):
    with wave.open(str(path), "rb") as recording:
        if (recording.getnchannels(), recording.getsampwidth(), recording.getframerate()) != (1, 2, 16000):
            raise ValueError(f"{path} must be mono PCM16 at 16 kHz")
        raw = recording.readframes(16000 * 10)
    audio = np.frombuffer(raw, dtype="<i2").astype(np.float32) / 32768
    if audio.size < 1600 or audio.std() < 0.001:
        return None
    return torch.from_numpy((audio - audio.mean()) / np.sqrt(audio.var() + 1e-7))[None, :]


@torch.inference_mode()
def decode(model, vocab, path):
    audio = samples(path)
    if audio is None:
        return []
    probabilities = model(audio).logits[0].softmax(dim=-1)
    sequence = []
    frames = enumerate(probabilities.argmax(dim=-1).tolist())
    for token, group in itertools.groupby(frames, key=lambda frame: frame[1]):
        if token != model.config.pad_token_id:
            sequence.append((vocab[token], max(float(probabilities[i, token]) for i, _ in group)))
    return sequence


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", type=Path)
    parser.add_argument("manifest", type=Path)
    args = parser.parse_args()
    with (args.model / "pytorch_model.bin").open("rb") as weights:
        if hashlib.file_digest(weights, "sha256").hexdigest() != WEIGHTS_SHA256:
            raise ValueError("Unexpected model weights")
    torch.set_num_threads(4)
    model = Wav2Vec2ForCTC.from_pretrained(args.model, local_files_only=True, weights_only=True).eval()
    vocab = {v: k for k, v in json.loads((args.model / "vocab.json").read_text()).items()}
    with args.manifest.open(encoding="utf-8", newline="") as handle:
        for item in csv.DictReader(handle):
            phones = decode(model, vocab, args.manifest.parent / item["file"])
            sound = target_sound(phones)
            accepted = item["accepted"].split("|")
            if not set(accepted) <= set(TARGET.values()):
                raise ValueError("Unsupported target")
            outcome = "retry" if sound == "uncertain" else ("match" if sound in accepted else "mismatch")
            print(json.dumps(dict(**item, phones=phones, detected=sound, outcome=outcome), ensure_ascii=False))


if __name__ == "__main__":
    main()
