class VeraUser {
  final int id;
  final String username;
  final String email;
  final String role; // 'admin' atau 'karyawan'
  final String status; // 'aktif' atau 'nonaktif'
  final String createdAt;
  final String updatedAt;
  final int datasetCount;
  final int absenCount;

  VeraUser({
    required this.id,
    required this.username,
    required this.email,
    required this.role,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.datasetCount = 0,
    this.absenCount = 0,
  });

  bool get isAdmin => role.toLowerCase() == 'admin';

  factory VeraUser.fromJson(Map<String, dynamic> json) {
    return VeraUser(
      id: (json['id'] as num).toInt(),
      username: (json['username'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'karyawan').toString(),
      status: (json['status'] ?? 'aktif').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      datasetCount: (json['dataset_count'] as num?)?.toInt() ?? 0,
      absenCount: (json['absen_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class DatasetItem {
  final int id;
  final int userId;
  final String fileName;
  final String mimeType;
  final String? imageBase64;
  final String createdAt;
  final String? username;
  final String? email;

  DatasetItem({
    required this.id,
    required this.userId,
    required this.fileName,
    required this.mimeType,
    this.imageBase64,
    required this.createdAt,
    this.username,
    this.email,
  });

  factory DatasetItem.fromJson(Map<String, dynamic> json) {
    return DatasetItem(
      id: (json['id'] as num).toInt(),
      userId: (json['user_id'] as num).toInt(),
      fileName: (json['file_name'] ?? '').toString(),
      mimeType: (json['mime_type'] ?? 'image/jpeg').toString(),
      imageBase64: json['image_base64']?.toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      username: json['username']?.toString(),
      email: json['email']?.toString(),
    );
  }
}

class LogAbsen {
  final int id;
  final int? userId;
  final String namaTerdeteksi;
  final String tipeAbsen; // 'masuk' atau 'pulang'
  final String waktuAbsen;
  final double? confidenceScore;
  final String statusVerifikasi; // 'pending', 'disetujui', 'ditolak'
  final String catatanAdmin;
  final int? verifiedBy;
  final String? verifiedByUsername;
  final String? verifiedAt;
  final String? username;
  final String? email;
  final String? fotoAbsenBase64;
  final bool hasFoto;

  LogAbsen({
    required this.id,
    this.userId,
    required this.namaTerdeteksi,
    required this.tipeAbsen,
    required this.waktuAbsen,
    this.confidenceScore,
    required this.statusVerifikasi,
    required this.catatanAdmin,
    this.verifiedBy,
    this.verifiedByUsername,
    this.verifiedAt,
    this.username,
    this.email,
    this.fotoAbsenBase64,
    this.hasFoto = false,
  });

  String get displayName =>
      (username != null && username!.isNotEmpty) ? username! : namaTerdeteksi;

  factory LogAbsen.fromJson(Map<String, dynamic> json) {
    return LogAbsen(
      id: (json['id'] as num).toInt(),
      userId: (json['user_id'] as num?)?.toInt(),
      namaTerdeteksi: (json['nama_terdeteksi'] ?? '').toString(),
      tipeAbsen: (json['tipe_absen'] ?? 'masuk').toString(),
      waktuAbsen: (json['waktu_absen'] ?? '').toString(),
      confidenceScore: (json['confidence_score'] as num?)?.toDouble(),
      statusVerifikasi: (json['status_verifikasi'] ?? 'pending').toString(),
      catatanAdmin: (json['catatan_admin'] ?? '').toString(),
      verifiedBy: (json['verified_by'] as num?)?.toInt(),
      verifiedByUsername: json['verified_by_username']?.toString(),
      verifiedAt: json['verified_at']?.toString(),
      username: json['username']?.toString(),
      email: json['email']?.toString(),
      fotoAbsenBase64: json['foto_absen_base64']?.toString(),
      hasFoto: json['has_foto'] == true ||
          (json['foto_absen_base64'] != null &&
              json['foto_absen_base64'].toString().isNotEmpty),
    );
  }
}

class WeeklyActivityItem {
  final String tanggal;
  final String hari;
  final int jumlah;
  final bool terverifikasi;

  WeeklyActivityItem({
    required this.tanggal,
    required this.hari,
    required this.jumlah,
    required this.terverifikasi,
  });

  factory WeeklyActivityItem.fromJson(Map<String, dynamic> json) {
    return WeeklyActivityItem(
      tanggal: (json['tanggal'] ?? '').toString(),
      hari: (json['hari'] ?? '').toString(),
      jumlah: (json['jumlah'] as num?)?.toInt() ?? 0,
      terverifikasi: json['terverifikasi'] == true,
    );
  }
}

class EmployeeDashboardData {
  final VeraUser user;
  final String? avatarBase64;
  final int datasetCount;
  final String tanggalHariIni;
  final LogAbsen? masukHariIni;
  final LogAbsen? pulangHariIni;
  final String bulan;
  final int totalLog;
  final int disetujui;
  final int pending;
  final int ditolak;
  final int hariHadir;
  final List<WeeklyActivityItem> aktivitasMingguan;
  final List<LogAbsen> riwayatTerbaru;

  EmployeeDashboardData({
    required this.user,
    this.avatarBase64,
    required this.datasetCount,
    required this.tanggalHariIni,
    this.masukHariIni,
    this.pulangHariIni,
    required this.bulan,
    required this.totalLog,
    required this.disetujui,
    required this.pending,
    required this.ditolak,
    required this.hariHadir,
    required this.aktivitasMingguan,
    required this.riwayatTerbaru,
  });

  factory EmployeeDashboardData.fromJson(Map<String, dynamic> json) {
    final absenToday = (json['absen_hari_ini'] as Map<String, dynamic>?) ?? {};
    final ringkasan = (json['ringkasan_bulan'] as Map<String, dynamic>?) ?? {};
    final weeklyRaw = (json['aktivitas_mingguan'] as List?) ?? [];
    final recentRaw = (json['riwayat_terbaru'] as List?) ?? [];

    return EmployeeDashboardData(
      user: VeraUser.fromJson(json['user'] as Map<String, dynamic>),
      avatarBase64: json['avatar_base64']?.toString(),
      datasetCount: (json['dataset_count'] as num?)?.toInt() ?? 0,
      tanggalHariIni: (json['tanggal_hari_ini'] ?? '').toString(),
      masukHariIni: absenToday['masuk'] != null
          ? LogAbsen.fromJson(absenToday['masuk'] as Map<String, dynamic>)
          : null,
      pulangHariIni: absenToday['pulang'] != null
          ? LogAbsen.fromJson(absenToday['pulang'] as Map<String, dynamic>)
          : null,
      bulan: (ringkasan['bulan'] ?? '').toString(),
      totalLog: (ringkasan['total_log'] as num?)?.toInt() ?? 0,
      disetujui: (ringkasan['disetujui'] as num?)?.toInt() ?? 0,
      pending: (ringkasan['pending'] as num?)?.toInt() ?? 0,
      ditolak: (ringkasan['ditolak'] as num?)?.toInt() ?? 0,
      hariHadir: (ringkasan['hari_hadir'] as num?)?.toInt() ?? 0,
      aktivitasMingguan: weeklyRaw
          .map((e) => WeeklyActivityItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      riwayatTerbaru: recentRaw
          .map((e) => LogAbsen.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class AdminOverviewData {
  final String tanggalHariIni;
  final int totalUser;
  final int totalKaryawan;
  final int totalAdmin;
  final int totalDataset;
  final int absenHariIni;
  final int absenPending;
  final int absenDisetujui;
  final int absenDitolak;
  final List<LogAbsen> antrianVerifikasi;

  AdminOverviewData({
    required this.tanggalHariIni,
    required this.totalUser,
    required this.totalKaryawan,
    required this.totalAdmin,
    required this.totalDataset,
    required this.absenHariIni,
    required this.absenPending,
    required this.absenDisetujui,
    required this.absenDitolak,
    required this.antrianVerifikasi,
  });

  factory AdminOverviewData.fromJson(Map<String, dynamic> json) {
    final stats = (json['stats'] as Map<String, dynamic>?) ?? {};
    final queueRaw = (json['antrian_verifikasi'] as List?) ?? [];

    return AdminOverviewData(
      tanggalHariIni: (json['tanggal_hari_ini'] ?? '').toString(),
      totalUser: (stats['total_user'] as num?)?.toInt() ?? 0,
      totalKaryawan: (stats['total_karyawan'] as num?)?.toInt() ?? 0,
      totalAdmin: (stats['total_admin'] as num?)?.toInt() ?? 0,
      totalDataset: (stats['total_dataset'] as num?)?.toInt() ?? 0,
      absenHariIni: (stats['absen_hari_ini'] as num?)?.toInt() ?? 0,
      absenPending: (stats['absen_pending'] as num?)?.toInt() ?? 0,
      absenDisetujui: (stats['absen_disetujui'] as num?)?.toInt() ?? 0,
      absenDitolak: (stats['absen_ditolak'] as num?)?.toInt() ?? 0,
      antrianVerifikasi: queueRaw
          .map((e) => LogAbsen.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
