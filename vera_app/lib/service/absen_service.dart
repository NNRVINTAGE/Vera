import 'dart:io';
import 'package:dio/dio.dart';
import 'session_manager.dart';

class AbsenService {
  // Mengikuti konfigurasi alamat server di SessionManager (default: http://10.0.2.2:5000)
  String get baseUrl => "${SessionManager.instance.serverBaseUrl}/absen";

  // Memasukkan pengaturan timeout langsung ke dalam BaseOptions Dio
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 120),
      receiveTimeout: const Duration(seconds: 120),
    ),
  );

  // Signature tetap kompatibel dengan pemanggilan lama kirimAbsenWajah(File imageFile)
  Future<dynamic> kirimAbsenWajah(
    File imageFile, {
    String tipeAbsen = 'masuk',
  }) async {
    try {
      String fileName = imageFile.path.split('/').last;

      FormData formData = FormData.fromMap({
        "image": await MultipartFile.fromFile(imageFile.path, filename: fileName),
        "tipe_absen": tipeAbsen,
      });

      final token = SessionManager.instance.token;
      final headers = <String, dynamic>{};
      if (token != null && token.isNotEmpty) {
        headers["Authorization"] = "Bearer $token";
      }

      Response response = await _dio.post(
        baseUrl,
        data: formData,
        options: Options(headers: headers),
      );

      return response.data;
    } catch (e) {
      throw Exception("Koneksi Gagal: $e");
    }
  }
}