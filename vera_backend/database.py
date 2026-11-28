import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import time
from datetime import datetime, timezone, timedelta

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DB_FILE = os.environ.get("VERA_DB_PATH", os.path.join(BASE_DIR, "vera.db"))
FACE_DB_PATH = os.path.join(BASE_DIR, "database_wajah")
SECRET_KEY = os.environ.get("VERA_SECRET_KEY", "vera-secret-key-change-in-production")
TOKEN_EXPIRY_SECONDS = int(os.environ.get("VERA_TOKEN_EXPIRY", str(60 * 60 * 24 * 7)))  # 7 hari
WIB = timezone(timedelta(hours=7))


def now_iso() -> str:
    return datetime.now(WIB).strftime("%Y-%m-%d %H:%M:%S")


def today_date() -> str:
    return datetime.now(WIB).strftime("%Y-%m-%d")


def get_connection(db_path: str = None) -> sqlite3.Connection:
    conn = sqlite3.connect(db_path or DB_FILE)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON;")
    conn.execute("PRAGMA journal_mode = WAL;")
    return conn


# ==============================================================================
# PASSWORD & TOKEN UTILITIES (Zero External Dependencies)
# ==============================================================================

def hash_password(password: str) -> str:
    salt = secrets.token_hex(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 120000)
    return f"pbkdf2_sha256${salt}${dk.hex()}"


def verify_password(password: str, stored_hash: str) -> bool:
    try:
        parts = stored_hash.split("$")
        if len(parts) != 3 or parts[0] != "pbkdf2_sha256":
            return False
        _, salt, expected_hex = parts
        dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 120000)
        return hmac.compare_digest(dk.hex(), expected_hex)
    except Exception:
        return False


def create_token(user_id: int, username: str, role: str) -> str:
    payload = {
        "uid": user_id,
        "username": username,
        "role": role,
        "exp": int(time.time()) + TOKEN_EXPIRY_SECONDS,
    }
    payload_b64 = base64.urlsafe_b64encode(
        json.dumps(payload, separators=(",", ":")).encode("utf-8")
    ).decode("utf-8").rstrip("=")
    sig = hmac.new(SECRET_KEY.encode("utf-8"), payload_b64.encode("utf-8"), hashlib.sha256).hexdigest()
    return f"{payload_b64}.{sig}"


def verify_token(token: str):
    try:
        if not token or "." not in token:
            return None
        payload_b64, sig = token.split(".", 1)
        expected_sig = hmac.new(
            SECRET_KEY.encode("utf-8"), payload_b64.encode("utf-8"), hashlib.sha256
        ).hexdigest()
        if not hmac.compare_digest(sig, expected_sig):
            return None
        padding = "=" * (-len(payload_b64) % 4)
        payload = json.loads(base64.urlsafe_b64decode(payload_b64 + padding).decode("utf-8"))
        if payload.get("exp", 0) < int(time.time()):
            return None
        return payload
    except Exception:
        return None


# ==============================================================================
# BASE64 & DEEPFACE FOLDER SYNC HELPERS
# ==============================================================================

def clean_base64_image(raw_b64: str):
    """Strip data URI prefix if present and return (pure_b64, raw_bytes, mime_type)."""
    if not raw_b64 or not isinstance(raw_b64, str):
        raise ValueError("Data foto base64 kosong.")
    mime_type = "image/jpeg"
    b64_str = raw_b64.strip()
    if b64_str.startswith("data:") and "," in b64_str:
        header, b64_str = b64_str.split(",", 1)
        match = re.search(r"data:([^;]+);base64", header)
        if match:
            mime_type = match.group(1)
    # Remove whitespace/newlines
    b64_str = re.sub(r"\s+", "", b64_str)
    try:
        raw_bytes = base64.b64decode(b64_str, validate=True)
    except Exception as exc:
        raise ValueError(f"Format base64 tidak valid: {exc}") from exc
    if len(raw_bytes) == 0:
        raise ValueError("Isi gambar base64 kosong.")
    return b64_str, raw_bytes, mime_type


def sanitize_username(username: str) -> str:
    return re.sub(r"[^a-zA-Z0-9]", "", username.strip().lower())


def invalidate_deepface_cache(face_db_path: str = None):
    """Hapus file cache representasi DeepFace (.pkl / .npz) agar wajah baru langsung terbaca."""
    target_dir = face_db_path or FACE_DB_PATH
    if not os.path.isdir(target_dir):
        return
    for fname in os.listdir(target_dir):
        if fname.startswith("ds_model_") and (fname.endswith(".pkl") or fname.endswith(".npz")):
            try:
                os.remove(os.path.join(target_dir, fname))
            except OSError:
                pass


def save_dataset_image_to_face_dir(file_name: str, raw_bytes: bytes, face_db_path: str = None) -> str:
    target_dir = face_db_path or FACE_DB_PATH
    os.makedirs(target_dir, exist_ok=True)
    full_path = os.path.join(target_dir, file_name)
    with open(full_path, "wb") as f:
        f.write(raw_bytes)
    invalidate_deepface_cache(target_dir)
    return full_path


def remove_dataset_image_from_face_dir(file_name: str, face_db_path: str = None):
    target_dir = face_db_path or FACE_DB_PATH
    full_path = os.path.join(target_dir, file_name)
    if os.path.isfile(full_path):
        try:
            os.remove(full_path)
            invalidate_deepface_cache(target_dir)
        except OSError:
            pass


# ==============================================================================
# SCHEMA INITIALIZATION (3 TABEL: user, dataset, log_absen)
# ==============================================================================

def init_db(db_path: str = None):
    conn = get_connection(db_path)
    try:
        cur = conn.cursor()

        # 1. Tabel user
        cur.execute("""
            CREATE TABLE IF NOT EXISTS user (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                username TEXT NOT NULL UNIQUE,
                email TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                role TEXT NOT NULL DEFAULT 'karyawan' CHECK(role IN ('admin', 'karyawan')),
                status TEXT NOT NULL DEFAULT 'aktif' CHECK(status IN ('aktif', 'nonaktif')),
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
        """)

        # 2. Tabel dataset (menyimpan foto wajah user dalam format base64 & binary blob)
        cur.execute("""
            CREATE TABLE IF NOT EXISTS dataset (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL,
                file_name TEXT NOT NULL,
                mime_type TEXT NOT NULL DEFAULT 'image/jpeg',
                image_base64 TEXT NOT NULL,
                image_blob BLOB,
                created_at TEXT NOT NULL,
                FOREIGN KEY (user_id) REFERENCES user(id) ON DELETE CASCADE
            );
        """)

        # 3. Tabel log_absen
        cur.execute("""
            CREATE TABLE IF NOT EXISTS log_absen (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER,
                nama_terdeteksi TEXT NOT NULL,
                tipe_absen TEXT NOT NULL DEFAULT 'masuk' CHECK(tipe_absen IN ('masuk', 'pulang')),
                waktu_absen TEXT NOT NULL,
                confidence_score REAL,
                foto_absen_base64 TEXT,
                status_verifikasi TEXT NOT NULL DEFAULT 'pending' CHECK(status_verifikasi IN ('pending', 'disetujui', 'ditolak')),
                catatan_admin TEXT NOT NULL DEFAULT '',
                verified_by INTEGER,
                verified_at TEXT,
                created_at TEXT NOT NULL,
                FOREIGN KEY (user_id) REFERENCES user(id) ON DELETE SET NULL,
                FOREIGN KEY (verified_by) REFERENCES user(id) ON DELETE SET NULL
            );
        """)

        cur.execute("CREATE INDEX IF NOT EXISTS idx_dataset_user_id ON dataset(user_id);")
        cur.execute("CREATE INDEX IF NOT EXISTS idx_log_absen_user_id ON log_absen(user_id);")
        cur.execute("CREATE INDEX IF NOT EXISTS idx_log_absen_status ON log_absen(status_verifikasi);")
        cur.execute("CREATE INDEX IF NOT EXISTS idx_log_absen_waktu ON log_absen(waktu_absen);")

        # Seed default admin jika belum ada admin sama sekali
        cur.execute("SELECT id FROM user WHERE role = 'admin' LIMIT 1;")
        if cur.fetchone() is None:
            ts = now_iso()
            cur.execute(
                """
                INSERT INTO user (username, email, password_hash, role, status, created_at, updated_at)
                VALUES (?, ?, ?, 'admin', 'aktif', ?, ?)
                """,
                ("admin", "admin@vera.app", hash_password("admin123"), ts, ts),
            )

        conn.commit()
    finally:
        conn.close()


# ==============================================================================
# SERIALIZERS
# ==============================================================================

def serialize_user(row) -> dict:
    if row is None:
        return None
    return {
        "id": row["id"],
        "username": row["username"],
        "email": row["email"],
        "role": row["role"],
        "status": row["status"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def serialize_dataset(row, include_base64: bool = True) -> dict:
    if row is None:
        return None
    data = {
        "id": row["id"],
        "user_id": row["user_id"],
        "file_name": row["file_name"],
        "mime_type": row["mime_type"],
        "created_at": row["created_at"],
    }
    if "username" in row.keys():
        data["username"] = row["username"]
    if "email" in row.keys():
        data["email"] = row["email"]
    if include_base64:
        data["image_base64"] = row["image_base64"]
    return data


def serialize_log_absen(row, include_foto: bool = False) -> dict:
    if row is None:
        return None
    data = {
        "id": row["id"],
        "user_id": row["user_id"],
        "nama_terdeteksi": row["nama_terdeteksi"],
        "tipe_absen": row["tipe_absen"],
        "waktu_absen": row["waktu_absen"],
        "confidence_score": row["confidence_score"],
        "status_verifikasi": row["status_verifikasi"],
        "catatan_admin": row["catatan_admin"],
        "verified_by": row["verified_by"],
        "verified_at": row["verified_at"],
        "created_at": row["created_at"],
    }
    if "username" in row.keys():
        data["username"] = row["username"]
    if "email" in row.keys():
        data["email"] = row["email"]
    if "verified_by_username" in row.keys():
        data["verified_by_username"] = row["verified_by_username"]
    if include_foto:
        data["foto_absen_base64"] = row["foto_absen_base64"]
    else:
        data["has_foto"] = bool(row["foto_absen_base64"])
    return data


# ==============================================================================
# BUSINESS OPERATIONS (AUTH, USER, DATASET, LOG_ABSEN)
# ==============================================================================

def register_employee(
    username: str,
    email: str,
    password: str,
    foto_base64: str,
    db_path: str = None,
    face_db_path: str = None,
) -> dict:
    """Daftar akun khusus karyawan: data akun ke tabel `user`, foto base64 ke tabel `dataset` + sync ke `database_wajah/`."""
    username_clean = username.strip()
    email_clean = email.strip().lower()
    if not username_clean or len(username_clean) < 3:
        raise ValueError("Username minimal 3 karakter.")
    if not re.match(r"^[a-zA-Z0-9._-]+$", username_clean):
        raise ValueError("Username hanya boleh huruf, angka, titik, garis bawah, atau strip.")
    if not email_clean or "@" not in email_clean:
        raise ValueError("Format email tidak valid.")
    if not password or len(password) < 6:
        raise ValueError("Password minimal 6 karakter.")

    pure_b64, raw_bytes, mime_type = clean_base64_image(foto_base64)
    ext = "png" if "png" in mime_type else "jpg"
    safe_prefix = sanitize_username(username_clean) or "user"
    ts = now_iso()

    conn = get_connection(db_path)
    try:
        cur = conn.cursor()
        # Cek duplikasi username / email
        cur.execute(
            "SELECT id FROM user WHERE LOWER(username) = LOWER(?) OR LOWER(email) = LOWER(?)",
            (username_clean, email_clean),
        )
        if cur.fetchone():
            raise ValueError("Username atau email sudah terdaftar.")

        # 1. Simpan data user ke tabel `user` (role selalu 'karyawan')
        cur.execute(
            """
            INSERT INTO user (username, email, password_hash, role, status, created_at, updated_at)
            VALUES (?, ?, ?, 'karyawan', 'aktif', ?, ?)
            """,
            (username_clean, email_clean, hash_password(password), ts, ts),
        )
        user_id = cur.lastrowid

        # 2. Simpan foto wajah ke tabel `dataset` (base64 + binary blob)
        # Format nama file "{safe_prefix}_daftar.jpg" cocok dengan parsing DeepFace `nama_file.split('_')[0]`
        file_name = f"{safe_prefix}_daftar_{user_id}.{ext}"
        cur.execute(
            """
            INSERT INTO dataset (user_id, file_name, mime_type, image_base64, image_blob, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (user_id, file_name, mime_type, pure_b64, sqlite3.Binary(raw_bytes), ts),
        )
        dataset_id = cur.lastrowid
        conn.commit()

        # 3. Sinkronisasi ke folder database_wajah untuk DeepFace
        save_dataset_image_to_face_dir(file_name, raw_bytes, face_db_path=face_db_path)

        cur.execute("SELECT * FROM user WHERE id = ?", (user_id,))
        user_row = cur.fetchone()
        cur.execute("SELECT * FROM dataset WHERE id = ?", (dataset_id,))
        dataset_row = cur.fetchone()
        return {
            "user": serialize_user(user_row),
            "dataset": serialize_dataset(dataset_row, include_base64=False),
        }
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def authenticate_user(identifier: str, password: str, db_path: str = None):
    """Universal login menggunakan username atau email."""
    ident = (identifier or "").strip()
    if not ident or not password:
        return None, "Username/email dan password wajib diisi."
    conn = get_connection(db_path)
    try:
        cur = conn.cursor()
        cur.execute(
            "SELECT * FROM user WHERE LOWER(username) = LOWER(?) OR LOWER(email) = LOWER(?) LIMIT 1",
            (ident, ident),
        )
        row = cur.fetchone()
        if not row or not verify_password(password, row["password_hash"]):
            return None, "Username/email atau password salah."
        if row["status"] != "aktif":
            return None, "Akun Anda sedang dinonaktifkan. Hubungi admin."
        user_dict = serialize_user(row)
        token = create_token(row["id"], row["username"], row["role"])
        return {"token": token, "user": user_dict}, None
    finally:
        conn.close()


def sync_all_datasets_to_face_dir(db_path: str = None, face_db_path: str = None) -> int:
    """Pastikan seluruh foto di tabel `dataset` tersinkron ke folder `database_wajah/`."""
    target_dir = face_db_path or FACE_DB_PATH
    os.makedirs(target_dir, exist_ok=True)
    conn = get_connection(db_path)
    synced = 0
    try:
        cur = conn.cursor()
        cur.execute("SELECT file_name, image_base64, image_blob FROM dataset")
        for row in cur.fetchall():
            raw_bytes = row["image_blob"]
            if not raw_bytes and row["image_base64"]:
                _, raw_bytes, _ = clean_base64_image(row["image_base64"])
            if raw_bytes:
                full_path = os.path.join(target_dir, row["file_name"])
                with open(full_path, "wb") as f:
                    f.write(raw_bytes)
                synced += 1
        if synced > 0:
            invalidate_deepface_cache(target_dir)
        return synced
    finally:
        conn.close()
