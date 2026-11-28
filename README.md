# VERA — Sistem Absensi Pengenalan Wajah

VERA adalah sistem absensi berbasis pengenalan wajah (Flutter + Flask + DeepFace + SQLite) dengan manajemen CRUD penuh untuk **Karyawan** dan **Admin**.

## Struktur Proyek

```
vera/
├── vera_backend/
│   ├── app_server.py        # Flask REST API + DeepFace face recognition (endpoint /absen tetap utuh)
│   ├── database.py          # SQLite (vera.db) dengan 3 tabel: user, dataset, log_absen
│   ├── database_wajah/      # Folder foto wajah untuk DeepFace (otomatis disinkron dari tabel dataset)
│   ├── requirements.txt     # Dependensi Python
│   ├── Procfile             # Siap deploy ke Railway / Render / Heroku
│   └── .env.example         # Contoh environment variable produksi
└── vera_app/                # Aplikasi Flutter (Android, iOS, Web, Desktop)
    └── lib/
        ├── main.dart
        ├── models/vera_models.dart
        ├── service/
        │   ├── session_manager.dart
        │   ├── absen_service.dart
        │   └── vera_api_service.dart
        └── ui/
            ├── login_page.dart              # Universal Login (Admin & Karyawan)
            ├── register_page.dart           # Daftar khusus Karyawan + Foto Wajah Base64
            ├── face_capture_page.dart       # Kamera pengambil foto wajah -> Base64
            ├── employee_dashboard_page.dart # Dashboard Overview, Riwayat, Profil & Dataset
            ├── admin_dashboard_page.dart    # Panel Admin: Verifikasi Absen & CRUD penuh
            └── absen_page.dart              # Live Liveness ML Kit + Absen Wajah (kode inti utuh)
```

## Database (SQLite — `vera.db`)

Database otomatis dibuat saat `app_server.py` pertama kali dijalankan, terdiri dari 3 tabel:
1. **`user`** — Menyimpan data akun (`id`, `username`, `email`, `password_hash`, `role` [`admin`/`karyawan`], `status`, `created_at`, `updated_at`).
2. **`dataset`** — Menyimpan foto wajah user dalam format `image_base64` (dan `image_blob` binary) beserta `user_id` dan `file_name`. Setiap foto baru otomatis disinkronkan ke `database_wajah/` dan membersihkan cache `.pkl`/`.npz` DeepFace agar langsung dikenali.
3. **`log_absen`** — Menyimpan riwayat absensi hasil pengenalan wajah (`user_id`, `nama_terdeteksi`, `tipe_absen`, `waktu_absen`, `confidence_score`, `foto_absen_base64`, `status_verifikasi` [`pending`/`disetujui`/`ditolak`], `catatan_admin`, `verified_by`, `verified_at`).

### Akun Admin Default
- **Username**: `admin` (atau email `admin@vera.app`)
- **Password**: `admin123`

*(Disarankan mengganti password admin setelah login pertama melalui Panel Admin → Users.)*

## Cara Menjalankan Lokal

### 1. Backend (`vera_backend`)
```bash
cd vera_backend
pip install -r requirements.txt
python app_server.py
```
Server berjalan di `http://0.0.0.0:5000`.

### 2. Aplikasi Flutter (`vera_app`)
```bash
cd vera_app
flutter pub get
flutter run
```
Default alamat server pada aplikasi adalah `http://10.0.2.2:5000` (Emulator Android). Jika memakai HP fisik atau server hosting, ketuk ikon **Pengaturan (⚙)** di pojok kanan atas halaman Login untuk mengganti URL server tanpa perlu compile ulang.

## Hosting Backend Tanpa Ribet
Karena menggunakan **SQLite** (tanpa server database terpisah), folder `vera_backend/` bisa langsung di-deploy ke **Railway**, **Render**, **Fly.io**, atau **VPS**:
- Start command: `gunicorn app_server:app --bind 0.0.0.0:$PORT --timeout 180 --workers 1`
- Pastikan set environment variable `VERA_SECRET_KEY` di dashboard hosting.
