import base64
import os
import traceback  # Tambahan wajib untuk melacak error tersembunyi
from datetime import datetime, timedelta
from functools import wraps

import cv2
import numpy as np
from flask import Flask, g, jsonify, request
from deepface import DeepFace

from database import (
    FACE_DB_PATH,
    WIB,
    authenticate_user,
    clean_base64_image,
    create_token,
    get_connection,
    hash_password,
    init_db,
    now_iso,
    register_employee,
    remove_dataset_image_from_face_dir,
    sanitize_username,
    save_dataset_image_to_face_dir,
    serialize_dataset,
    serialize_log_absen,
    serialize_user,
    sync_all_datasets_to_face_dir,
    today_date,
    verify_token,
)

app = Flask(__name__)

# Lokasi folder database wajah di dalam vera_backend
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DB_PATH = os.path.join(BASE_DIR, "database_wajah")
THRESHOLD = 0.40

# Inisialisasi SQLite (3 tabel: user, dataset, log_absen) & sinkronisasi dataset
init_db()
sync_all_datasets_to_face_dir(face_db_path=DB_PATH)


# ==============================================================================
# CORS & AUTH MIDDLEWARE
# ==============================================================================

@app.after_request
def add_cors_headers(response):
    response.headers["Access-Control-Allow-Origin"] = "*"
    response.headers["Access-Control-Allow-Headers"] = "Content-Type, Authorization"
    response.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS"
    return response


def _extract_current_user():
    auth_header = request.headers.get("Authorization", "")
    if not auth_header.startswith("Bearer "):
        return None
    token = auth_header.split(" ", 1)[1].strip()
    payload = verify_token(token)
    if not payload:
        return None
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM user WHERE id = ? AND status = 'aktif'", (payload["uid"],))
        return cur.fetchone()
    finally:
        conn.close()


def require_auth(role=None):
    def decorator(fn):
        @wraps(fn)
        def wrapper(*args, **kwargs):
            user_row = _extract_current_user()
            if user_row is None:
                return jsonify({"status": "error", "message": "Sesi tidak valid atau sudah berakhir. Silakan login ulang."}), 401
            if role and user_row["role"] != role:
                return jsonify({"status": "error", "message": "Akses ditolak. Hak akses tidak mencukupi."}), 403
            g.current_user = user_row
            return fn(*args, **kwargs)
        return wrapper
    return decorator


# ==============================================================================
# HEALTH CHECK
# ==============================================================================

@app.route("/", methods=["GET"])
@app.route("/api/health", methods=["GET"])
def health_check():
    return jsonify({
        "app": "VERA Backend API",
        "status": "running",
        "database": "SQLite (user, dataset, log_absen)",
        "time": now_iso(),
    })


# ==============================================================================
# AUTHENTICATION (UNIVERSAL LOGIN & EMPLOYEE-ONLY REGISTER)
# ==============================================================================

@app.route("/api/auth/login", methods=["POST"])
def api_login():
    data = request.get_json(silent=True) or {}
    identifier = data.get("identifier") or data.get("username") or data.get("email") or ""
    password = data.get("password") or ""

    result, err = authenticate_user(identifier, password)
    if err:
        return jsonify({"status": "error", "message": err}), 401

    return jsonify({
        "status": "berhasil",
        "message": "Login berhasil.",
        "token": result["token"],
        "user": result["user"],
    })


@app.route("/api/auth/register", methods=["POST"])
def api_register():
    """Registrasi khusus karyawan: data akun ke tabel `user`, foto base64 ke tabel `dataset`."""
    data = request.get_json(silent=True) or {}
    username = data.get("username", "")
    email = data.get("email", "")
    password = data.get("password", "")
    foto_base64 = data.get("foto_base64") or data.get("dataset_base64") or data.get("image_base64") or ""

    try:
        res = register_employee(
            username=username,
            email=email,
            password=password,
            foto_base64=foto_base64,
            face_db_path=DB_PATH,
        )
        token = create_token(res["user"]["id"], res["user"]["username"], res["user"]["role"])
        return jsonify({
            "status": "berhasil",
            "message": "Pendaftaran karyawan berhasil. Data tersimpan di tabel user & dataset.",
            "token": token,
            "user": res["user"],
            "dataset": res["dataset"],
        }), 201
    except ValueError as ve:
        return jsonify({"status": "error", "message": str(ve)}), 400
    except Exception as e:
        traceback.print_exc()
        return jsonify({"status": "error", "message": f"Gagal mendaftar: {e}"}), 500


@app.route("/api/auth/me", methods=["GET"])
@require_auth()
def api_me():
    user = g.current_user
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT COUNT(*) AS cnt FROM dataset WHERE user_id = ?", (user["id"],))
        dataset_count = cur.fetchone()["cnt"]
        cur.execute(
            "SELECT image_base64 FROM dataset WHERE user_id = ? ORDER BY id ASC LIMIT 1",
            (user["id"],),
        )
        avatar_row = cur.fetchone()
        return jsonify({
            "status": "berhasil",
            "user": serialize_user(user),
            "dataset_count": dataset_count,
            "avatar_base64": avatar_row["image_base64"] if avatar_row else None,
        })
    finally:
        conn.close()


@app.route("/api/auth/profile", methods=["PUT"])
@require_auth()
def api_update_profile():
    user = g.current_user
    data = request.get_json(silent=True) or {}
    new_username = (data.get("username") or user["username"]).strip()
    new_email = (data.get("email") or user["email"]).strip().lower()
    new_password = data.get("password") or ""

    if len(new_username) < 3:
        return jsonify({"status": "error", "message": "Username minimal 3 karakter."}), 400
    if "@" not in new_email:
        return jsonify({"status": "error", "message": "Format email tidak valid."}), 400
    if new_password and len(new_password) < 6:
        return jsonify({"status": "error", "message": "Password baru minimal 6 karakter."}), 400

    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute(
            "SELECT id FROM user WHERE (LOWER(username) = LOWER(?) OR LOWER(email) = LOWER(?)) AND id != ?",
            (new_username, new_email, user["id"]),
        )
        if cur.fetchone():
            return jsonify({"status": "error", "message": "Username atau email sudah dipakai user lain."}), 409

        ts = now_iso()
        if new_password:
            cur.execute(
                "UPDATE user SET username = ?, email = ?, password_hash = ?, updated_at = ? WHERE id = ?",
                (new_username, new_email, hash_password(new_password), ts, user["id"]),
            )
        else:
            cur.execute(
                "UPDATE user SET username = ?, email = ?, updated_at = ? WHERE id = ?",
                (new_username, new_email, ts, user["id"]),
            )
        conn.commit()
        cur.execute("SELECT * FROM user WHERE id = ?", (user["id"],))
        updated = cur.fetchone()
        return jsonify({
            "status": "berhasil",
            "message": "Profil berhasil diperbarui.",
            "user": serialize_user(updated),
        })
    finally:
        conn.close()


# ==============================================================================
# FACE RECOGNITION ATTENDANCE (CORE LOGIC DIPERTAHANKAN UTUH)
# ==============================================================================

def _record_attendance_log(nama_user: str, jarak: float, raw_image_bytes: bytes, tipe_absen: str, auth_user):
    """Catat hasil pengenalan wajah yang berhasil ke tabel `log_absen`."""
    if tipe_absen not in ("masuk", "pulang"):
        tipe_absen = "masuk"
    waktu = now_iso()
    foto_b64 = base64.b64encode(raw_image_bytes).decode("utf-8") if raw_image_bytes else None

    conn = get_connection()
    try:
        cur = conn.cursor()
        user_id = auth_user["id"] if auth_user is not None else None
        if user_id is None:
            # Cari user di tabel `user` berdasarkan nama yang terdeteksi DeepFace
            cur.execute("SELECT id, username FROM user")
            target = nama_user.strip().lower()
            for row in cur.fetchall():
                if row["username"].strip().lower() == target or sanitize_username(row["username"]) == target:
                    user_id = row["id"]
                    break

        cur.execute(
            """
            INSERT INTO log_absen (
                user_id, nama_terdeteksi, tipe_absen, waktu_absen,
                confidence_score, foto_absen_base64, status_verifikasi,
                catatan_admin, created_at
            )
            VALUES (?, ?, ?, ?, ?, ?, 'pending', '', ?)
            """,
            (user_id, nama_user, tipe_absen, waktu, jarak, foto_b64, waktu),
        )
        log_id = cur.lastrowid
        conn.commit()
        return log_id, waktu
    finally:
        conn.close()


@app.route('/absen', methods=['POST'])
def proses_absen():
    if 'image' not in request.files:
        return jsonify({"status": "error", "message": "Tidak ada file gambar."}), 400

    file = request.files['image']
    raw_bytes = file.read()
    npimg = np.frombuffer(raw_bytes, np.uint8)
    frame = cv2.imdecode(npimg, cv2.IMREAD_COLOR)

    tipe_absen = (request.form.get('tipe_absen') or 'masuk').strip().lower()
    auth_user = _extract_current_user()

    try:
        # Cek apakah folder database benar-benar ada
        if not os.path.exists(DB_PATH):
            print(f"\n[ERROR FATAL] Folder database tidak ditemukan di:\n{DB_PATH}\n")
            return jsonify({"status": "gagal", "pesan": "Folder database tidak ditemukan!"}), 500

        # Langsung proses verifikasi wajah ke database (KODE INTI FACE RECOGNITION UTUH)
        dfs = DeepFace.find(
            img_path=frame,
            db_path=DB_PATH,
            model_name="VGG-Face",
            detector_backend="mtcnn",
            distance_metric="cosine",
            enforce_detection=False
        )

        if len(dfs) > 0 and not dfs[0].empty:
            df = dfs[0]
            jarak = float(df['distance'][0])
            if jarak <= THRESHOLD:
                nama_file = os.path.basename(df['identity'][0]).split('.')[0]
                nama_user = nama_file.split('_')[0]
                log_id, waktu_absen = _record_attendance_log(
                    nama_user=nama_user,
                    jarak=jarak,
                    raw_image_bytes=raw_bytes,
                    tipe_absen=tipe_absen,
                    auth_user=auth_user,
                )
                return jsonify({
                    "status": "berhasil",
                    "nama": nama_user,
                    "score": jarak,
                    "log_id": log_id,
                    "tipe_absen": tipe_absen,
                    "waktu_absen": waktu_absen,
                    "status_verifikasi": "pending",
                })

        return jsonify({"status": "gagal", "pesan": "Orang tidak terdaftar di database."})

    except Exception as e:
        # Menampilkan pesan error asli (warna merah) di terminal VS Code
        print("\n=== TERJADI ERROR DI DEEPFACE ===")
        traceback.print_exc()
        print("=================================\n")
        return jsonify({"status": "error", "message": str(e)}), 500


# ==============================================================================
# EMPLOYEE DASHBOARD, RIWAYAT ABSEN, & DATASET PRIBADI
# ==============================================================================

@app.route("/api/employee/dashboard", methods=["GET"])
@require_auth()
def api_employee_dashboard():
    user = g.current_user
    today = today_date()
    month_prefix = today[:7]  # YYYY-MM

    conn = get_connection()
    try:
        cur = conn.cursor()

        # Absen hari ini
        cur.execute(
            """
            SELECT * FROM log_absen
            WHERE user_id = ? AND substr(waktu_absen, 1, 10) = ?
            ORDER BY id ASC
            """,
            (user["id"], today),
        )
        today_rows = cur.fetchall()
        masuk_today = next((serialize_log_absen(r) for r in today_rows if r["tipe_absen"] == "masuk"), None)
        pulang_today = next((serialize_log_absen(r) for r in reversed(today_rows) if r["tipe_absen"] == "pulang"), None)

        # Ringkasan bulan berjalan
        cur.execute(
            """
            SELECT
                COUNT(*) AS total,
                SUM(CASE WHEN status_verifikasi = 'disetujui' THEN 1 ELSE 0 END) AS disetujui,
                SUM(CASE WHEN status_verifikasi = 'pending' THEN 1 ELSE 0 END) AS pending,
                SUM(CASE WHEN status_verifikasi = 'ditolak' THEN 1 ELSE 0 END) AS ditolak,
                COUNT(DISTINCT substr(waktu_absen, 1, 10)) AS hari_hadir
            FROM log_absen
            WHERE user_id = ? AND substr(waktu_absen, 1, 7) = ?
            """,
            (user["id"], month_prefix),
        )
        summary = cur.fetchone()

        # Aktivitas 7 hari terakhir
        now_dt = datetime.now(WIB)
        weekly = []
        for i in range(6, -1, -1):
            d = (now_dt - timedelta(days=i)).strftime("%Y-%m-%d")
            day_label = (now_dt - timedelta(days=i)).strftime("%a")
            cur.execute(
                """
                SELECT COUNT(*) AS cnt,
                       MAX(CASE WHEN status_verifikasi = 'disetujui' THEN 1 ELSE 0 END) AS has_approved
                FROM log_absen
                WHERE user_id = ? AND substr(waktu_absen, 1, 10) = ?
                """,
                (user["id"], d),
            )
            wrow = cur.fetchone()
            weekly.append({
                "tanggal": d,
                "hari": day_label,
                "jumlah": wrow["cnt"] or 0,
                "terverifikasi": bool(wrow["has_approved"]),
            })

        # 5 Riwayat terbaru
        cur.execute(
            """
            SELECT l.*, v.username AS verified_by_username
            FROM log_absen l
            LEFT JOIN user v ON l.verified_by = v.id
            WHERE l.user_id = ?
            ORDER BY l.id DESC
            LIMIT 5
            """,
            (user["id"],),
        )
        recent_logs = [serialize_log_absen(r) for r in cur.fetchall()]

        # Dataset foto profil
        cur.execute("SELECT COUNT(*) AS cnt FROM dataset WHERE user_id = ?", (user["id"],))
        dataset_count = cur.fetchone()["cnt"]
        cur.execute(
            "SELECT image_base64 FROM dataset WHERE user_id = ? ORDER BY id ASC LIMIT 1",
            (user["id"],),
        )
        avatar_row = cur.fetchone()

        return jsonify({
            "status": "berhasil",
            "user": serialize_user(user),
            "avatar_base64": avatar_row["image_base64"] if avatar_row else None,
            "dataset_count": dataset_count,
            "tanggal_hari_ini": today,
            "absen_hari_ini": {
                "masuk": masuk_today,
                "pulang": pulang_today,
            },
            "ringkasan_bulan": {
                "bulan": month_prefix,
                "total_log": summary["total"] or 0,
                "disetujui": summary["disetujui"] or 0,
                "pending": summary["pending"] or 0,
                "ditolak": summary["ditolak"] or 0,
                "hari_hadir": summary["hari_hadir"] or 0,
            },
            "aktivitas_mingguan": weekly,
            "riwayat_terbaru": recent_logs,
        })
    finally:
        conn.close()


@app.route("/api/absen/me", methods=["GET"])
@require_auth()
def api_employee_absen_list():
    user = g.current_user
    status_filter = request.args.get("status", "").strip().lower()
    conn = get_connection()
    try:
        cur = conn.cursor()
        sql = """
            SELECT l.*, v.username AS verified_by_username
            FROM log_absen l
            LEFT JOIN user v ON l.verified_by = v.id
            WHERE l.user_id = ?
        """
        params = [user["id"]]
        if status_filter in ("pending", "disetujui", "ditolak"):
            sql += " AND l.status_verifikasi = ?"
            params.append(status_filter)
        sql += " ORDER BY l.id DESC LIMIT 100"
        cur.execute(sql, params)
        logs = [serialize_log_absen(r) for r in cur.fetchall()]
        return jsonify({"status": "berhasil", "data": logs})
    finally:
        conn.close()


@app.route("/api/dataset/me", methods=["GET"])
@require_auth()
def api_employee_dataset_list():
    user = g.current_user
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM dataset WHERE user_id = ? ORDER BY id DESC", (user["id"],))
        items = [serialize_dataset(r, include_base64=True) for r in cur.fetchall()]
        return jsonify({"status": "berhasil", "data": items})
    finally:
        conn.close()


@app.route("/api/dataset/me", methods=["POST"])
@require_auth()
def api_employee_dataset_add():
    user = g.current_user
    data = request.get_json(silent=True) or {}
    foto_base64 = data.get("foto_base64") or data.get("image_base64") or ""
    try:
        pure_b64, raw_bytes, mime_type = clean_base64_image(foto_base64)
    except ValueError as ve:
        return jsonify({"status": "error", "message": str(ve)}), 400

    ext = "png" if "png" in mime_type else "jpg"
    safe_prefix = sanitize_username(user["username"]) or "user"
    ts = now_iso()
    ts_slug = datetime.now(WIB).strftime("%Y%m%d%H%M%S")
    file_name = f"{safe_prefix}_extra_{user['id']}_{ts_slug}.{ext}"

    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute(
            """
            INSERT INTO dataset (user_id, file_name, mime_type, image_base64, image_blob, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (user["id"], file_name, mime_type, pure_b64, raw_bytes, ts),
        )
        ds_id = cur.lastrowid
        conn.commit()
        save_dataset_image_to_face_dir(file_name, raw_bytes, face_db_path=DB_PATH)
        cur.execute("SELECT * FROM dataset WHERE id = ?", (ds_id,))
        return jsonify({
            "status": "berhasil",
            "message": "Foto dataset wajah berhasil ditambahkan.",
            "data": serialize_dataset(cur.fetchone(), include_base64=True),
        }), 201
    finally:
        conn.close()


@app.route("/api/dataset/me/<int:dataset_id>", methods=["DELETE"])
@require_auth()
def api_employee_dataset_delete(dataset_id):
    user = g.current_user
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT COUNT(*) AS cnt FROM dataset WHERE user_id = ?", (user["id"],))
        if cur.fetchone()["cnt"] <= 1:
            return jsonify({"status": "error", "message": "Minimal 1 foto wajah harus tersimpan di dataset."}), 400

        cur.execute("SELECT * FROM dataset WHERE id = ? AND user_id = ?", (dataset_id, user["id"]))
        row = cur.fetchone()
        if not row:
            return jsonify({"status": "error", "message": "Dataset tidak ditemukan."}), 404

        cur.execute("DELETE FROM dataset WHERE id = ?", (dataset_id,))
        conn.commit()
        remove_dataset_image_from_face_dir(row["file_name"], face_db_path=DB_PATH)
        return jsonify({"status": "berhasil", "message": "Foto dataset berhasil dihapus."})
    finally:
        conn.close()


# ==============================================================================
# ADMIN PANEL — OVERVIEW & FULL CRUD (USER, LOG_ABSEN, DATASET)
# ==============================================================================

@app.route("/api/admin/overview", methods=["GET"])
@require_auth(role="admin")
def api_admin_overview():
    today = today_date()
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT COUNT(*) AS cnt FROM user")
        total_user = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM user WHERE role = 'karyawan'")
        total_karyawan = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM user WHERE role = 'admin'")
        total_admin = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM dataset")
        total_dataset = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM log_absen WHERE substr(waktu_absen, 1, 10) = ?", (today,))
        absen_hari_ini = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM log_absen WHERE status_verifikasi = 'pending'")
        absen_pending = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM log_absen WHERE status_verifikasi = 'disetujui'")
        absen_disetujui = cur.fetchone()["cnt"]
        cur.execute("SELECT COUNT(*) AS cnt FROM log_absen WHERE status_verifikasi = 'ditolak'")
        absen_ditolak = cur.fetchone()["cnt"]

        cur.execute(
            """
            SELECT l.*, u.username, u.email
            FROM log_absen l
            LEFT JOIN user u ON l.user_id = u.id
            WHERE l.status_verifikasi = 'pending'
            ORDER BY l.id DESC
            LIMIT 10
            """
        )
        pending_queue = [serialize_log_absen(r) for r in cur.fetchall()]

        return jsonify({
            "status": "berhasil",
            "tanggal_hari_ini": today,
            "stats": {
                "total_user": total_user,
                "total_karyawan": total_karyawan,
                "total_admin": total_admin,
                "total_dataset": total_dataset,
                "absen_hari_ini": absen_hari_ini,
                "absen_pending": absen_pending,
                "absen_disetujui": absen_disetujui,
                "absen_ditolak": absen_ditolak,
            },
            "antrian_verifikasi": pending_queue,
        })
    finally:
        conn.close()


# --- ADMIN CRUD: USER ---

@app.route("/api/admin/users", methods=["GET"])
@require_auth(role="admin")
def api_admin_users_list():
    role_filter = request.args.get("role", "").strip().lower()
    q = request.args.get("q", "").strip().lower()
    conn = get_connection()
    try:
        cur = conn.cursor()
        sql = """
            SELECT u.*,
                   (SELECT COUNT(*) FROM dataset d WHERE d.user_id = u.id) AS dataset_count,
                   (SELECT COUNT(*) FROM log_absen l WHERE l.user_id = u.id) AS absen_count
            FROM user u
            WHERE 1=1
        """
        params = []
        if role_filter in ("admin", "karyawan"):
            sql += " AND u.role = ?"
            params.append(role_filter)
        if q:
            sql += " AND (LOWER(u.username) LIKE ? OR LOWER(u.email) LIKE ?)"
            params.extend([f"%{q}%", f"%{q}%"])
        sql += " ORDER BY u.id DESC"
        cur.execute(sql, params)
        users = []
        for r in cur.fetchall():
            item = serialize_user(r)
            item["dataset_count"] = r["dataset_count"]
            item["absen_count"] = r["absen_count"]
            users.append(item)
        return jsonify({"status": "berhasil", "data": users})
    finally:
        conn.close()


@app.route("/api/admin/users", methods=["POST"])
@require_auth(role="admin")
def api_admin_users_create():
    data = request.get_json(silent=True) or {}
    username = (data.get("username") or "").strip()
    email = (data.get("email") or "").strip().lower()
    password = data.get("password") or ""
    role = (data.get("role") or "karyawan").strip().lower()
    status = (data.get("status") or "aktif").strip().lower()
    foto_base64 = data.get("foto_base64") or ""

    if len(username) < 3:
        return jsonify({"status": "error", "message": "Username minimal 3 karakter."}), 400
    if "@" not in email:
        return jsonify({"status": "error", "message": "Format email tidak valid."}), 400
    if len(password) < 6:
        return jsonify({"status": "error", "message": "Password minimal 6 karakter."}), 400
    if role not in ("admin", "karyawan"):
        return jsonify({"status": "error", "message": "Role harus 'admin' atau 'karyawan'."}), 400
    if status not in ("aktif", "nonaktif"):
        return jsonify({"status": "error", "message": "Status harus 'aktif' atau 'nonaktif'."}), 400

    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute(
            "SELECT id FROM user WHERE LOWER(username) = LOWER(?) OR LOWER(email) = LOWER(?)",
            (username, email),
        )
        if cur.fetchone():
            return jsonify({"status": "error", "message": "Username atau email sudah terdaftar."}), 409

        ts = now_iso()
        cur.execute(
            """
            INSERT INTO user (username, email, password_hash, role, status, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (username, email, hash_password(password), role, status, ts, ts),
        )
        user_id = cur.lastrowid

        if foto_base64:
            pure_b64, raw_bytes, mime_type = clean_base64_image(foto_base64)
            ext = "png" if "png" in mime_type else "jpg"
            safe_prefix = sanitize_username(username) or "user"
            file_name = f"{safe_prefix}_admin_{user_id}.{ext}"
            cur.execute(
                """
                INSERT INTO dataset (user_id, file_name, mime_type, image_base64, image_blob, created_at)
                VALUES (?, ?, ?, ?, ?, ?)
                """,
                (user_id, file_name, mime_type, pure_b64, raw_bytes, ts),
            )
            save_dataset_image_to_face_dir(file_name, raw_bytes, face_db_path=DB_PATH)

        conn.commit()
        cur.execute("SELECT * FROM user WHERE id = ?", (user_id,))
        return jsonify({
            "status": "berhasil",
            "message": "User berhasil dibuat.",
            "data": serialize_user(cur.fetchone()),
        }), 201
    except ValueError as ve:
        conn.rollback()
        return jsonify({"status": "error", "message": str(ve)}), 400
    finally:
        conn.close()


@app.route("/api/admin/users/<int:user_id>", methods=["PUT"])
@require_auth(role="admin")
def api_admin_users_update(user_id):
    data = request.get_json(silent=True) or {}
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM user WHERE id = ?", (user_id,))
        existing = cur.fetchone()
        if not existing:
            return jsonify({"status": "error", "message": "User tidak ditemukan."}), 404

        username = (data.get("username") or existing["username"]).strip()
        email = (data.get("email") or existing["email"]).strip().lower()
        role = (data.get("role") or existing["role"]).strip().lower()
        status = (data.get("status") or existing["status"]).strip().lower()
        password = data.get("password") or ""

        if role not in ("admin", "karyawan"):
            return jsonify({"status": "error", "message": "Role tidak valid."}), 400
        if status not in ("aktif", "nonaktif"):
            return jsonify({"status": "error", "message": "Status tidak valid."}), 400

        cur.execute(
            "SELECT id FROM user WHERE (LOWER(username) = LOWER(?) OR LOWER(email) = LOWER(?)) AND id != ?",
            (username, email, user_id),
        )
        if cur.fetchone():
            return jsonify({"status": "error", "message": "Username atau email sudah digunakan."}), 409

        ts = now_iso()
        if password:
            if len(password) < 6:
                return jsonify({"status": "error", "message": "Password minimal 6 karakter."}), 400
            cur.execute(
                """
                UPDATE user SET username = ?, email = ?, role = ?, status = ?, password_hash = ?, updated_at = ?
                WHERE id = ?
                """,
                (username, email, role, status, hash_password(password), ts, user_id),
            )
        else:
            cur.execute(
                """
                UPDATE user SET username = ?, email = ?, role = ?, status = ?, updated_at = ?
                WHERE id = ?
                """,
                (username, email, role, status, ts, user_id),
            )
        conn.commit()
        cur.execute("SELECT * FROM user WHERE id = ?", (user_id,))
        return jsonify({
            "status": "berhasil",
            "message": "Data user berhasil diperbarui.",
            "data": serialize_user(cur.fetchone()),
        })
    finally:
        conn.close()


@app.route("/api/admin/users/<int:user_id>", methods=["DELETE"])
@require_auth(role="admin")
def api_admin_users_delete(user_id):
    if g.current_user["id"] == user_id:
        return jsonify({"status": "error", "message": "Admin tidak dapat menghapus akunnya sendiri."}), 400
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM user WHERE id = ?", (user_id,))
        if not cur.fetchone():
            return jsonify({"status": "error", "message": "User tidak ditemukan."}), 404

        # Ambil semua nama file dataset milik user sebelum dihapus cascade
        cur.execute("SELECT file_name FROM dataset WHERE user_id = ?", (user_id,))
        file_names = [r["file_name"] for r in cur.fetchall()]

        cur.execute("DELETE FROM user WHERE id = ?", (user_id,))
        conn.commit()

        for fname in file_names:
            remove_dataset_image_from_face_dir(fname, face_db_path=DB_PATH)

        return jsonify({"status": "berhasil", "message": "User beserta dataset wajahnya berhasil dihapus."})
    finally:
        conn.close()


# --- ADMIN CRUD & VERIFIKASI: LOG_ABSEN ---

@app.route("/api/admin/absen", methods=["GET"])
@require_auth(role="admin")
def api_admin_absen_list():
    status_filter = request.args.get("status", "").strip().lower()
    user_id = request.args.get("user_id", "").strip()
    tanggal = request.args.get("tanggal", "").strip()
    q = request.args.get("q", "").strip().lower()
    include_foto = request.args.get("include_foto", "0") == "1"

    conn = get_connection()
    try:
        cur = conn.cursor()
        sql = """
            SELECT l.*, u.username, u.email, v.username AS verified_by_username
            FROM log_absen l
            LEFT JOIN user u ON l.user_id = u.id
            LEFT JOIN user v ON l.verified_by = v.id
            WHERE 1=1
        """
        params = []
        if status_filter in ("pending", "disetujui", "ditolak"):
            sql += " AND l.status_verifikasi = ?"
            params.append(status_filter)
        if user_id.isdigit():
            sql += " AND l.user_id = ?"
            params.append(int(user_id))
        if tanggal:
            sql += " AND substr(l.waktu_absen, 1, 10) = ?"
            params.append(tanggal)
        if q:
            sql += " AND (LOWER(l.nama_terdeteksi) LIKE ? OR LOWER(COALESCE(u.username, '')) LIKE ?)"
            params.extend([f"%{q}%", f"%{q}%"])
        sql += " ORDER BY l.id DESC LIMIT 200"

        cur.execute(sql, params)
        rows = [serialize_log_absen(r, include_foto=include_foto) for r in cur.fetchall()]
        return jsonify({"status": "berhasil", "data": rows})
    finally:
        conn.close()


@app.route("/api/admin/absen/<int:log_id>", methods=["GET"])
@require_auth(role="admin")
def api_admin_absen_detail(log_id):
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute(
            """
            SELECT l.*, u.username, u.email, v.username AS verified_by_username
            FROM log_absen l
            LEFT JOIN user u ON l.user_id = u.id
            LEFT JOIN user v ON l.verified_by = v.id
            WHERE l.id = ?
            """,
            (log_id,),
        )
        row = cur.fetchone()
        if not row:
            return jsonify({"status": "error", "message": "Log absensi tidak ditemukan."}), 404
        return jsonify({"status": "berhasil", "data": serialize_log_absen(row, include_foto=True)})
    finally:
        conn.close()


@app.route("/api/admin/absen", methods=["POST"])
@require_auth(role="admin")
def api_admin_absen_create():
    """Admin menambahkan log absensi manual jika diperlukan."""
    data = request.get_json(silent=True) or {}
    user_id = data.get("user_id")
    nama_terdeteksi = (data.get("nama_terdeteksi") or "").strip()
    tipe_absen = (data.get("tipe_absen") or "masuk").strip().lower()
    waktu_absen = (data.get("waktu_absen") or now_iso()).strip()
    status_verifikasi = (data.get("status_verifikasi") or "disetujui").strip().lower()
    catatan_admin = (data.get("catatan_admin") or "Input manual oleh admin").strip()

    if tipe_absen not in ("masuk", "pulang"):
        return jsonify({"status": "error", "message": "Tipe absen harus 'masuk' atau 'pulang'."}), 400
    if status_verifikasi not in ("pending", "disetujui", "ditolak"):
        return jsonify({"status": "error", "message": "Status verifikasi tidak valid."}), 400

    conn = get_connection()
    try:
        cur = conn.cursor()
        if user_id:
            cur.execute("SELECT id, username FROM user WHERE id = ?", (user_id,))
            urow = cur.fetchone()
            if not urow:
                return jsonify({"status": "error", "message": "User tidak ditemukan."}), 404
            if not nama_terdeteksi:
                nama_terdeteksi = urow["username"]
        if not nama_terdeteksi:
            return jsonify({"status": "error", "message": "Nama terdeteksi atau user_id wajib diisi."}), 400

        ts = now_iso()
        verified_by = g.current_user["id"] if status_verifikasi != "pending" else None
        verified_at = ts if status_verifikasi != "pending" else None
        cur.execute(
            """
            INSERT INTO log_absen (
                user_id, nama_terdeteksi, tipe_absen, waktu_absen,
                confidence_score, status_verifikasi, catatan_admin,
                verified_by, verified_at, created_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (user_id, nama_terdeteksi, tipe_absen, waktu_absen, 0.0, status_verifikasi, catatan_admin, verified_by, verified_at, ts),
        )
        new_id = cur.lastrowid
        conn.commit()
        cur.execute("SELECT * FROM log_absen WHERE id = ?", (new_id,))
        return jsonify({
            "status": "berhasil",
            "message": "Log absensi manual berhasil dibuat.",
            "data": serialize_log_absen(cur.fetchone()),
        }), 201
    finally:
        conn.close()


@app.route("/api/admin/absen/<int:log_id>/verify", methods=["PUT"])
@require_auth(role="admin")
def api_admin_absen_verify(log_id):
    data = request.get_json(silent=True) or {}
    status_verifikasi = (data.get("status_verifikasi") or "").strip().lower()
    catatan_admin = (data.get("catatan_admin") or "").strip()

    if status_verifikasi not in ("disetujui", "ditolak", "pending"):
        return jsonify({"status": "error", "message": "Status verifikasi harus 'disetujui', 'ditolak', atau 'pending'."}), 400

    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM log_absen WHERE id = ?", (log_id,))
        if not cur.fetchone():
            return jsonify({"status": "error", "message": "Log absensi tidak ditemukan."}), 404

        ts = now_iso()
        verified_by = g.current_user["id"] if status_verifikasi != "pending" else None
        verified_at = ts if status_verifikasi != "pending" else None

        cur.execute(
            """
            UPDATE log_absen
            SET status_verifikasi = ?, catatan_admin = ?, verified_by = ?, verified_at = ?
            WHERE id = ?
            """,
            (status_verifikasi, catatan_admin, verified_by, verified_at, log_id),
        )
        conn.commit()
        cur.execute(
            """
            SELECT l.*, u.username, u.email, v.username AS verified_by_username
            FROM log_absen l
            LEFT JOIN user u ON l.user_id = u.id
            LEFT JOIN user v ON l.verified_by = v.id
            WHERE l.id = ?
            """,
            (log_id,),
        )
        return jsonify({
            "status": "berhasil",
            "message": f"Absensi berhasil diubah menjadi '{status_verifikasi}'.",
            "data": serialize_log_absen(cur.fetchone()),
        })
    finally:
        conn.close()


@app.route("/api/admin/absen/<int:log_id>", methods=["PUT"])
@require_auth(role="admin")
def api_admin_absen_update(log_id):
    data = request.get_json(silent=True) or {}
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM log_absen WHERE id = ?", (log_id,))
        existing = cur.fetchone()
        if not existing:
            return jsonify({"status": "error", "message": "Log absensi tidak ditemukan."}), 404

        tipe_absen = (data.get("tipe_absen") or existing["tipe_absen"]).strip().lower()
        waktu_absen = (data.get("waktu_absen") or existing["waktu_absen"]).strip()
        status_verifikasi = (data.get("status_verifikasi") or existing["status_verifikasi"]).strip().lower()
        catatan_admin = data.get("catatan_admin", existing["catatan_admin"])

        if tipe_absen not in ("masuk", "pulang"):
            return jsonify({"status": "error", "message": "Tipe absen tidak valid."}), 400
        if status_verifikasi not in ("pending", "disetujui", "ditolak"):
            return jsonify({"status": "error", "message": "Status verifikasi tidak valid."}), 400

        verified_by = g.current_user["id"] if status_verifikasi != "pending" else None
        verified_at = now_iso() if status_verifikasi != "pending" else None

        cur.execute(
            """
            UPDATE log_absen
            SET tipe_absen = ?, waktu_absen = ?, status_verifikasi = ?, catatan_admin = ?,
                verified_by = ?, verified_at = ?
            WHERE id = ?
            """,
            (tipe_absen, waktu_absen, status_verifikasi, catatan_admin, verified_by, verified_at, log_id),
        )
        conn.commit()
        cur.execute("SELECT * FROM log_absen WHERE id = ?", (log_id,))
        return jsonify({
            "status": "berhasil",
            "message": "Log absensi berhasil diperbarui.",
            "data": serialize_log_absen(cur.fetchone()),
        })
    finally:
        conn.close()


@app.route("/api/admin/absen/<int:log_id>", methods=["DELETE"])
@require_auth(role="admin")
def api_admin_absen_delete(log_id):
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT id FROM log_absen WHERE id = ?", (log_id,))
        if not cur.fetchone():
            return jsonify({"status": "error", "message": "Log absensi tidak ditemukan."}), 404
        cur.execute("DELETE FROM log_absen WHERE id = ?", (log_id,))
        conn.commit()
        return jsonify({"status": "berhasil", "message": "Log absensi berhasil dihapus."})
    finally:
        conn.close()


# --- ADMIN CRUD: DATASET ---

@app.route("/api/admin/datasets", methods=["GET"])
@require_auth(role="admin")
def api_admin_datasets_list():
    user_id = request.args.get("user_id", "").strip()
    include_base64 = request.args.get("include_base64", "1") == "1"
    conn = get_connection()
    try:
        cur = conn.cursor()
        sql = """
            SELECT d.*, u.username, u.email
            FROM dataset d
            JOIN user u ON d.user_id = u.id
            WHERE 1=1
        """
        params = []
        if user_id.isdigit():
            sql += " AND d.user_id = ?"
            params.append(int(user_id))
        sql += " ORDER BY d.id DESC"
        cur.execute(sql, params)
        rows = [serialize_dataset(r, include_base64=include_base64) for r in cur.fetchall()]
        return jsonify({"status": "berhasil", "data": rows})
    finally:
        conn.close()


@app.route("/api/admin/datasets", methods=["POST"])
@require_auth(role="admin")
def api_admin_datasets_create():
    data = request.get_json(silent=True) or {}
    user_id = data.get("user_id")
    foto_base64 = data.get("foto_base64") or data.get("image_base64") or ""

    if not user_id:
        return jsonify({"status": "error", "message": "user_id wajib diisi."}), 400
    try:
        pure_b64, raw_bytes, mime_type = clean_base64_image(foto_base64)
    except ValueError as ve:
        return jsonify({"status": "error", "message": str(ve)}), 400

    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT id, username FROM user WHERE id = ?", (user_id,))
        urow = cur.fetchone()
        if not urow:
            return jsonify({"status": "error", "message": "User tidak ditemukan."}), 404

        ext = "png" if "png" in mime_type else "jpg"
        safe_prefix = sanitize_username(urow["username"]) or "user"
        ts = now_iso()
        ts_slug = datetime.now(WIB).strftime("%Y%m%d%H%M%S")
        file_name = f"{safe_prefix}_ds_{user_id}_{ts_slug}.{ext}"

        cur.execute(
            """
            INSERT INTO dataset (user_id, file_name, mime_type, image_base64, image_blob, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (user_id, file_name, mime_type, pure_b64, raw_bytes, ts),
        )
        ds_id = cur.lastrowid
        conn.commit()
        save_dataset_image_to_face_dir(file_name, raw_bytes, face_db_path=DB_PATH)
        cur.execute("SELECT d.*, u.username, u.email FROM dataset d JOIN user u ON d.user_id = u.id WHERE d.id = ?", (ds_id,))
        return jsonify({
            "status": "berhasil",
            "message": "Dataset wajah berhasil ditambahkan & disinkronkan.",
            "data": serialize_dataset(cur.fetchone(), include_base64=True),
        }), 201
    finally:
        conn.close()


@app.route("/api/admin/datasets/<int:dataset_id>", methods=["DELETE"])
@require_auth(role="admin")
def api_admin_datasets_delete(dataset_id):
    conn = get_connection()
    try:
        cur = conn.cursor()
        cur.execute("SELECT * FROM dataset WHERE id = ?", (dataset_id,))
        row = cur.fetchone()
        if not row:
            return jsonify({"status": "error", "message": "Dataset tidak ditemukan."}), 404
        cur.execute("DELETE FROM dataset WHERE id = ?", (dataset_id,))
        conn.commit()
        remove_dataset_image_from_face_dir(row["file_name"], face_db_path=DB_PATH)
        return jsonify({"status": "berhasil", "message": "Dataset wajah berhasil dihapus."})
    finally:
        conn.close()


@app.route("/api/admin/datasets/sync", methods=["POST"])
@require_auth(role="admin")
def api_admin_datasets_sync():
    count = sync_all_datasets_to_face_dir(face_db_path=DB_PATH)
    return jsonify({
        "status": "berhasil",
        "message": f"Berhasil menyinkronkan {count} foto dataset ke folder database_wajah.",
        "synced_count": count,
    })


if __name__ == '__main__':
    port = int(os.environ.get("PORT", "5000"))
    debug_mode = os.environ.get("VERA_DEBUG", "true").lower() == "true"
    app.run(host='0.0.0.0', port=port, debug=debug_mode)