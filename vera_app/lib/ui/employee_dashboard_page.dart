import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/vera_models.dart';
import '../service/session_manager.dart';
import '../service/vera_api_service.dart';
import 'absen_page.dart';
import 'face_capture_page.dart';
import 'login_page.dart';

class EmployeeDashboardPage extends StatefulWidget {
  const EmployeeDashboardPage({super.key});

  @override
  State<EmployeeDashboardPage> createState() => _EmployeeDashboardPageState();
}

class _EmployeeDashboardPageState extends State<EmployeeDashboardPage> {
  final _api = VeraApiService();
  int _selectedIndex = 0;

  EmployeeDashboardData? _dashboard;
  List<LogAbsen> _riwayat = [];
  List<DatasetItem> _datasets = [];
  String _statusFilter = 'semua';

  bool _loadingDashboard = true;
  bool _loadingRiwayat = false;
  bool _loadingDatasets = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loadingDashboard = true;
      _error = null;
    });
    try {
      final data = await _api.getEmployeeDashboard();
      if (!mounted) return;
      setState(() {
        _dashboard = data;
        _loadingDashboard = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst("Exception: ", "");
        _loadingDashboard = false;
      });
    }
  }

  Future<void> _loadRiwayat() async {
    setState(() => _loadingRiwayat = true);
    try {
      final logs = await _api.getMyAbsen(status: _statusFilter);
      if (!mounted) return;
      setState(() {
        _riwayat = logs;
        _loadingRiwayat = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingRiwayat = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Future<void> _loadDatasets() async {
    setState(() => _loadingDatasets = true);
    try {
      final items = await _api.getMyDatasets();
      if (!mounted) return;
      setState(() {
        _datasets = items;
        _loadingDatasets = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingDatasets = false);
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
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

  Future<void> _bukaAbsen(String tipeAbsen) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AbsenLivePage(tipeAbsen: tipeAbsen)),
    );
    _loadDashboard();
    if (_selectedIndex == 1) _loadRiwayat();
  }

  Future<void> _logout() async {
    SessionManager.instance.clear();
    if (!mounted) return;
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

  Widget _statusChip(String status) {
    final c = _statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.4)),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }

  // ==================== TAB 1: OVERVIEW ====================

  Widget _buildOverviewTab() {
    if (_loadingDashboard) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _loadDashboard,
                child: const Text("Coba Lagi"),
              ),
            ],
          ),
        ),
      );
    }

    final d = _dashboard!;
    final avatarBytes = _safeDecodeBase64(d.avatarBase64);
    final totalProcessed = d.disetujui + d.ditolak + d.pending;
    final approvalRate = totalProcessed == 0
        ? 0
        : ((d.disetujui / totalProcessed) * 100).round();

    return RefreshIndicator(
      onRefresh: _loadDashboard,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header Profil Karyawan
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white24,
                  backgroundImage:
                      avatarBytes != null ? MemoryImage(avatarBytes) : null,
                  child: avatarBytes == null
                      ? const Icon(Icons.person, color: Colors.white, size: 32)
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Halo, ${d.user.username}",
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        d.user.email,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          "Tanggal: ${d.tanggalHariIni} • ${d.datasetCount} Foto Dataset",
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Status Absensi Hari Ini + Tombol Absen Wajah
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Absensi Hari Ini",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _todaySlotTile(
                          label: "Absen Masuk",
                          log: d.masukHariIni,
                          icon: Icons.login,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _todaySlotTile(
                          label: "Absen Pulang",
                          log: d.pulangHariIni,
                          icon: Icons.logout,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _bukaAbsen('masuk'),
                          icon: const Icon(Icons.face_retouching_natural),
                          label: const Text("Absen Masuk"),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _bukaAbsen('pulang'),
                          icon: const Icon(Icons.exit_to_app),
                          label: const Text("Absen Pulang"),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Ringkasan Bulan Ini
          Text(
            "Ringkasan Bulan (${d.bulan})",
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.1,
            children: [
              _statCard("Hari Hadir", "${d.hariHadir} hari",
                  Icons.calendar_today, const Color(0xFF1E3A8A)),
              _statCard("Terverifikasi", "${d.disetujui} ($approvalRate%)",
                  Icons.verified, Colors.green.shade700),
              _statCard("Menunggu Admin", "${d.pending}",
                  Icons.hourglass_top, Colors.orange.shade800),
              _statCard("Ditolak", "${d.ditolak}", Icons.cancel_outlined,
                  Colors.red.shade700),
            ],
          ),
          const SizedBox(height: 16),

          // Aktivitas 7 Hari Terakhir
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Aktivitas 7 Hari Terakhir",
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 110,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: d.aktivitasMingguan.map((item) {
                        final barHeight =
                            (item.jumlah * 26.0).clamp(8.0, 74.0);
                        final barColor = item.jumlah == 0
                            ? Colors.grey.shade300
                            : item.terverifikasi
                                ? Colors.green.shade600
                                : Colors.blue.shade600;
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              "${item.jumlah}",
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              width: 24,
                              height: barHeight,
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.hari,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.black54),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Riwayat Terbaru
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "Riwayat Absensi Terbaru",
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _selectedIndex = 1);
                  _loadRiwayat();
                },
                child: const Text("Lihat Semua"),
              ),
            ],
          ),
          if (d.riwayatTerbaru.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  "Belum ada riwayat absensi. Tekan tombol Absen Masuk untuk memulai.",
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            )
          else
            ...d.riwayatTerbaru.map((log) => _logCard(log)),
        ],
      ),
    );
  }

  Widget _todaySlotTile({
    required String label,
    required LogAbsen? log,
    required IconData icon,
  }) {
    final done = log != null;
    final jam = done && log.waktuAbsen.length >= 16
        ? log.waktuAbsen.substring(11, 16)
        : "--:--";
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: done
            ? Colors.green.withValues(alpha: 0.08)
            : Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: done ? Colors.green.shade300 : Colors.grey.shade300,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon,
                  size: 16, color: done ? Colors.green.shade700 : Colors.grey),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            jam,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: done ? Colors.black87 : Colors.black38,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            done ? "Status: ${log.statusVerifikasi}" : "Belum absen",
            style: TextStyle(
              fontSize: 11,
              color: done ? _statusColor(log.statusVerifikasi) : Colors.black45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    title,
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _logCard(LogAbsen log) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: log.tipeAbsen == 'masuk'
              ? Colors.blue.withValues(alpha: 0.12)
              : Colors.purple.withValues(alpha: 0.12),
          child: Icon(
            log.tipeAbsen == 'masuk' ? Icons.login : Icons.logout,
            color: log.tipeAbsen == 'masuk' ? Colors.blue : Colors.purple,
          ),
        ),
        title: Text(
          "Absen ${log.tipeAbsen.toUpperCase()}",
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(log.waktuAbsen, style: const TextStyle(fontSize: 12)),
            if (log.catatanAdmin.isNotEmpty)
              Text(
                "Catatan admin: ${log.catatanAdmin}",
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
          ],
        ),
        trailing: _statusChip(log.statusVerifikasi),
      ),
    );
  }

  // ==================== TAB 2: RIWAYAT ABSEN ====================

  Widget _buildRiwayatTab() {
    final filters = ['semua', 'pending', 'disetujui', 'ditolak'];
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: filters.map((f) {
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f.toUpperCase()),
                  selected: _statusFilter == f,
                  onSelected: (_) {
                    setState(() => _statusFilter = f);
                    _loadRiwayat();
                  },
                ),
              );
            }).toList(),
          ),
        ),
        Expanded(
          child: _loadingRiwayat
              ? const Center(child: CircularProgressIndicator())
              : _riwayat.isEmpty
                  ? const Center(child: Text("Belum ada data absensi."))
                  : RefreshIndicator(
                      onRefresh: _loadRiwayat,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _riwayat.length,
                        itemBuilder: (_, i) => _logCard(_riwayat[i]),
                      ),
                    ),
        ),
      ],
    );
  }

  // ==================== TAB 3: PROFIL & DATASET WAJAH ====================

  Future<void> _showEditProfileDialog() async {
    final user = SessionManager.instance.currentUser ?? _dashboard?.user;
    if (user == null) return;

    final usernameCtrl = TextEditingController(text: user.username);
    final emailCtrl = TextEditingController(text: user.email);
    final passwordCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Edit Profil Karyawan"),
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
                decoration: const InputDecoration(
                  labelText: "Password Baru (opsional)",
                  hintText: "Kosongkan jika tidak diganti",
                ),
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
            onPressed: () async {
              try {
                await _api.updateOwnProfile(
                  username: usernameCtrl.text,
                  email: emailCtrl.text,
                  password: passwordCtrl.text,
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                _showSnack(e.toString().replaceFirst("Exception: ", ""),
                    isError: true);
              }
            },
            child: const Text("Simpan"),
          ),
        ],
      ),
    );

    if (saved == true) {
      _showSnack("Profil berhasil diperbarui.");
      _loadDashboard();
    }
  }

  Future<void> _tambahFotoDataset() async {
    final capture = await Navigator.of(context).push<FaceCaptureResult>(
      MaterialPageRoute(
        builder: (_) =>
            const FaceCapturePage(title: "VERA - Tambah Foto Dataset"),
      ),
    );
    if (capture == null) return;
    try {
      await _api.addMyDataset(capture.base64Image);
      _showSnack("Foto dataset berhasil ditambahkan.");
      _loadDatasets();
      _loadDashboard();
    } catch (e) {
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Future<void> _hapusDataset(int datasetId) async {
    try {
      await _api.deleteMyDataset(datasetId);
      _showSnack("Foto dataset dihapus.");
      _loadDatasets();
      _loadDashboard();
    } catch (e) {
      _showSnack(e.toString().replaceFirst("Exception: ", ""), isError: true);
    }
  }

  Widget _buildProfilTab() {
    final user = SessionManager.instance.currentUser ?? _dashboard?.user;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      "Informasi Akun",
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    TextButton.icon(
                      onPressed: _showEditProfileDialog,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text("Edit"),
                    ),
                  ],
                ),
                const Divider(),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline),
                  title: const Text("Username"),
                  subtitle: Text(user?.username ?? "-"),
                ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.email_outlined),
                  title: const Text("Email"),
                  subtitle: Text(user?.email ?? "-"),
                ),
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.verified_user_outlined),
                  title: const Text("Akses"),
                  subtitle: Text((user?.role ?? "karyawan").toUpperCase()),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              "Dataset Wajah Saya (Base64)",
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            FilledButton.tonalIcon(
              onPressed: _tambahFotoDataset,
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text("Tambah Foto"),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_loadingDatasets)
          const Center(child: CircularProgressIndicator())
        else if (_datasets.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text("Belum ada foto dataset.", textAlign: TextAlign.center),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.9,
            ),
            itemCount: _datasets.length,
            itemBuilder: (_, i) {
              final ds = _datasets[i];
              final bytes = _safeDecodeBase64(ds.imageBase64);
              return Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: bytes != null
                          ? Image.memory(bytes, fit: BoxFit.cover)
                          : const Icon(Icons.image_not_supported, size: 40),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              ds.fileName,
                              style: const TextStyle(fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: Colors.red),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _hapusDataset(ds.id),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: _logout,
          icon: const Icon(Icons.logout, color: Colors.red),
          label: const Text("Keluar", style: TextStyle(color: Colors.red)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      "VERA - Dashboard Karyawan",
      "VERA - Riwayat Absensi",
      "VERA - Profil & Dataset",
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_selectedIndex]),
        actions: [
          IconButton(
            tooltip: "Refresh",
            icon: const Icon(Icons.refresh),
            onPressed: () {
              if (_selectedIndex == 0) _loadDashboard();
              if (_selectedIndex == 1) _loadRiwayat();
              if (_selectedIndex == 2) _loadDatasets();
            },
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
          _buildRiwayatTab(),
          _buildProfilTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (idx) {
          setState(() => _selectedIndex = idx);
          if (idx == 0) _loadDashboard();
          if (idx == 1) _loadRiwayat();
          if (idx == 2) _loadDatasets();
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: "Overview",
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: "Riwayat",
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: "Profil",
          ),
        ],
      ),
    );
  }
}
