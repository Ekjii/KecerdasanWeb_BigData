"""Dashboard Sentimen Krisis RAM (lokal, Streamlit).

Jalankan dari root repo:
    streamlit run dashboard/app.py
lalu buka http://localhost:8501
"""
from pathlib import Path

import pandas as pd
import plotly.express as px
import streamlit as st

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "database"
KOMENTAR_CSV = DATA / "krisis_ram_komentar.csv"
BERITA_CSV = DATA / "krisis_ram_berita.csv"

SENTIMEN = ["Negatif", "Netral", "Positif"]
# sama dengan app Sentimen Lab: hijau (positif), putih (netral), merah (negatif)
WARNA = {"Negatif": "#FF3B30", "Netral": "#F2F2F7", "Positif": "#34C759"}
GARIS_NETRAL = "#8E8E93"  # outline batang netral & warna garis tren netral, biar kelihatan di latar putih
ASPEK = ["Harga", "Stok & Suplai", "Dampak AI/HBM", "Performa/Teknis"]

st.set_page_config(page_title="Sentimen Krisis RAM", page_icon=":material/bar_chart:", layout="wide")


@st.cache_data
def muat(path: Path) -> pd.DataFrame:
    df = pd.read_csv(path, encoding="utf-8-sig", parse_dates=["tanggal"])
    return df


def bar_sentimen(df: pd.DataFrame, kolom: str, judul: str):
    hitung = df[kolom].value_counts().reindex(SENTIMEN, fill_value=0).rename_axis("Sentimen").reset_index(name="Jumlah")
    total = max(int(hitung["Jumlah"].sum()), 1)
    hitung["Label"] = hitung["Jumlah"].map(lambda n: f"{n} ({n / total:.0%})")
    fig = px.bar(hitung, x="Sentimen", y="Jumlah", color="Sentimen", text="Label",
                 color_discrete_map=WARNA, category_orders={"Sentimen": SENTIMEN}, title=judul)
    fig.update_traces(textposition="outside", cliponaxis=False, marker_line_width=0)
    fig.update_traces(selector=dict(name="Netral"), marker_line_color=GARIS_NETRAL, marker_line_width=1)
    fig.update_layout(showlegend=False, yaxis_title=None, xaxis_title=None, margin=dict(t=50, b=10))
    return fig


def stacked(df: pd.DataFrame, kolom_grup: str, kolom_sentimen: str, judul: str, urutan=None):
    tab = df.groupby([kolom_grup, kolom_sentimen]).size().reset_index(name="Jumlah")
    fig = px.bar(tab, y=kolom_grup, x="Jumlah", color=kolom_sentimen, orientation="h", text="Jumlah",
                 color_discrete_map=WARNA, title=judul,
                 category_orders={kolom_sentimen: SENTIMEN, kolom_grup: urutan or sorted(tab[kolom_grup].unique())})
    fig.update_traces(textposition="inside", insidetextanchor="middle", marker_line_color="white", marker_line_width=2)
    fig.update_traces(selector=dict(name="Netral"), marker_line_color=GARIS_NETRAL, marker_line_width=1)
    fig.update_layout(yaxis_title=None, xaxis_title=None, legend_title=None, margin=dict(t=50, b=10),
                      legend=dict(orientation="h", yanchor="bottom", y=1.02, xanchor="right", x=1))
    return fig


def tren(df: pd.DataFrame, kolom_sentimen: str, judul: str):
    bulan = (df.assign(Bulan=df["tanggal"].dt.to_period("M").dt.to_timestamp())
               .groupby(["Bulan", kolom_sentimen]).size().reset_index(name="Jumlah"))
    fig = px.line(bulan, x="Bulan", y="Jumlah", color=kolom_sentimen, markers=True, title=judul,
                  color_discrete_map=WARNA, category_orders={kolom_sentimen: SENTIMEN})
    fig.update_traces(line_width=2, marker_size=8)
    fig.update_traces(selector=dict(name="Netral"), line_color=GARIS_NETRAL, marker_color=GARIS_NETRAL)
    fig.update_layout(yaxis_title=None, xaxis_title=None, legend_title=None, hovermode="x unified", margin=dict(t=50, b=10))
    return fig


if not KOMENTAR_CSV.exists() or not BERITA_CSV.exists():
    st.error("File CSV belum ada. Jalankan dulu workflow n8n (`./jalankan_n8n.sh execute`).")
    st.stop()

komentar = muat(KOMENTAR_CSV)
berita = muat(BERITA_CSV)

st.title("Dashboard Sentimen Krisis RAM & Memory")
st.caption(
    "Sumber: komentar YouTube (YouTube Data API v3), Hacker News (HN Search API by Algolia), Bluesky (API publik), "
    "Mastodon (API publik); berita acuan Google News RSS & HN Stories · Crawling: n8n · "
    "Klasifikasi: Ollama `qwen2.5:14b-krisis-ram` (lokal) · "
    f"Data: {min(komentar['tanggal'].min(), berita['tanggal'].min()):%d %b %Y} – "
    f"{max(komentar['tanggal'].max(), berita['tanggal'].max()):%d %b %Y}"
)

# ---------------- Filter ----------------
with st.sidebar:
    st.header("Filter")
    pilih_source = st.multiselect("Source komentar", sorted(komentar["source"].unique()),
                                  default=sorted(komentar["source"].unique()))
    pilih_aspek = st.multiselect("Aspek", ASPEK, default=ASPEK)
    semua_tgl = pd.concat([komentar["tanggal"], berita["tanggal"]])
    tgl_min, tgl_max = semua_tgl.min().date(), semua_tgl.max().date()
    rentang = st.date_input("Rentang tanggal", value=(tgl_min, tgl_max), min_value=tgl_min, max_value=tgl_max)
    st.divider()
    st.markdown("**Catatan:** tabel & chart utama hanya memakai **komentar asli**. "
                "Berita (Google News, HN Stories) dipisah sebagai acuan karena tidak punya isi komentar.")

if isinstance(rentang, tuple) and len(rentang) == 2:
    awal, akhir = pd.Timestamp(rentang[0]), pd.Timestamp(rentang[1])
else:
    awal, akhir = pd.Timestamp(tgl_min), pd.Timestamp(tgl_max)

k = komentar[komentar["source"].isin(pilih_source) & komentar["aspek_utama"].isin(pilih_aspek)
             & komentar["tanggal"].between(awal, akhir)]

tab_komentar, tab_berita = st.tabs(["Komentar asli (utama)", "Berita (acuan)"])

# ---------------- Komentar ----------------
with tab_komentar:
    total = len(k)
    c1, c2, c3, c4 = st.columns(4)
    c1.metric("Total komentar", f"{total}")
    c2.metric("Negatif", f"{(k['sentimen_komentar'] == 'Negatif').mean():.0%}" if total else "–")
    c3.metric("Netral", f"{(k['sentimen_komentar'] == 'Netral').mean():.0%}" if total else "–")
    c4.metric("Positif", f"{(k['sentimen_komentar'] == 'Positif').mean():.0%}" if total else "–")

    if total == 0:
        st.info("Tidak ada data untuk filter ini.")
    else:
        kiri, kanan = st.columns([1, 1.4])
        kiri.plotly_chart(bar_sentimen(k, "sentimen_komentar", "Distribusi sentimen komentar"), width="stretch")
        kanan.plotly_chart(stacked(k, "source", "sentimen_komentar", "Sentimen per source"), width="stretch")
        kiri2, kanan2 = st.columns([1.4, 1])
        kiri2.plotly_chart(stacked(k, "aspek_utama", "sentimen_komentar", "Sentimen per aspek", urutan=ASPEK), width="stretch")
        kanan2.plotly_chart(tren(k, "sentimen_komentar", "Jumlah komentar per bulan"), width="stretch")

    st.subheader("Tabel komentar")
    tabel = (k.sort_values("nomor")[["nomor", "judul_berita", "isi_komentar", "sentimen_komentar", "source"]]
               .rename(columns={"nomor": "Nomor", "judul_berita": "Judul berita", "isi_komentar": "Isi Komentar",
                                "sentimen_komentar": "Sentimen Komentar", "source": "Source"}))
    st.dataframe(tabel, hide_index=True, width="stretch", height=520,
                 column_config={"Nomor": st.column_config.NumberColumn(width="small"),
                                "Judul berita": st.column_config.TextColumn(width="medium"),
                                "Isi Komentar": st.column_config.TextColumn(width="large"),
                                "Sentimen Komentar": st.column_config.TextColumn(width="medium"),
                                "Source": st.column_config.TextColumn(width="small")})
    st.download_button("Unduh tabel (CSV)", tabel.to_csv(index=False).encode("utf-8-sig"),
                       file_name="tabel_komentar_krisis_ram.csv", mime="text/csv")

# ---------------- Berita ----------------
with tab_berita:
    b = berita[berita["aspek_utama"].isin(pilih_aspek) & berita["tanggal"].between(awal, akhir)]
    st.caption("Sentimen judul berita sebagai pembanding. Bukan komentar pembaca.")
    c1, c2 = st.columns(2)
    c1.metric("Total berita", f"{len(b)}")
    c2.metric("Judul bernada negatif", f"{(b['sentimen_berita'] == 'Negatif').mean():.0%}" if len(b) else "–")
    if len(b):
        kiri, kanan = st.columns([1, 1.4])
        kiri.plotly_chart(bar_sentimen(b, "sentimen_berita", "Distribusi sentimen judul berita"), width="stretch")
        kanan.plotly_chart(stacked(b, "source", "sentimen_berita", "Sentimen berita per source"), width="stretch")
    st.dataframe(
        b.sort_values("nomor")[["nomor", "tanggal", "judul_berita", "sentimen_berita", "aspek_utama", "source"]]
         .rename(columns={"nomor": "Nomor", "tanggal": "Tanggal", "judul_berita": "Judul berita",
                          "sentimen_berita": "Sentimen", "aspek_utama": "Aspek", "source": "Source"}),
        hide_index=True, width="stretch", height=420,
        column_config={"Tanggal": st.column_config.DateColumn(format="YYYY-MM-DD")})
