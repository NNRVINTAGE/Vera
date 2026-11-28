import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../service/vera_api_service.dart';
import 'employee_dashboard_page.dart';
import 'face_capture_page.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _api = VeraApiService();

  String? _fotoBase64;
  Uint8List? _previewBytes;
  bool _obscurePassword = true;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _emailController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _ambilFotoWajah() async {
    final result = await Navigator.of(context).push<FaceCaptureResult>(
      MaterialPageRoute(
        builder: (_) =>
            const FaceCapturePage(title: "VERA - Ambil Dataset Wajah"),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _fotoBase64 = result.base64Image;
        _previewBytes = base64Decode(result.base64Image);
      });
    }
  }

  Future<void> _handleRegister() async {
    if (!_formKey.currentState!.validate()) return;
    if (_fotoBase64 == null || _fotoBase64!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
              "Foto wajah wajib diambil sebagai dataset pengenalan wajah."),
          backgroundColor: Colors.orange.shade800,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await _api.registerEmployee(
        email: _emailController.text,
        username: _usernameController.text,
        password: _passwordController.text,
        fotoBase64: _fotoBase64!,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Pendaftaran karyawan berhasil!"),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const EmployeeDashboardPage()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst("Exception: ", "")),
          backgroundColor: Colors.red.shade700,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Daftar Akun Karyawan - VERA")),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          "Registrasi Karyawan Baru",
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          "Foto wajah Anda akan disimpan ke tabel dataset (base64 binary) dan data akun ke tabel user.",
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                        const SizedBox(height: 18),

                        // Foto Wajah Dataset Picker
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F4FF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _previewBytes != null
                                  ? Colors.green
                                  : Colors.indigo.shade200,
                            ),
                          ),
                          child: Column(
                            children: [
                              if (_previewBytes != null)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.memory(
                                    _previewBytes!,
                                    height: 180,
                                    width: 180,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.face_retouching_natural,
                                  size: 64,
                                  color: Color(0xFF1E3A8A),
                                ),
                              const SizedBox(height: 10),
                              Text(
                                _previewBytes != null
                                    ? "Foto wajah siap disimpan (${(_fotoBase64!.length / 1024).toStringAsFixed(1)} KB Base64)"
                                    : "Belum ada foto wajah diambil",
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _previewBytes != null
                                      ? Colors.green.shade800
                                      : Colors.black54,
                                ),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _ambilFotoWajah,
                                icon: const Icon(Icons.camera_alt_outlined),
                                label: Text(_previewBytes != null
                                    ? "Ambil Ulang Foto Wajah"
                                    : "Ambil Foto Wajah"),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: "Email",
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return "Email wajib diisi";
                            }
                            if (!v.contains("@") || !v.contains(".")) {
                              return "Format email tidak valid";
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),

                        TextFormField(
                          controller: _usernameController,
                          decoration: const InputDecoration(
                            labelText: "Username",
                            hintText: "contoh: budi_santoso",
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().length < 3) {
                              return "Username minimal 3 karakter";
                            }
                            if (!RegExp(r'^[a-zA-Z0-9._-]+$')
                                .hasMatch(v.trim())) {
                              return "Hanya huruf, angka, titik, _ atau -";
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),

                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: "Password",
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              icon: Icon(_obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                              onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword),
                            ),
                          ),
                          validator: (v) => (v == null || v.length < 6)
                              ? "Password minimal 6 karakter"
                              : null,
                        ),
                        const SizedBox(height: 12),

                        TextFormField(
                          controller: _confirmPasswordController,
                          obscureText: _obscurePassword,
                          decoration: const InputDecoration(
                            labelText: "Konfirmasi Password",
                            prefixIcon: Icon(Icons.lock_reset_outlined),
                          ),
                          validator: (v) => v != _passwordController.text
                              ? "Konfirmasi password tidak cocok"
                              : null,
                        ),
                        const SizedBox(height: 20),

                        SizedBox(
                          height: 48,
                          child: FilledButton(
                            onPressed: _isSubmitting ? null : _handleRegister,
                            child: _isSubmitting
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    "Daftar sebagai Karyawan",
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
