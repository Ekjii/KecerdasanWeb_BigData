"""Hasil `mlx_lm fuse --dequantize` (penamaan mlx) → format Hugging Face asli Qwen3.5 (teks saja), untuk `ollama create`.

mlx-lm mengubah bobot saat memuat Qwen3.5 (models/qwen3_5.py sanitize): awalan model.language_model → language_model.model,
conv1d.weight dipindah sumbunya (C,1,K) → (C,K,1), dan bobot RMSNorm (input/post_attention_layernorm, model.norm, q_norm, k_norm)
ditambah 1. Di sini semuanya dibalik. Menara visi tidak ikut (model kesimpulan cuma butuh teks).
Pakai: python ke_hf.py <folder fused> <folder keluaran> <config.json asli>
"""
import glob, json, shutil, sys
from pathlib import Path
import mlx.core as mx

src, dst, cfg_asli = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
dst.mkdir(parents=True, exist_ok=True)
w = {}
for f in sorted(glob.glob(str(src / "*.safetensors"))):
    w.update(mx.load(f))
NORM = (".input_layernorm.weight", ".post_attention_layernorm.weight", "model.norm.weight", ".q_norm.weight", ".k_norm.weight")
out = {}
for k, v in w.items():
    if k.startswith("language_model.model."):
        k2 = "model.language_model." + k[len("language_model.model."):]
    elif k.startswith("language_model.lm_head"):
        k2 = k[len("language_model."):]
    else:
        raise SystemExit(f"kunci tak dikenal: {k}")
    if "conv1d.weight" in k and v.ndim == 3 and v.shape[-1] == 1:
        v = v.moveaxis(2, 1)
    if any(k.endswith(s) for s in NORM) and v.ndim == 1:
        v = (v.astype(mx.float32) - 1.0).astype(v.dtype)
    if v.dtype not in (mx.bfloat16, mx.float32):
        v = v.astype(mx.bfloat16)
    out[k2] = v
mx.save_safetensors(str(dst / "model.safetensors"), out, metadata={"format": "pt"})
json.dump({"metadata": {}, "weight_map": {k: "model.safetensors" for k in out}},
          open(dst / "model.safetensors.index.json", "w"), indent=1)
c = json.load(open(cfg_asli))
# runner mlx Ollama menolak config yang punya vision_config tanpa bobot visi → buang semua kunci visi (model teks saja)
for x in ("quantization", "quantization_config", "vision_config", "image_token_id", "video_token_id",
          "vision_start_token_id", "vision_end_token_id"):
    c.pop(x, None)
json.dump(c, open(dst / "config.json", "w"), indent=2)
for f in ("tokenizer.json", "tokenizer_config.json", "vocab.json", "merges.txt", "chat_template.jinja",
          "special_tokens_map.json", "generation_config.json"):
    if (src / f).exists():
        shutil.copy(src / f, dst / f)
print(f"{len(out)} tensor → {dst}")
