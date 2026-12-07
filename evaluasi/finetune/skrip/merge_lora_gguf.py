"""Gabung adapter LoRA mlx-lm langsung ke GGUF qwen2.5:14b milik Ollama.
Tensor yang kena LoRA: dequantize -> W + scale * B^T A^T -> simpan Q8_0 (biar delta LoRA tidak hilang).
Tensor lain disalin apa adanya (Q4_K_M asli Ollama).
Pakai: merge_lora_gguf.py <base.gguf> <adapter.safetensors> <adapter_config.json> <out.gguf> [--cek]"""
import json, re, sys
import numpy as np, mlx.core as mx, gguf
from gguf import quants

base, adp, cfgp, out = sys.argv[1:5]
cek = '--cek' in sys.argv
cfg = json.load(open(cfgp))
lp = cfg.get('lora_parameters', {}); scale = float(lp.get('scale', 20.0))
names = {'self_attn.q_proj': 'attn_q', 'self_attn.k_proj': 'attn_k', 'self_attn.v_proj': 'attn_v',
         'self_attn.o_proj': 'attn_output', 'mlp.gate_proj': 'ffn_gate', 'mlp.up_proj': 'ffn_up',
         'mlp.down_proj': 'ffn_down'}
w = mx.load(adp)
lora = {}
for k in w:
    m = re.match(r'model\.layers\.(\d+)\.(.+)\.lora_([ab])$', k)
    if m:
        L, mod, ab = m.groups()
        lora.setdefault(f'blk.{L}.{names[mod]}.weight', {})[ab] = np.array(w[k].astype(mx.float32))

r = gguf.GGUFReader(base)
tens = {t.name: t for t in r.tensors}

if cek:  # cek orientasi: delta harus sebentuk dengan bobot dequant (out, in)
    for nm in list(lora)[:3]:
        t = tens[nm]; W = quants.dequantize(t.data, t.tensor_type)
        A, B = lora[nm]['a'], lora[nm]['b']
        d = scale * (B.T @ A.T)
        print(nm, t.tensor_type.name, 'W', W.shape, 'delta', d.shape,
              'rasio |delta|/|W| = %.4f' % (np.linalg.norm(d) / np.linalg.norm(W)))
    sys.exit()

arch = r.fields['general.architecture']
wr = gguf.GGUFWriter(out, arch=bytes(arch.parts[arch.data[0]]).decode(), endianess=r.endianess)
# salin semua metadata
for f in r.fields.values():
    if f.name.startswith('GGUF.') or f.name == 'general.architecture':
        continue
    vt = f.types[0]
    if vt == gguf.GGUFValueType.ARRAY:
        sub = f.types[-1]
        if sub == gguf.GGUFValueType.STRING:
            val = [bytes(f.parts[i]) for i in f.data]
        else:
            val = [f.parts[i].tolist()[0] for i in f.data]
        wr.add_key_value(f.name, val, vt, sub_type=sub)
    elif vt == gguf.GGUFValueType.STRING:
        wr.add_key_value(f.name, bytes(f.parts[f.data[0]]), vt)
    else:
        wr.add_key_value(f.name, f.parts[f.data[0]].tolist()[0], vt)

datas = []
n = 0
for t in r.tensors:
    if t.name in lora:
        W = quants.dequantize(t.data, t.tensor_type).astype(np.float32)
        A, B = lora[t.name]['a'], lora[t.name]['b']
        W += scale * (B.T @ A.T)
        q = quants.quantize(W, gguf.GGMLQuantizationType.Q8_0)
        wr.add_tensor_info(t.name, q.shape, q.dtype, q.nbytes, raw_dtype=gguf.GGMLQuantizationType.Q8_0)
        datas.append(q); n += 1
    else:
        wr.add_tensor_info(t.name, t.data.shape, t.data.dtype, t.data.nbytes, raw_dtype=t.tensor_type)
        datas.append(t.data)
assert n == len(lora), (n, len(lora))
wr.write_header_to_file(); wr.write_kv_data_to_file(); wr.write_ti_data_to_file()
for d in datas:
    wr.write_tensor_data(d)
wr.close()
print('selesai, tensor digabung:', n, 'scale', scale)
