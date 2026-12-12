# ☁️ Panduan Setup Cloud Backend Firebase untuk KalOri

Aplikasi **KalOri** dirancang dengan arsitektur **Offline-First**:
- **Tanpa Firebase**: Seluruh fitur pengguna (Live Camera CV Scan, Database Gizi, Jurnal Makan, Statistik `fl_chart`, Profil) serta **Mode Admin Lokal** tetap berjalan **100% penuh tanpa error**.
- **Dengan Firebase**: Sinkronisasi Katalog Gizi TKPI antar perangkat, Backup Jurnal Makan ke Cloud, Autentikasi Admin Cloud, dan pengumpulan telemetri akurasi model (`model_logs`) otomatis aktif.

---

## Langkah Menghubungkan Proyek Firebase Anda (~5 Menit)

### 1. Buat Proyek di Firebase Console
1. Buka [Firebase Console](https://console.firebase.google.com/) → klik **Create a project** (misal: `kalori-id`).
2. Di menu kiri, aktifkan 3 layanan berikut:
   - **Build → Authentication** → *Get started* → aktifkan provider **Email/Password**.
   - **Build → Firestore Database** → *Create database* → pilih lokasi terdekat (mis. `asia-southeast2` Jakarta).
   - **Build → Storage** *(opsional, untuk foto koreksi makanan)* → *Get started*.

### 2. Hubungkan Aplikasi Flutter (`kalori/`)
Cara paling praktis menggunakan FlutterFire CLI (atau unduh `google-services.json` manual):

#### Opsi A: Otomatis dengan `flutterfire configure`
```powershell
dart pub global activate flutterfire_cli
cd kalori
flutterfire configure --project=<PROJECT_ID_ANDA>
```

#### Opsi B: Manual untuk Android (`google-services.json`)
1. Di Firebase Console → **Project Settings** → **Add app (Android)**.
2. Masukkan Android package name: **`com.example.kalori`**.
3. Unduh file **`google-services.json`** dan taruh di:
   `kalori/android/app/google-services.json`
4. Tambahkan plugin Google Services di `kalori/android/settings.gradle.kts`:
   ```kotlin
   id("com.google.gms.google-services") version "4.4.2" apply false
   ```
   dan di `kalori/android/app/build.gradle.kts` bagian `plugins`:
   ```kotlin
   id("com.google.gms.google-services")
   ```

### 3. Deploy Security Rules (`firestore.rules` & `storage.rules`)
Dari root repositori ini:
```powershell
npx -y firebase-tools@latest deploy --only firestore:rules,storage --project <PROJECT_ID_ANDA>
```

### 4. Menambahkan Akun Admin Pertama
1. Buka aplikasi **KalOri** → **Profil** → ikon **Login** → daftar akun dengan email Anda.
2. Buka **Firebase Console → Authentication** → salin **User UID** akun Anda.
3. Buka **Firestore Database** → buat koleksi bernama **`admins`** → buat dokumen dengan **Document ID = `<UID_ANDA>`** dan isi field:
   - `active`: `true` *(boolean)*
   - `email`: `"email_anda@domain.com"` *(string)*
4. Login ulang di aplikasi **KalOri** — akun Anda otomatis berstatus **Cloud Admin** dan dapat mempublikasikan pembaruan data gizi TKPI ke seluruh pengguna!
