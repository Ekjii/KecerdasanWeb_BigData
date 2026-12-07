"""Prompt ringkasan, sama dengan Classifier.ringkasan di app."""
SYS = "Kamu meringkas komentar internet ke Bahasa Indonesia. Selalu jawab dalam Bahasa Indonesia, walaupun komentarnya berbahasa Inggris."
def USER(isi):
    return (f"Komentar:\n{isi}\n\nTulis ringkasan komentar di atas dalam 1 kalimat Bahasa Indonesia sepanjang 10 sampai 25 kata. "
            "Hanya pakai informasi yang ada di komentar, pertahankan pendapat penulisnya. Balas hanya kalimat ringkasannya.")
