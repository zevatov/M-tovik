"""Train compact EN & RU SwipeCTC neural decoders and export CoreML .mlpackage bundles."""

from __future__ import annotations
import argparse
import json
import os
import random
import time
from pathlib import Path
from typing import List, Tuple

import coremltools as ct
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader, Dataset

from keyboard_geometry import ALPHABETS, build_letter_centers, synthesize_kinematic_swipe


class SwipeCTCNet(nn.Module):
    def __init__(self, in_features: int, hidden_size: int, vocab_size: int):
        super().__init__()
        self.proj = nn.Sequential(
            nn.Linear(in_features, hidden_size),
            nn.LayerNorm(hidden_size),
            nn.GELU(),
        )
        self.gru = nn.GRU(
            input_size=hidden_size,
            hidden_size=hidden_size,
            num_layers=2,
            batch_first=True,
            bidirectional=True,
            dropout=0.1,
        )
        self.head = nn.Linear(hidden_size * 2, vocab_size)

    def forward(self, features: torch.Tensor) -> torch.Tensor:
        # features: (B, T, 6) -> returns log_probs (B, T, vocab_size)
        x = self.proj(features)
        x, _ = self.gru(x)
        logits = self.head(x)
        return F.log_softmax(logits, dim=-1)


class SyntheticSwipeDataset(Dataset):
    def __init__(
        self,
        words: List[str],
        language: str,
        samples_per_epoch: int,
        seed: int = 42,
        seq_len: int = 48,
    ):
        self.language = language
        self.seq_len = seq_len
        self.centers = build_letter_centers(language)
        self.alphabet = ALPHABETS[language]
        self.char_to_id = {ch: i + 1 for i, ch in enumerate(self.alphabet)}  # 0 = CTC blank
        self.rng = random.Random(seed)

        # Keep valid words of length 2..16 weighted toward higher-frequency words
        valid: List[Tuple[str, float]] = []
        for rank, raw in enumerate(words):
            w = raw.strip().lower().replace("ё", "е") if language == "ru" else raw.strip().lower()
            if 2 <= len(w) <= 16 and all(c in self.char_to_id for c in w):
                # Zipf-like sampling weight so top words get slightly more practice while tail is covered
                weight = 1.0 / ((rank + 25.0) ** 0.45)
                valid.append((w, weight))

        self.words = [w for w, _ in valid]
        weights = np.array([wt for _, wt in valid], dtype=np.float64)
        self.probs = weights / weights.sum()
        self.np_rng = np.random.default_rng(seed)
        self.samples_per_epoch = samples_per_epoch

    def __len__(self) -> int:
        return self.samples_per_epoch

    def __getitem__(self, idx: int) -> Tuple[torch.Tensor, torch.Tensor, int]:
        word = self.words[int(self.np_rng.choice(len(self.words), p=self.probs))]
        noise = self.rng.uniform(0.6, 1.35)
        feats = synthesize_kinematic_swipe(
            word,
            self.centers,
            self.language,
            self.rng,
            seq_len=self.seq_len,
            noise_scale=noise,
        )
        if feats is None:
            feats = np.zeros((self.seq_len, 6), dtype=np.float32)
        target = [self.char_to_id[c] for c in word]
        return torch.from_numpy(feats), torch.tensor(target, dtype=torch.long), len(target)


def ctc_collate(batch):
    feats = torch.stack([b[0] for b in batch], dim=0)
    targets = torch.cat([b[1] for b in batch], dim=0)
    target_lengths = torch.tensor([b[2] for b in batch], dtype=torch.long)
    return feats, targets, target_lengths


def load_corpus_words(dict_dir: Path, language: str, max_words: int = 35000) -> List[str]:
    path = dict_dir / f"frequency_{language}.txt"
    words: List[str] = []
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            w = line.strip()
            if w:
                words.append(w)
            if len(words) >= max_words:
                break
    return words


def greedy_ctc_decode(log_probs: np.ndarray, alphabet: List[str]) -> str:
    ids = np.argmax(log_probs, axis=-1)
    chars: List[str] = []
    prev = -1
    for i in ids:
        if i != 0 and i != prev and (i - 1) < len(alphabet):
            chars.append(alphabet[i - 1])
        prev = i
    return "".join(chars)


def train_and_export(
    language: str,
    dict_dir: Path,
    out_dir: Path,
    epochs: int = 8,
    samples_per_epoch: int = 24000,
    batch_size: int = 128,
) -> None:
    print(f"\n=== Training SwipeCTC ({language.upper()}) ===")
    words = load_corpus_words(dict_dir, language, max_words=35000)
    alphabet = ALPHABETS[language]
    vocab_size = len(alphabet) + 1  # +1 for CTC blank at index 0

    device = torch.device("mps" if torch.backends.mps.is_available() else "cpu")
    print(f"Words: {len(words)} | Vocab: {vocab_size} | Device: {device}")

    dataset = SyntheticSwipeDataset(words, language=language, samples_per_epoch=samples_per_epoch, seed=101 if language == "en" else 202)
    loader = DataLoader(dataset, batch_size=batch_size, shuffle=True, collate_fn=ctc_collate, num_workers=0)

    model = SwipeCTCNet(in_features=6, hidden_size=112, vocab_size=vocab_size).to(device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=2.5e-3, weight_decay=1e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=epochs)
    ctc_loss = nn.CTCLoss(blank=0, zero_infinity=True)

    t0 = time.time()
    for epoch in range(1, epochs + 1):
        model.train()
        total_loss = 0.0
        steps = 0
        for feats, targets, target_lengths in loader:
            feats = feats.to(device)
            targets = targets.to(device)
            target_lengths = target_lengths.to(device)

            log_probs = model(feats)  # (B, T, V)
            log_probs_t = log_probs.permute(1, 0, 2)  # (T, B, V)
            input_lengths = torch.full((feats.size(0),), feats.size(1), dtype=torch.long, device=device)

            loss = ctc_loss(log_probs_t, targets, input_lengths, target_lengths)
            optimizer.zero_grad()
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
            optimizer.step()

            total_loss += float(loss.item())
            steps += 1
        scheduler.step()
        print(f"Epoch {epoch}/{epochs} | CTC Loss: {total_loss / max(1, steps):.4f} | elapsed: {time.time() - t0:.1f}s")

    # Quick greedy CER/WER sanity check on 100 synthetic held-out words
    model.eval()
    model_cpu = model.to("cpu")
    centers = build_letter_centers(language)
    eval_rng = random.Random(999)
    top_words = [
        w.lower().replace("ё", "е") if language == "ru" else w.lower()
        for w in words[:400]
        if 3 <= len(w) <= 10 and all(c in ALPHABETS[language] for c in (w.lower().replace("ё", "е") if language == "ru" else w.lower()))
    ]
    eval_sample = eval_rng.sample(top_words, min(100, len(top_words)))

    exact_greedy = 0
    for w in eval_sample:
        f = synthesize_kinematic_swipe(w, centers, language, eval_rng, seq_len=48, noise_scale=1.0)
        assert f is not None
        with torch.no_grad():
            lp = model_cpu(torch.from_numpy(f).unsqueeze(0)).squeeze(0).numpy()
        pred = greedy_ctc_decode(lp, alphabet)
        if pred == w:
            exact_greedy += 1
    print(f"Greedy (no-Trie) exact word accuracy on 100 noisy words: {exact_greedy}%")

    # Export to CoreML .mlpackage
    example = torch.randn(1, 48, 6, dtype=torch.float32)
    traced = torch.jit.trace(model_cpu, example)
    mlmodel = ct.convert(
        traced,
        inputs=[ct.TensorType(name="features", shape=(1, 48, 6), dtype=np.float32)],
        outputs=[ct.TensorType(name="log_probs", dtype=np.float32)],
        minimum_deployment_target=ct.target.macOS15,
        compute_precision=ct.precision.FLOAT16,
    )

    out_dir.mkdir(parents=True, exist_ok=True)
    pkg_name = f"SwipeCTC_{language.upper()}.mlpackage"
    pkg_path = out_dir / pkg_name
    mlmodel.save(str(pkg_path))
    print(f"Saved CoreML package -> {pkg_path}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dict-dir", type=Path, default=Path("../../Resources/Dictionaries"))
    parser.add_argument("--out-dir", type=Path, default=Path("../../Resources/Models"))
    parser.add_argument("--epochs", type=int, default=8)
    parser.add_argument("--samples", type=int, default=24000)
    args = parser.parse_args()

    train_and_export("en", args.dict_dir, args.out_dir, epochs=args.epochs, samples_per_epoch=args.samples)
    train_and_export("ru", args.dict_dir, args.out_dir, epochs=args.epochs, samples_per_epoch=args.samples)


if __name__ == "__main__":
    main()
