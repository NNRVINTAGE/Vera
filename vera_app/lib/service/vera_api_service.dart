import 'package:dio/dio.dart';
import '../models/vera_models.dart';
import 'session_manager.dart';

class VeraApiService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 60),
    ),
  );

  String get _base => SessionManager.instance.serverBaseUrl;

  Options _authOptions() {
    final token = SessionManager.instance.token;
    return Options(
      headers: {
        "Content-Type": "application/json",
        if (token != null && token.isNotEmpty) "Authorization": "Bearer $token",
      },
    );
  }

  String _parseError(dynamic e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['message'] != null) {
        return data['message'].toString();
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        return "Tidak dapat terhubung ke server ($_base). Pastikan backend VERA aktif.";
      }
      return e.message ?? "Terjadi kesalahan jaringan.";
    }
    return e.toString().replaceFirst("Exception: ", "");
  }

  // ==================== AUTH ====================

  Future<VeraUser> login({
    required String identifier,
    required String password,
  }) async {
    try {
      final res = await _dio.post(
        "$_base/api/auth/login",
        data: {"identifier": identifier.trim(), "password": password},
      );
      final data = res.data as Map<String, dynamic>;
      final user = VeraUser.fromJson(data['user'] as Map<String, dynamic>);
      SessionManager.instance.setSession(
        authToken: data['token'].toString(),
        user: user,
      );
      return user;
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<VeraUser> registerEmployee({
    required String email,
    required String username,
    required String password,
    required String fotoBase64,
  }) async {
    try {
      final res = await _dio.post(
        "$_base/api/auth/register",
        data: {
          "email": email.trim(),
          "username": username.trim(),
          "password": password,
          "foto_base64": fotoBase64,
        },
      );
      final data = res.data as Map<String, dynamic>;
      final user = VeraUser.fromJson(data['user'] as Map<String, dynamic>);
      SessionManager.instance.setSession(
        authToken: data['token'].toString(),
        user: user,
      );
      return user;
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<VeraUser> updateOwnProfile({
    required String username,
    required String email,
    String? password,
  }) async {
    try {
      final body = <String, dynamic>{
        "username": username.trim(),
        "email": email.trim(),
      };
      if (password != null && password.isNotEmpty) {
        body["password"] = password;
      }
      final res = await _dio.put(
        "$_base/api/auth/profile",
        data: body,
        options: _authOptions(),
      );
      final user = VeraUser.fromJson(res.data['user'] as Map<String, dynamic>);
      SessionManager.instance.updateUser(user);
      return user;
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  // ==================== KARYAWAN ====================

  Future<EmployeeDashboardData> getEmployeeDashboard() async {
    try {
      final res = await _dio.get(
        "$_base/api/employee/dashboard",
        options: _authOptions(),
      );
      return EmployeeDashboardData.fromJson(res.data as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<List<LogAbsen>> getMyAbsen({String? status}) async {
    try {
      final res = await _dio.get(
        "$_base/api/absen/me",
        queryParameters: {
          if (status != null && status.isNotEmpty && status != 'semua')
            "status": status,
        },
        options: _authOptions(),
      );
      final list = (res.data['data'] as List?) ?? [];
      return list
          .map((e) => LogAbsen.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<List<DatasetItem>> getMyDatasets() async {
    try {
      final res = await _dio.get(
        "$_base/api/dataset/me",
        options: _authOptions(),
      );
      final list = (res.data['data'] as List?) ?? [];
      return list
          .map((e) => DatasetItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<DatasetItem> addMyDataset(String fotoBase64) async {
    try {
      final res = await _dio.post(
        "$_base/api/dataset/me",
        data: {"foto_base64": fotoBase64},
        options: _authOptions(),
      );
      return DatasetItem.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<void> deleteMyDataset(int datasetId) async {
    try {
      await _dio.delete(
        "$_base/api/dataset/me/$datasetId",
        options: _authOptions(),
      );
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  // ==================== ADMIN ====================

  Future<AdminOverviewData> getAdminOverview() async {
    try {
      final res = await _dio.get(
        "$_base/api/admin/overview",
        options: _authOptions(),
      );
      return AdminOverviewData.fromJson(res.data as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<List<VeraUser>> getAdminUsers({String? role, String? query}) async {
    try {
      final res = await _dio.get(
        "$_base/api/admin/users",
        queryParameters: {
          if (role != null && role.isNotEmpty && role != 'semua') "role": role,
          if (query != null && query.trim().isNotEmpty) "q": query.trim(),
        },
        options: _authOptions(),
      );
      final list = (res.data['data'] as List?) ?? [];
      return list
          .map((e) => VeraUser.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<VeraUser> createAdminUser({
    required String username,
    required String email,
    required String password,
    required String role,
    String status = 'aktif',
    String? fotoBase64,
  }) async {
    try {
      final res = await _dio.post(
        "$_base/api/admin/users",
        data: {
          "username": username.trim(),
          "email": email.trim(),
          "password": password,
          "role": role,
          "status": status,
          if (fotoBase64 != null && fotoBase64.isNotEmpty)
            "foto_base64": fotoBase64,
        },
        options: _authOptions(),
      );
      return VeraUser.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<VeraUser> updateAdminUser({
    required int userId,
    required String username,
    required String email,
    required String role,
    required String status,
    String? password,
  }) async {
    try {
      final body = <String, dynamic>{
        "username": username.trim(),
        "email": email.trim(),
        "role": role,
        "status": status,
      };
      if (password != null && password.isNotEmpty) {
        body["password"] = password;
      }
      final res = await _dio.put(
        "$_base/api/admin/users/$userId",
        data: body,
        options: _authOptions(),
      );
      return VeraUser.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<void> deleteAdminUser(int userId) async {
    try {
      await _dio.delete(
        "$_base/api/admin/users/$userId",
        options: _authOptions(),
      );
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<List<LogAbsen>> getAdminAbsen({String? status, String? query}) async {
    try {
      final res = await _dio.get(
        "$_base/api/admin/absen",
        queryParameters: {
          if (status != null && status.isNotEmpty && status != 'semua')
            "status": status,
          if (query != null && query.trim().isNotEmpty) "q": query.trim(),
        },
        options: _authOptions(),
      );
      final list = (res.data['data'] as List?) ?? [];
      return list
          .map((e) => LogAbsen.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<LogAbsen> getAdminAbsenDetail(int logId) async {
    try {
      final res = await _dio.get(
        "$_base/api/admin/absen/$logId",
        options: _authOptions(),
      );
      return LogAbsen.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<LogAbsen> createManualAbsen({
    int? userId,
    required String namaTerdeteksi,
    required String tipeAbsen,
    required String statusVerifikasi,
    required String catatanAdmin,
  }) async {
    try {
      final res = await _dio.post(
        "$_base/api/admin/absen",
        data: {
          if (userId != null) "user_id": userId,
          "nama_terdeteksi": namaTerdeteksi.trim(),
          "tipe_absen": tipeAbsen,
          "status_verifikasi": statusVerifikasi,
          "catatan_admin": catatanAdmin.trim(),
        },
        options: _authOptions(),
      );
      return LogAbsen.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<LogAbsen> verifyAbsen({
    required int logId,
    required String statusVerifikasi,
    String catatanAdmin = '',
  }) async {
    try {
      final res = await _dio.put(
        "$_base/api/admin/absen/$logId/verify",
        data: {
          "status_verifikasi": statusVerifikasi,
          "catatan_admin": catatanAdmin.trim(),
        },
        options: _authOptions(),
      );
      return LogAbsen.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<LogAbsen> updateAbsen({
    required int logId,
    required String tipeAbsen,
    required String statusVerifikasi,
    required String catatanAdmin,
  }) async {
    try {
      final res = await _dio.put(
        "$_base/api/admin/absen/$logId",
        data: {
          "tipe_absen": tipeAbsen,
          "status_verifikasi": statusVerifikasi,
          "catatan_admin": catatanAdmin.trim(),
        },
        options: _authOptions(),
      );
      return LogAbsen.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<void> deleteAbsen(int logId) async {
    try {
      await _dio.delete(
        "$_base/api/admin/absen/$logId",
        options: _authOptions(),
      );
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<List<DatasetItem>> getAdminDatasets({int? userId}) async {
    try {
      final res = await _dio.get(
        "$_base/api/admin/datasets",
        queryParameters: {
          if (userId != null) "user_id": userId,
          "include_base64": "1",
        },
        options: _authOptions(),
      );
      final list = (res.data['data'] as List?) ?? [];
      return list
          .map((e) => DatasetItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<DatasetItem> addAdminDataset({
    required int userId,
    required String fotoBase64,
  }) async {
    try {
      final res = await _dio.post(
        "$_base/api/admin/datasets",
        data: {"user_id": userId, "foto_base64": fotoBase64},
        options: _authOptions(),
      );
      return DatasetItem.fromJson(res.data['data'] as Map<String, dynamic>);
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<void> deleteAdminDataset(int datasetId) async {
    try {
      await _dio.delete(
        "$_base/api/admin/datasets/$datasetId",
        options: _authOptions(),
      );
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }

  Future<int> syncDatasets() async {
    try {
      final res = await _dio.post(
        "$_base/api/admin/datasets/sync",
        options: _authOptions(),
      );
      return (res.data['synced_count'] as num?)?.toInt() ?? 0;
    } catch (e) {
      throw Exception(_parseError(e));
    }
  }
}
