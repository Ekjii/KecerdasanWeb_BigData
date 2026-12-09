"""Konversi Qwen2 (safetensors HF hasil mlx_lm fuse --dequantize) ke GGUF terkuantisasi untuk Ollama.
Ollama 0.40 menolak impor safetensors Qwen2 dan llama.cpp tidak terpasang, jadi ditulis langsung pakai gguf-py.
Versi 3B (tahap 2 percepatan): Qwen2.5-3B memakai tie_word_embeddings (tanpa lm_head), jadi output.weight
tidak ditulis (llama.cpp memakai token_embd). Semua matriks -> Q8_0 (model kecil lebih sensitif ke kuantisasi 4-bit),
norm & bias -> F32.
Metadata tokenizer disalin dari GGUF referensi (Qwen2.5 lain, tokenizer sama).
Pakai: hf_ke_gguf_qwen2.py <dir_hf> <ref.gguf> <out.gguf>"""
import json, re, sys, glob
import numpy as np, mlx.core as mx, gguf
from gguf import quants

src, ref, out = sys.argv[1:4]
cfg = json.load(open(f'{src}/config.json'))
Q4, Q8, F32 = gguf.GGMLQuantizationType.Q4_1, gguf.GGMLQuantizationType.Q8_0, gguf.GGMLQuantizationType.F32

peta = {'input_layernorm.weight': 'attn_norm.weight', 'post_attention_layernorm.weight': 'ffn_norm.weight',
        'self_attn.q_proj.weight': 'attn_q.weight', 'self_attn.q_proj.bias': 'attn_q.bias',
        'self_attn.k_proj.weight': 'attn_k.weight', 'self_attn.k_proj.bias': 'attn_k.bias',
        'self_attn.v_proj.weight': 'attn_v.weight', 'self_attn.v_proj.bias': 'attn_v.bias',
        'self_attn.o_proj.weight': 'attn_output.weight', 'mlp.gate_proj.weight': 'ffn_gate.weight',
        'mlp.up_proj.weight': 'ffn_up.weight', 'mlp.down_proj.weight': 'ffn_down.weight'}

def nama_gguf(k):
    if k == 'model.embed_tokens.weight': return 'token_embd.weight'
    if k == 'model.norm.weight': return 'output_norm.weight'
    if k == 'lm_head.weight': return 'output.weight'
    m = re.match(r'model\.layers\.(\d+)\.(.+)$', k)
    return f'blk.{m.group(1)}.{peta[m.group(2)]}'

bobot = {}
for f in sorted(glob.glob(f'{src}/model-*.safetensors')):
    for k, v in mx.load(f).items():
        bobot[k] = v
bobot.pop('lm_head.weight', None) if cfg.get('tie_word_embeddings') else None

def tipe(nama, shape):
    if len(shape) == 1: return F32
    if nama in ('token_embd.weight', 'output.weight'): return Q8
    return Q8

r = gguf.GGUFReader(ref)
ntok = len(r.fields['tokenizer.ggml.tokens'].data)
assert ntok == bobot['model.embed_tokens.weight'].shape[0], (ntok, bobot['model.embed_tokens.weight'].shape)

wr = gguf.GGUFWriter(out, arch='qwen2')
wr.add_name('Qwen2.5-3B-Instruct krisis-ram judge')
wr.add_context_length(cfg['max_position_embeddings'])
wr.add_embedding_length(cfg['hidden_size'])
wr.add_block_count(cfg['num_hidden_layers'])
wr.add_feed_forward_length(cfg['intermediate_size'])
wr.add_head_count(cfg['num_attention_heads'])
wr.add_head_count_kv(cfg['num_key_value_heads'])
wr.add_rope_freq_base(cfg['rope_theta'])
wr.add_layer_norm_rms_eps(cfg['rms_norm_eps'])
wr.add_file_type(gguf.LlamaFileType.MOSTLY_Q8_0)
for f in r.fields.values():
    if not f.name.startswith('tokenizer.'):
        continue
    vt = f.types[0]
    if vt == gguf.GGUFValueType.ARRAY:
        sub = f.types[-1]
        val = [bytes(f.parts[i]) for i in f.data] if sub == gguf.GGUFValueType.STRING else [f.parts[i].tolist()[0] for i in f.data]
        wr.add_key_value(f.name, val, vt, sub_type=sub)
    elif vt == gguf.GGUFValueType.STRING:
        wr.add_key_value(f.name, bytes(f.parts[f.data[0]]), vt)
    else:
        wr.add_key_value(f.name, f.parts[f.data[0]].tolist()[0], vt)

urutan = [k for k in bobot]
for k in urutan:
    nm = nama_gguf(k); shape = tuple(bobot[k].shape); t = tipe(nm, shape)
    if t == F32:
        wr.add_tensor_info(nm, shape, np.dtype(np.float32), int(np.prod(shape)) * 4, raw_dtype=F32)
    else:
        bshape = quants.quant_shape_to_byte_shape(shape, t)
        wr.add_tensor_info(nm, bshape, np.dtype(np.uint8), int(np.prod(bshape)), raw_dtype=t)

wr.write_header_to_file(); wr.write_kv_data_to_file(); wr.write_ti_data_to_file()
for i, k in enumerate(urutan):
    nm = nama_gguf(k); W = np.array(bobot[k].astype(mx.float32)); t = tipe(nm, W.shape)
    wr.write_tensor_data(W if t == F32 else quants.quantize(W, t))
    del bobot[k]
    if i % 40 == 0:
        print(f'{i+1}/{len(urutan)} {nm}', flush=True)
wr.close()
print('selesai', len(urutan), 'tensor')
