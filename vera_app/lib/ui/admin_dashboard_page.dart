import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/vera_models.dart';
import '../service/session_manager.dart';
import '../service/vera_api_service.dart';
import 'face_capture_page.dart';
import 'login_page.dart';

class AdminDashboardPage extends StatefulWidget {
  const AdminDashboardPage({super.key});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  final _api = VeraApiService();
  int _selectedIndex = 0;

  AdminOverviewData? _overview;
  List<LogAbsen> _absenList = [];
  List<VeraUser> _userList = [];
  List<DatasetItem> _datasetList = [];

  String _absenFilter = 'semua';
  String _absenQuery = '';
  String _userRoleFilter = 'semua';
  String _userQuery = '';

  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  Future<void> _loadOverview() async {
    setState(() => _loading = true);
    try {
      final data = await _api.getAdminOverview();
      if (!mounted) return;
      setState(() {
        _overview = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Future<void> _loadAbsen() async {
    setState(() => _loading = true);
    try {
      final list = await _api.getAdminAbsen(
        status: _absenFilter,
        query: _absenQuery,
      );
      if (!mounted) return;
      setState(() {
        _absenList = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Future<void> _loadUsers() async {
    setState(() => _loading = true);
    try {
      final list = await _api.getAdminUsers(
        role: _userRoleFilter,
        query: _userQuery,
      );
      if (!mounted) return;
      setState(() {
        _userList = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Future<void> _loadDatasets() async {
    setState(() => _loading = true);
    try {
      final list = await _api.getAdminDatasets();
      if (!mounted) return;
      setState(() {
        _datasetList = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  void _refreshCurrentTab() {
    if (_selectedIndex == 0) _loadOverview();
    if (_selectedIndex == 1) _loadAbsen();
    if (_selectedIndex == 2) _loadUsers();
    if (_selectedIndex == 3) _loadDatasets();
  }

  void _logout() {
    SessionManager.instance.clear();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (_) => false,
    );
  }

  Uint8List? _safeDecodeBase64(String? b64) {
    if (b64 == null || b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'disetujui':
        return Colors.green.shade700;
      case 'ditolak':
        return Colors.red.shade700;
      default:
        return Colors.orange.shade800;
    }
  }

  Widget _statusBadge(String status) {
    final c = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  // ==================== VERIFIKASI & CRUD LOG ABSEN ====================

  Future<void> _showVerifyDialog(LogAbsen log, String targetStatus) async {
    final noteCtrl = TextEditingController(text: log.catatanAdmin);
    final label = targetStatus == 'disetujui' ? 'Setujui' : 'Tolak';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("$label Absensi #${log.id}"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Karyawan: ${log.displayName}"),
            Text("Waktu: ${log.waktuAbsen} (${log.tipeAbsen.toUpperCase()})"),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: "Catatan Admin (opsional)",
                hintText: "Contoh: Terverifikasi sesuai jadwal",
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Batal"),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  targetStatus == 'disetujui' ? Colors.green : Colors.red,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(label),
          ),
        ],
      ),
    );

    if (ok == true) {
      try {
        await _api.verifyAbsen(
          logId: log.id,
          statusVerifikasi: targetStatus,
          catatanAdmin: noteCtrl.text,
        );
        _showSnack("Absensi #${log.id} berhasil diubah menjadi $targetStatus.");
        _refreshCurrentTab();
      } catch (e) {
        _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
      }
    }
  }

  Future<void> _showAbsenDetailSheet(LogAbsen log) async {
    LogAbsen detail = log;
    try {
      detail = await _api.getAdminAbsenDetail(log.id);
    } catch (_) {}
    if (!mounted) return;

    final fotoBytes = _safeDecodeBase64(detail.fotoAbsenBase64);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    "Detail Absensi #${detail.id}",
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  _statusBadge(detail.statusVerifikasi),
                ],
              ),
              const SizedBox(height: 12),
              if (fotoBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(fotoBytes, height: 200, fit: BoxFit.cover),
                ),
              const SizedBox(height: 12),
              Text("Nama / User: ${detail.displayName}"),
              Text("Tipe Absen: ${detail.tipeAbsen.toUpperCase()}"),
              Text("Waktu: ${detail.waktuAbsen}"),
              if (detail.confidenceScore != null)
                Text(
                    "Cosine Distance Score: ${detail.confidenceScore!.toStringAsFixed(4)}"),
              if (detail.catatanAdmin.isNotEmpty)
                Text("Catatan Admin: ${detail.catatanAdmin}"),
              if (detail.verifiedByUsername != null)
                Text(
                    "Diverifikasi oleh: ${detail.verifiedByUsername} (${detail.verifiedAt ?? ''})"),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style:
                          FilledButton.styleFrom(backgroundColor: Colors.green),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showVerifyDialog(detail, 'disetujui');
                      },
                      icon: const Icon(Icons.check),
                      label: const Text("Setujui"),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style:
                          FilledButton.styleFrom(backgroundColor: Colors.red),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showVerifyDialog(detail, 'ditolak');
                      },
                      icon: const Icon(Icons.close),
                      label: const Text("Tolak"),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  try {
                    await _api.deleteAbsen(detail.id);
                    _showSnack("Log absensi dihapus.");
                    _refreshCurrentTab();
                  } catch (e) {
                    _showSnack(e.toString().replaceFirst("Exception: ", ""),
                        isError: true);
                  }
                },
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                label: const Text("Hapus Log Absensi",
                    style: TextStyle(color: Colors.red)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showCreateManualAbsenDialog() async {
    if (_userList.isEmpty) {
      try {
        _userList = await _api.getAdminUsers();
      } catch (_) {}
    }
    if (!mounted) return;

    int? selectedUserId =
        _userList.isNotEmpty ? _userList.first.id : null;
    final namaCtrl = TextEditingController(
      text: _userList.isNotEmpty ? _userList.first.username : '',
    );
    String tipe = 'masuk';
    String status = 'disetujui';
    final noteCtrl = TextEditingController(text: 'Input manual oleh admin');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text("Tambah Log Absensi Manual"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_userList.isNotEmpty)
                  DropdownButtonFormField<int>(
                    value: selectedUserId,
                    decoration: const InputDecoration(labelText: "Pilih User"),
                    items: _userList
                        .map((u) => DropdownMenuItem(
                              value: u.id,
                              child: Text("${u.username} (${u.role})"),
                            ))
                        .toList(),
                    onChanged: (v) {
                      setDlgState(() {
                        selectedUserId = v;
                        final u = _userList.firstWhere((e) => e.id == v);
                        namaCtrl.text = u.username;
                      });
                    },
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: namaCtrl,
                  decoration:
                      const InputDecoration(labelText: "Nama Terdeteksi"),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: tipe,
                  decoration: const InputDecoration(labelText: "Tipe Absen"),
                  items: const [
                    DropdownMenuItem(value: 'masuk', child: Text("MASUK")),
                    DropdownMenuItem(value: 'pulang', child: Text("PULANG")),
                  ],
                  onChanged: (v) => setDlgState(() => tipe = v ?? 'masuk'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration:
                      const InputDecoration(labelText: "Status Verifikasi"),
                  items: const [
                    DropdownMenuItem(
                        value: 'disetujui', child: Text("DISETUJUI")),
                    DropdownMenuItem(value: 'pending', child: Text("PENDING")),
                    DropdownMenuItem(value: 'ditolak', child: Text("DITOLAK")),
                  ],
                  onChanged: (v) =>
                      setDlgState(() => status = v ?? 'disetujui'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration:
                      const InputDecoration(labelText: "Catatan Admin"),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Batal"),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Simpan"),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        await _api.createManualAbsen(
          userId: selectedUserId,
          namaTerdeteksi: namaCtrl.text,
          tipeAbsen: tipe,
          statusVerifikasi: status,
          catatanAdmin: noteCtrl.text,
        );
        _showSnack("Log absensi manual ditambahkan.");
        _loadAbsen();
      } catch (e) {
        _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
      }
    }
  }

  // ==================== CRUD USER ====================

  Future<void> _showUserFormDialog({VeraUser? existing}) async {
    final usernameCtrl = TextEditingController(text: existing?.username ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final passwordCtrl = TextEditingController();
    String role = existing?.role ?? 'karyawan';
    String status = existing?.status ?? 'aktif';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(existing == null ? "Tambah User Baru" : "Edit User"),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: usernameCtrl,
                  decoration: const InputDecoration(labelText: "Username"),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: "Email"),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passwordCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: existing == null
                        ? "Password (min 6 karakter)"
                        : "Password Baru (opsional)",
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: "Role"),
                  items: const [
                    DropdownMenuItem(
                        value: 'karyawan', child: Text("KARYAWAN")),
                    DropdownMenuItem(value: 'admin', child: Text("ADMIN")),
                  ],
                  onChanged: (v) => setDlgState(() => role = v ?? 'karyawan'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: "Status"),
                  items: const [
                    DropdownMenuItem(value: 'aktif', child: Text("AKTIF")),
                    DropdownMenuItem(
                        value: 'nonaktif', child: Text("NONAKTIF")),
                  ],
                  onChanged: (v) => setDlgState(() => status = v ?? 'aktif'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Batal"),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Simpan"),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      try {
        if (existing == null) {
          await _api.createAdminUser(
            username: usernameCtrl.text,
            email: emailCtrl.text,
            password: passwordCtrl.text,
            role: role,
            status: status,
          );
          _showSnack("User baru berhasil dibuat.");
        } else {
          await _api.updateAdminUser(
            userId: existing.id,
            username: usernameCtrl.text,
            email: emailCtrl.text,
            role: role,
            status: status,
            password: passwordCtrl.text,
          );
          _showSnack("Data user diperbarui.");
        }
        _loadUsers();
      } catch (e) {
        _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
      }
    }
  }

  Future<void> _confirmDeleteUser(VeraUser user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Hapus User?"),
        content: Text(
          "User '${user.username}' beserta seluruh foto dataset wajahnya akan dihapus permanen.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Batal"),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Hapus"),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await _api.deleteAdminUser(user.id);
        _showSnack("User '${user.username}' berhasil dihapus.");
        _loadUsers();
      } catch (e) {
        _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
      }
    }
  }

  // ==================== CRUD DATASET ====================

  Future<void> _addDatasetForUser() async {
    if (_userList.isEmpty) {
      try {
        _userList = await _api.getAdminUsers();
      } catch (_) {}
    }
    if (!mounted) return;
    if (_userList.isEmpty) {
      _showSnack("Belum ada user terdaftar.", isError: true);
      return;
    }

    int selectedUserId = _userList.first.id;
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text("Pilih User untuk Dataset Wajah"),
          content: DropdownButtonFormField<int>(
            value: selectedUserId,
            items: _userList
                .map((u) => DropdownMenuItem(
                      value: u.id,
                      child: Text("${u.username} (${u.role})"),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) setDlgState(() => selectedUserId = v);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Batal"),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selectedUserId),
              child: const Text("Buka Kamera"),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    final capture = await Navigator.of(context).push<FaceCaptureResult>(
      MaterialPageRoute(
        builder: (_) =>
            const FaceCapturePage(title: "VERA Admin - Ambil Dataset Wajah"),
      ),
    );
    if (capture == null) return;

    try {
      await _api.addAdminDataset(
        userId: chosen,
        fotoBase64: capture.base64Image,
      );
      _showSnack("Dataset wajah berhasil ditambahkan & disinkronkan.");
      _loadDatasets();
    } catch (e) {
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  // ==================== TAB BUILDERS ====================

  Widget _buildOverviewTab() {
    if (_loading && _overview == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final o = _overview;
    if (o == null) {
      return Center(
        child: FilledButton(
          onPressed: _loadOverview,
          child: const Text("Muat Overview Admin"),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadOverview,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            "Ringkasan Sistem VERA (${o.tanggalHariIni})",
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.0,
            children: [
              _kpiCard("Menunggu Verifikasi", "${o.absenPending}",
                  Icons.pending_actions, Colors.orange.shade800),
              _kpiCard("Absen Hari Ini", "${o.absenHariIni}",
                  Icons.today, const Color(0xFF1E3A8A)),
              _kpiCard("Total Karyawan", "${o.totalKaryawan}",
                  Icons.groups, Colors.teal.shade700),
              _kpiCard("Disetujui", "${o.absenDisetujui}",
                  Icons.verified, Colors.green.shade700),
              _kpiCard("Ditolak", "${o.absenDitolak}",
                  Icons.cancel_outlined, Colors.red.shade700),
              _kpiCard("Dataset Wajah", "${o.totalDataset}",
                  Icons.face_retouching_natural, Colors.indigo),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "Antrian Verifikasi Cepat",
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              TextButton(
                onPressed: () {
                  setState(() {
                    _selectedIndex = 1;
                    _absenFilter = 'pending';
                  });
                  _loadAbsen();
                },
                child: const Text("Kelola Semua"),
              ),
            ],
          ),
          if (o.antrianVerifikasi.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  "Semua absensi sudah diverifikasi. Tidak ada antrian pending.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            )
          else
            ...o.antrianVerifikasi.map((log) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    onTap: () => _showAbsenDetailSheet(log),
                    title: Text(
                      "${log.displayName} • ${log.tipeAbsen.toUpperCase()}",
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      "${log.waktuAbsen}"
                      "${log.confidenceScore != null ? ' • Score: ${log.confidenceScore!.toStringAsFixed(3)}' : ''}",
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: "Setujui",
                          icon: const Icon(Icons.check_circle,
                              color: Colors.green),
                          onPressed: () =>
                              _showVerifyDialog(log, 'disetujui'),
                        ),
                        IconButton(
                          tooltip: "Tolak",
                          icon: const Icon(Icons.cancel, color: Colors.red),
                          onPressed: () => _showVerifyDialog(log, 'ditolak'),
                        ),
                      ],
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _kpiCard(String title, String val, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.14),
              child: Icon(icon, color: color, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(val,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(title,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.black54),
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAbsenTab() {
    final filters = ['semua', 'pending', 'disetujui', 'ditolak'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            decoration: const InputDecoration(
              hintText: "Cari nama karyawan...",
              prefixIcon: Icon(Icons.search),
            ),
            onSubmitted: (v) {
              _absenQuery = v;
              _loadAbsen();
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: filters.map((f) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f.toUpperCase()),
                  selected: _absenFilter == f,
                  onSelected: (_) {
                    setState(() => _absenFilter = f);
                    _loadAbsen();
                  },
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _absenList.isEmpty
                  ? const Center(child: Text("Tidak ada log absensi."))
                  : RefreshIndicator(
                      onRefresh: _loadAbsen,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _absenList.length,
                        itemBuilder: (_, i) {
                          final log = _absenList[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              onTap: () => _showAbsenDetailSheet(log),
                              title: Text(
                                "${log.displayName} (${log.tipeAbsen.toUpperCase()})",
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                "${log.waktuAbsen}"
                                "${log.catatanAdmin.isNotEmpty ? '\n${log.catatanAdmin}' : ''}",
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: _statusBadge(log.statusVerifikasi),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildUsersTab() {
    final roles = ['semua', 'karyawan', 'admin'];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            decoration: const InputDecoration(
              hintText: "Cari username atau email...",
              prefixIcon: Icon(Icons.search),
            ),
            onSubmitted: (v) {
              _userQuery = v;
              _loadUsers();
            },
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: roles.map((r) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(r.toUpperCase()),
                  selected: _userRoleFilter == r,
                  onSelected: (_) {
                    setState(() => _userRoleFilter = r);
                    _loadUsers();
                  },
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _userList.isEmpty
                  ? const Center(child: Text("Tidak ada data user."))
                  : RefreshIndicator(
                      onRefresh: _loadUsers,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _userList.length,
                        itemBuilder: (_, i) {
                          final u = _userList[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: u.isAdmin
                                    ? Colors.indigo.withValues(alpha: 0.15)
                                    : Colors.teal.withValues(alpha: 0.15),
                                child: Icon(
                                  u.isAdmin
                                      ? Icons.admin_panel_settings
                                      : Icons.person,
                                  color: u.isAdmin ? Colors.indigo : Colors.teal,
                                ),
                              ),
                              title: Text(
                                "${u.username} (${u.role.toUpperCase()})",
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                "${u.email}\nStatus: ${u.status} • Dataset: ${u.datasetCount} • Absen: ${u.absenCount}",
                                style: const TextStyle(fontSize: 12),
                              ),
                              isThreeLine: true,
                              trailing: PopupMenuButton<String>(
                                onSelected: (action) {
                                  if (action == 'edit') {
                                    _showUserFormDialog(existing: u);
                                  } else if (action == 'delete') {
                                    _confirmDeleteUser(u);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                      value: 'edit', child: Text("Edit User")),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text("Hapus User",
                                        style: TextStyle(color: Colors.red)),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _buildDatasetsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () async {
                    try {
                      final count = await _api.syncDatasets();
                      _showSnack(
                          "Berhasil sinkronisasi $count foto ke DeepFace.");
                    } catch (e) {
                      _showSnack(e.toString().replaceFirst("Exception: ", ""),
                          isError: true);
                    }
                  },
                  icon: const Icon(Icons.sync),
                  label: const Text("Sinkronkan ke DeepFace"),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _datasetList.isEmpty
                  ? const Center(
                      child: Text("Belum ada foto di tabel dataset."))
                  : RefreshIndicator(
                      onRefresh: _loadDatasets,
                      child: GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 0.85,
                        ),
                        itemCount: _datasetList.length,
                        itemBuilder: (_, i) {
                          final ds = _datasetList[i];
                          final bytes = _safeDecodeBase64(ds.imageBase64);
                          return Card(
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: bytes != null
                                      ? Image.memory(bytes, fit: BoxFit.cover)
                                      : const Icon(Icons.image_not_supported,
                                          size: 40),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ds.username ?? "User #${ds.userId}",
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              ds.fileName,
                                              style: const TextStyle(
                                                  fontSize: 10,
                                                  color: Colors.black54),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.delete_outline,
                                            color: Colors.red, size: 18),
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        onPressed: () async {
                                          try {
                                            await _api
                                                .deleteAdminDataset(ds.id);
                                            _showSnack("Dataset dihapus.");
                                            _loadDatasets();
                                          } catch (e) {
                                            _showSnack(
                                              e
                                                  .toString()
                                                  .replaceFirst(
                                                      "Exception: ", ""),
                                              isError: true,
                                            );
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }

  Widget? _buildFab() {
    if (_selectedIndex == 1) {
      return FloatingActionButton.extended(
        onPressed: _showCreateManualAbsenDialog,
        icon: const Icon(Icons.add),
        label: const Text("Absen Manual"),
      );
    }
    if (_selectedIndex == 2) {
      return FloatingActionButton.extended(
        onPressed: () => _showUserFormDialog(),
        icon: const Icon(Icons.person_add),
        label: const Text("Tambah User"),
      );
    }
    if (_selectedIndex == 3) {
      return FloatingActionButton.extended(
        onPressed: _addDatasetForUser,
        icon: const Icon(Icons.add_a_photo),
        label: const Text("Tambah Dataset"),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      "VERA Admin - Overview",
      "VERA Admin - Verifikasi Absensi",
      "VERA Admin - Kelola User",
      "VERA Admin - Dataset Wajah",
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_selectedIndex]),
        actions: [
          IconButton(
            tooltip: "Refresh",
            icon: const Icon(Icons.refresh),
            onPressed: _refreshCurrentTab,
          ),
          IconButton(
            tooltip: "Keluar",
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          _buildOverviewTab(),
          _buildAbsenTab(),
          _buildUsersTab(),
          _buildDatasetsTab(),
        ],
      ),
      floatingActionButton: _buildFab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) {
          setState(() => _selectedIndex = idx);
          _refreshCurrentTab();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics),
            label: "Overview",
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: "Verifikasi",
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: "Users",
          ),
          NavigationDestination(
            icon: Icon(Icons.face_outlined),
            selectedIcon: Icon(Icons.face),
            label: "Dataset",
          ),
        ],
      ),
    );
  }
}
