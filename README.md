#  KalOri

> **"Kenali makananmu, hitung kalorimu."**

**KalOri** adalah aplikasi mobile Flutter berbasis **Computer Vision on-device (TensorFlow Lite)** untuk mengenali makanan Indonesia secara langsung melalui kamera maupun galeri, mengestimasi nilai kalori dan makronutrien (protein, karbohidrat, lemak, serat), serta mencatat jurnal makan harian secara **100% offline-first**.

---

##  Fitur Utama

- **Live Camera Food Scanner**: Arahkan kamera ke makanan untuk mendapatkan deteksi jenis makanan, *confidence score*, dan estimasi gizi secara *real-time* di dalam viewfinder (berjalan di background `Isolate` agar UI tetap mulus), lengkap dengan pemilih porsi cepat dan tombol **Catat** 1-ketuk.
- **Galeri & Koreksi Manual**: Mendukung pemilihan foto dari galeri, menampilkan Top-3 prediksi AI, serta opsi koreksi manual dan pemilihan porsi (*Kecil / Sedang / Besar*).
- **Database Gizi Makanan (13 Kelas)**: Terisi otomatis (*seed*) untuk 13 kelas makanan (*Ayam Goreng, Burger, French Fries, Gado-Gado, Ikan Goreng, Mie Goreng, Nasi Goreng, Nasi Padang, Pizza, Rawon, Rendang, Sate, Soto*) dengan pencarian, filter kategori, dan referensi TKPI 2020 / USDA FoodData Central.
- **Jurnal Makan Harian (CRUD Lengkap)**: Navigasi tanggal, *Hero Calorie Ring*, pengelompokan per waktu makan (*Sarapan, Makan Siang, Makan Malam, Camilan*), tambah manual, edit porsi, serta hapus dengan opsi *Undo*.
- **Statistik & Grafik (`fl_chart`)**: Grafik batang tren kalori harian (7 hari & 30 hari) dibandingkan garis target harian, grafik donat proporsi makronutrien, serta statistik akurasi scan AI lokal.
- **Profil & Kalkulator Target Kalori**: Perhitungan kebutuhan kalori harian otomatis menggunakan rumus Mifflin-St Jeor berdasarkan usia, berat badan, tinggi badan, jenis kelamin, level aktivitas, dan tujuan.

---

##  Tech Stack

| Komponen | Teknologi |
|---|---|
| **Mobile App** | Flutter (Material 3, Light & Dark Mode) |
| **State Management** | Riverpod (`flutter_riverpod`) |
| **Navigasi** | `go_router` |
| **Inferensi AI On-Device** | `tflite_flutter` + `camera` + `image_picker` + `image` |
| **Database Lokal** | Drift (SQLite) |
| **Machine Learning** | Python 3.10+, TensorFlow / Keras (`MobileNetV3Small` / `MobileNetV3Large` / `EfficientNetB0`) |

---

##  Struktur Repositori

```text
.
├── README.md
├── .gitignore
├── assets/models/          # Output model & labels (sinkronisasi)
├── ml/                     # Pipeline training, evaluasi, dan ekspor TFLite
│   ├── train.ipynb         # Notebook training (Google Colab / Jupyter ready)
│   ├── train.py            # Script CLI training
│   ├── evaluate.py         # Evaluasi test set (Top-1/Top-3, confusion matrix)
│   ├── evaluate_external.py# Evaluasi pada dataset foto mandiri
│   ├── export_tflite.py    # Ekspor Keras → .tflite (dynamic_range / float16)
│   ├── download_dataset.py # Unduh dataset via Kaggle API (opsional)
│   └── requirements.txt
└── kalori/                 # Proyek aplikasi mobile Flutter
    ├── assets/
    │   ├── data/food_nutrition_seed.json
    │   ├── images/logo_placeholder.png
    │   └── models/{food_model.tflite, labels.txt, model_metadata.json}
    ├── lib/
    │   ├── core/           # Theme, constants, router, calorie calculator, widgets
    │   ├── data/           # Drift database, seeder, TFLite classifier service
    │   └── features/       # auth, scan, nutrition, journal, stats, profile, admin
    └── test/               # Unit & widget tests
```

---

##  Cara Menjalankan

### 1. Aplikasi Mobile (Flutter)
Pastikan Flutter SDK sudah terpasang dan emulator / HP Android (USB Debugging aktif) terhubung:

```bash
cd kalori
flutter pub get
flutter test
flutter run
```

Untuk membuat file APK release:
```bash
cd kalori
flutter build apk --release
```
Hasil APK tersedia di `kalori/build/app/outputs/flutter-apk/app-release.apk`.

### 2. Pipeline Training Model (Opsional)
Dokumentasi lengkap pipeline ML tersedia di [`ml/README.md`](ml/README.md). Secara singkat:
- **Google Colab**: Upload `ml/train.ipynb`, aktifkan runtime **T4 GPU**, lalu jalankan semua sel.
- **Lokal**:
  ```bash
  cd ml
  pip install -r requirements.txt
  python train.py --arch mobilenet_small
  python export_tflite.py --model outputs/checkpoints/MobileNetV3Small_final.keras
  ```

---

##  Roadmap Pengembangan
- [x] **Fase 1**: Pipeline Training & Ekspor TFLite (`ml/`) — `MobileNetV3Large` Float16 (Top-1 **95,08%**, Top-3 **99,54%**)
- [x] **Fase 2**: Fondasi Flutter, Tema Material 3, Drift SQLite, & Seed Nutrisi
- [x] **Fase 3**: Live Camera Scanner, Galeri, & Inferensi TFLite On-Device
- [x] **Fase 4**: CRUD Jurnal Makan Lengkap & Grafik Statistik (`fl_chart`)
- [x] **Fase 5**: Backend Firebase (Auth, Cloud Firestore, Storage, Security Rules), Abstraksi Offline-First, & Panel Admin