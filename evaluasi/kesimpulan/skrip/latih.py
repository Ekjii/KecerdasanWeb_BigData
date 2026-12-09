"""Jalankan `mlx_lm lora` dengan format prompt yang sama dengan Ollama (qwen3.5, think: false), hemat memori.

1. Format: mlx-lm bawaan merender chat tanpa enable_thinking=False, padahal app memanggil Ollama dengan think: false
   (prompt diakhiri "<|im_start|>assistant\\n<think>\\n\\n</think>\\n\\n"). ChatDataset.process diganti:
   prompt = chat template (enable_thinking=False, add_generation_prompt=True), target = JSON jawaban + <|im_end|>,
   loss hanya di target (offset = panjang prompt).
2. Memori (a): loss bawaan menghitung logit untuk SEMUA posisi (±4.500 token x 248 ribu kosakata) dan kehabisan memori GPU
   di Mac 24 GB. Karena target selalu di ujung urutan (maks ±500 token), logit cuma dihitung untuk EKOR posisi terakhir.
3. Memori (b): saat training, mlx-lm menjalankan rekurensi Gated DeltaNet (lapisan linear_attention Qwen3.5) sebagai loop
   per token → ratusan ribu operasi kecil, OOM / batas buffer Metal. Diganti versi chunk (deltanet_chunk.py, hasil sama).
Pakai: python latih.py -c lora_kesimpulan.yaml [--iters N]
"""
import functools, os, sys
import mlx.core as mx
import mlx.nn as nn
from mlx_lm.tuner import datasets
from mlx_lm import lora
import deltanet_chunk

EKOR = 640   # > panjang target terpanjang (490 token) + <|im_end|>\n + padding kelipatan 32


def process(self, d):
    msgs = d[self.chat_key]
    tok = self.tokenizer
    prompt = tok.apply_chat_template(msgs[:-1], add_generation_prompt=True, enable_thinking=False, tokenize=False)
    ids_prompt = tok.encode(prompt, add_special_tokens=False)
    ids = tok.encode(prompt + msgs[-1]["content"] + "<|im_end|>\n", add_special_tokens=False)
    assert len(ids) - len(ids_prompt) + 32 < EKOR, "target terlalu panjang untuk EKOR"
    return (ids, len(ids_prompt))


def loss_hemat(model, batch, lengths):
    inputs, targets = batch[:, :-1], batch[:, 1:]
    T = targets.shape[1]; K = min(T, EKOR)
    lm = model.language_model
    h = lm.model(inputs)[:, T - K:]
    logits = lm.model.embed_tokens.as_linear(h) if lm.args.tie_word_embeddings else lm.lm_head(h)
    steps = mx.arange(T - K + 1, T + 1)
    mask = mx.logical_and(steps >= lengths[:, 0:1], steps <= lengths[:, 1:])
    ce = nn.losses.cross_entropy(logits, targets[:, T - K:]) * mask
    ntoks = mask.sum()
    return ce.astype(mx.float32).sum() / ntoks, ntoks


deltanet_chunk.pasang()
if os.environ.get("TANPA_COMPILE"):
    # step training mlx-lm di-mx.compile; dengan panjang urutan yang beda-beda tiap iterasi, compile ulang terus bisa lebih
    # lambat daripada tanpa compile. Decorator lain di mlx_lm sudah terpasang saat impor, jadi tidak terpengaruh.
    mx.compile = lambda f=None, **kw: f if f is not None else (lambda g: g)
datasets.ChatDataset.process = process
lora.train = functools.partial(lora.train, loss=loss_hemat)
if __name__ == "__main__":
    sys.argv = ["mlx_lm.lora"] + sys.argv[1:]
    lora.main()
