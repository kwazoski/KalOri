# 🧠 KalOri — ML Model Pipeline (Indonesian Food Classification)

Bagian dari aplikasi mobile **KalOri**: *"Kenali makananmu, hitung kalorimu."*

Pipeline ini melatih model computer vision untuk mengklasifikasi 13 makanan Indonesia menggunakan **Transfer Learning 2-tahap** dan mengekspornya ke format **TensorFlow Lite (`.tflite`)** untuk inferensi on-device pada aplikasi Flutter.

---

## 🍽️ 13 Kelas Makanan
1. `Ayam Goreng`
2. `Burger`
3. `French Fries`
4. `Gado-Gado`
5. `Ikan Goreng`
6. `Mie Goreng`
7. `Nasi Goreng`
8. `Nasi Padang`
9. `Pizza`
10. `Rawon`
11. `Rendang`
12. `Sate`
13. `Soto`

*Total: 6.500 gambar (500 gambar per kelas, rasio 80% train / 10% valid / 10% test).*

---

## 📂 Struktur Direktori

```text
ml/
├── requirements.txt            # Dependensi Python
├── train.py                    # Script training lengkap (CLI)
├── train.ipynb                 # Notebook interaktif (Jupyter & Google Colab ready)
├── evaluate.py                 # Evaluasi pada test set (Keras & TFLite)
├── evaluate_external.py        # Evaluasi pada foto makanan sendiri
├── export_tflite.py            # Ekspor Keras -> TFLite (dynamic-range & float16)
├── download_dataset.py         # Skrip unduh dataset Kaggle API (opsional)
├── data/
│   ├── dataset_gambar/         # Dataset utama (train/valid/test)
│   └── external_test/          # Foto makanan uji mandiri
├── outputs/
│   ├── checkpoints/            # Model tersimpan (.keras)
│   ├── figures/                # Kurva loss/accuracy
│   └── reports/                # Confusion matrix (PNG & CSV), report JSON
└── exported/
    ├── food_model.tflite       # Model TFLite siap pakai
    ├── labels.txt              # Label kelas
    └── model_metadata.json     # Metadata model
```

---

## ⚙️ 1. Setup Environment

Direkomendasikan menggunakan **Python 3.10+** dalam virtual environment:

```bash
# Buat virtual environment
python -m venv venv

# Aktivasi
# Windows:
.\venv\Scripts\activate
# Linux/macOS:
source venv/bin/activate

# Install dependensi
pip install -r requirements.txt
```

---

## 🏋️ 2. Cara Menjalankan Training

### Opsi A: Google Colab (Rekomendasi jika tidak punya GPU lokal)
1. Buka [Google Colab](https://colab.research.google.com/).
2. Upload file `train.ipynb`.
3. Pilih runtime **GPU T4** (`Runtime` -> `Change runtime type` -> `T4 GPU`).
4. Jalankan sel dari atas ke bawah.

### Opsi B: Menggunakan Skrip CLI Lokal
```bash
# Melatih kedua model (MobileNetV3-Large & EfficientNetB0) dan membandingkannya:
python train.py --arch both

# Atau melatih salah satu arsitektur saja:
python train.py --arch mobilenet --epochs-stage1 30 --epochs-stage2 50
python train.py --arch efficientnet --epochs-stage1 30 --epochs-stage2 50
```

### Strategi Training:
- **Normalisasi**: `tf.keras.layers.Rescaling(1./255)` terpasang langsung di dalam model graph (Flutter hanya perlu mengirimkan pixel 0–255).
- **Augmentasi**: Random flip horizontal, rotasi ~29°, random zoom, brightness, contrast.
- **Tahap 1 (Head-only)**: Backbone dibekukan (`trainable=False`), latih classification head dengan learning rate `1e-3` (Adam) & label smoothing `0.1`.
- **Tahap 2 (Fine-tuning)**: Buka 30% layer teratas backbone, latih dengan learning rate `1e-5` (Adam).
- **Callbacks**: `EarlyStopping` (patience 5–8), `ReduceLROnPlateau`, `ModelCheckpoint`.

---

## 📊 3. Evaluasi Model

### Evaluasi pada Test Set Bawaan
```bash
# Evaluasi model Keras:
python evaluate.py --model outputs/checkpoints/MobileNetV3Large_final.keras

# Evaluasi model TFLite (mengukur akurasi & latensi inferensi CPU):
python evaluate.py --model exported/food_model.tflite
```

Hasil evaluasi disimpan otomatis di `outputs/reports/`:
- `<model>_confusion_matrix.png` & `.csv`
- `<model>_classification_report.csv`
- `<model>_results.json`

### Evaluasi pada Dataset Foto Sendiri (External Test)
Kumpulkan foto makanan sendiri ke folder `data/external_test/<nama_kelas>/`, lalu jalankan:
```bash
python evaluate_external.py --model exported/food_model.tflite
```

---

## 📦 4. Ekspor ke TensorFlow Lite (`.tflite`)

```bash
# Ekspor dengan Dynamic Range Quantization (default, INT8 weights):
python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras

# Ekspor semua varian (dynamic-range dan float16):
python export_tflite.py --model outputs/checkpoints/MobileNetV3Large_final.keras --quantization all
```

Skrip ini akan:
1. Menyimpan model ke `exported/food_model.tflite` dan menyalinnya ke `assets/models/food_model.tflite`.
2. Menyinkronkan `labels.txt`.
3. Memperbarui `assets/models/model_metadata.json` (ukuran file, tanggal ekspor, arsitektur).

---

## 🔍 5. Spesifikasi Preprocessing untuk Flutter Parity

Agar prediksi di Flutter (`tflite_flutter`) identik dengan saat training:

| Parameter | Nilai | Catatan untuk Flutter |
|---|---|---|
| **Input Shape** | `[1, 224, 224, 3]` | Resize gambar input ke 224x224 piksel |
| **Color Format** | `RGB` | Pastikan urutan kanal adalah RGB (bukan BGR/RGBA) |
| **Data Type** | `Float32` | Tensor input bertipe `float32` |
| **Nilai Piksel** | `[0.0, 255.0]` | **Tidak perlu membagi 255 di Dart**. Layer `Rescaling(1./255)` sudah tertanam di dalam model TFLite. |
| **Output Tensor** | `[1, 13]` | Nilai probabilitas softmax untuk 13 kelas |
| **Urutan Label** | Sesuai `labels.txt` | Index output 0–12 cocok secara alfabetis |

---

## 📋 6. Tabel Perbandingan Model (Hasil Benchmark)

> *Catatan: Angka akurasi di bawah ini adalah template laporan resmi. Nilai aktual diisi setelah Anda menjalankan training di environment ber-GPU/Colab.*

| Arsitektur | Top-1 Accuracy | Top-3 Accuracy | Ukuran File (.tflite) | Rata-rata Latensi Inferensi | Status Rekomendasi |
|---|---|---|---|---|---|
| **MobileNetV3-Large** | *(isi setelah training)* | *(isi setelah training)* | ~8 - 11 MB | ~15 - 30 ms | Kandidat Utama |
| **EfficientNetB0** | *(isi setelah training)* | *(isi setelah training)* | ~10 - 15 MB | ~30 - 55 ms | Kandidat Pembanding |
