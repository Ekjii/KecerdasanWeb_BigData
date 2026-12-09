"""Gated DeltaNet versi "chunk" (paralel per potongan 64 token) untuk TRAINING Qwen3.5 di mlx.

mlx-lm 0.32 menjalankan rekurensi linear_attention saat training sebagai loop per token (gated_delta_ops): ±4.000 token x 24
lapisan = ratusan ribu operasi kecil → kehabisan memori GPU / batas jumlah buffer Metal di Mac 24 GB. Versi ini memakai
algoritma chunk yang sama dengan rujukan Hugging Face transformers (torch_chunk_gated_delta_rule, Qwen3-Next/Qwen3.5):
di dalam potongan dihitung dengan perkalian matriks, antar-potongan dengan rekurensi state. Hasil matematikanya sama dengan
loop per token (dicek oleh uji_deltanet.py); dipakai hanya saat training (inferensi tetap kernel Metal bawaan).
Konvensi mlx: q sudah diskalakan (normalize_qk), state berbentuk [B, H, Dv, Dk].
"""
import mlx.core as mx
import mlx.nn as nn

C = 64


def chunk_gated_delta(q, k, v, log_g, beta, state):
    """q,k: [B,T,H,Dk] (sudah diulang ke Hv), v: [B,T,H,Dv], log_g, beta: [B,T,H], state: [B,H,Dv,Dk] → y [B,T,H,Dv], state."""
    dt = q.dtype
    B, T, H, Dk = q.shape
    Dv = v.shape[-1]
    pad = (C - T % C) % C
    f = lambda x: x.astype(mx.float32).swapaxes(1, 2)          # → [B,H,T,...]
    q, k, v, beta, log_g = f(q), f(k), f(v), f(beta[..., None])[..., 0], f(log_g[..., None])[..., 0]
    if pad:
        q, k, v = [mx.pad(x, [(0, 0), (0, 0), (0, pad), (0, 0)]) for x in (q, k, v)]
        beta, log_g = [mx.pad(x, [(0, 0), (0, 0), (0, pad)]) for x in (beta, log_g)]
    N = (T + pad) // C
    k_beta = k * beta[..., None]
    v_beta = v * beta[..., None]
    rs = lambda x: x.reshape(B, H, N, C, x.shape[-1])
    q, k, v, k_beta, v_beta = rs(q), rs(k), rs(v), rs(k_beta), rs(v_beta)
    g = log_g.reshape(B, H, N, C).cumsum(axis=-1)
    tril = mx.tril(mx.ones((C, C), dtype=mx.bool_))
    strict = mx.tril(mx.ones((C, C), dtype=mx.bool_), k=-1)
    diff = g[..., :, None] - g[..., None, :]
    decay = mx.where(tril, mx.exp(mx.where(tril, diff, 0.0)), 0.0)          # [B,H,N,C,C]
    A = mx.where(strict, -((k_beta @ k.swapaxes(-1, -2)) * decay), 0.0)
    # (I - A)^-1 lewat substitusi maju baris demi baris (sama dengan rujukan HF)
    rows = [A[..., 0, :]]
    for i in range(1, C):
        row = A[..., i, :]
        prev = mx.stack(rows, axis=-2)                                        # [B,H,N,i,C]
        rows.append(row + (row[..., None, :i] @ prev)[..., 0, :])
    attn = mx.stack(rows, axis=-2) + mx.eye(C)
    v_c = attn @ v_beta                                                       # [B,H,N,C,Dv]
    k_cumdecay = attn @ (k_beta * mx.exp(g)[..., None])                       # [B,H,N,C,Dk]
    S = state.astype(mx.float32).swapaxes(-1, -2)                             # [B,H,Dk,Dv]
    outs = []
    for n in range(N):
        q_i, k_i, gi = q[:, :, n], k[:, :, n], g[:, :, n]
        a_i = mx.where(tril, (q_i @ k_i.swapaxes(-1, -2)) * decay[:, :, n], 0.0)
        v_new = v_c[:, :, n] - k_cumdecay[:, :, n] @ S
        outs.append((q_i * mx.exp(gi)[..., None]) @ S + a_i @ v_new)
        S = S * mx.exp(gi[..., -1])[..., None, None] + (k_i * mx.exp(gi[..., -1:] - gi)[..., None]).swapaxes(-1, -2) @ v_new
    y = mx.stack(outs, axis=2).reshape(B, H, N * C, Dv)[:, :, :T].swapaxes(1, 2)
    return y.astype(dt), S.swapaxes(-1, -2)


def pasang():
    """Ganti gated_delta_update di qwen3_5 supaya jalur training (use_kernel=False, tanpa mask) memakai versi chunk."""
    from mlx_lm.models import qwen3_5, gated_delta as gd
    asli = qwen3_5.gated_delta_update

    def gated_delta_update(q, k, v, a, b, A_log, dt_bias, state=None, mask=None, *, use_kernel=True, **kw):
        if use_kernel or mask is not None or kw:
            return asli(q, k, v, a, b, A_log, dt_bias, state, mask, use_kernel=use_kernel, **kw)
        beta = mx.sigmoid(b)
        log_g = -mx.exp(A_log.astype(mx.float32)) * nn.softplus(a + dt_bias)
        B, _, Hk, Dk = q.shape
        Hv, Dv = v.shape[-2:]
        if state is None:
            state = mx.zeros((B, Hv, Dv, Dk), dtype=mx.float32)
        if (r := Hv // Hk) > 1:
            q, k = mx.repeat(q, r, -2), mx.repeat(k, r, -2)
        return chunk_gated_delta(q, k, v, log_g, beta, state)

    qwen3_5.gated_delta_update = gated_delta_update
