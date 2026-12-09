"""Cek deltanet_chunk.chunk_gated_delta == loop per token mlx-lm (gated_delta_ops), nilai & gradien."""
import mlx.core as mx, mlx.nn as nn
from mlx_lm.models import gated_delta as gd
from deltanet_chunk import chunk_gated_delta
mx.random.seed(0)
B, T, H, Dk, Dv = 1, 150, 4, 32, 32
q = mx.random.normal((B, T, H, Dk)) * Dk ** -0.5; k = mx.random.normal((B, T, H, Dk)); k = k / mx.linalg.norm(k, axis=-1, keepdims=True)
v = mx.random.normal((B, T, H, Dv)); a = mx.random.normal((B, T, H)); b = mx.random.normal((B, T, H))
A_log = mx.random.normal((H,)); dt_bias = mx.random.normal((H,)); s0 = mx.random.normal((B, H, Dv, Dk)) * 0.1
lg = lambda a: -mx.exp(A_log) * nn.softplus(a + dt_bias)
def ref(q, k, v, a):
    y, s = gd.gated_delta_ops(q, k, v, mx.exp(lg(a)), mx.sigmoid(b), s0); return y, s
def chk(q, k, v, a):
    return chunk_gated_delta(q, k, v, lg(a), mx.sigmoid(b), s0)
for fn in (ref, chk):
    pass
y1, s1 = ref(q, k, v, a); y2, s2 = chk(q, k, v, a)
print("maks selisih y", mx.abs(y1 - y2).max().item(), "state", mx.abs(s1 - s2).max().item(), "skala y", mx.abs(y1).max().item())
L = lambda fn: (lambda q, k, v, a: (fn(q, k, v, a)[0] * mx.cos(mx.arange(Dv))).sum() + fn(q, k, v, a)[1].sum())
g1 = mx.grad(L(ref), argnums=(0, 1, 2, 3))(q, k, v, a); g2 = mx.grad(L(chk), argnums=(0, 1, 2, 3))(q, k, v, a)
for n, x, y in zip("qkva", g1, g2):
    print("grad", n, mx.abs(x - y).max().item(), "skala", mx.abs(x).max().item())
