import '../models/vera_models.dart';

class SessionManager {
  SessionManager._();
  static final SessionManager instance = SessionManager._();

  // Ganti default sesuai jaringan laptop Anda, atau http://10.0.2.2:5000 untuk emulator Android
  String serverBaseUrl = "http://10.0.2.2:5000";

  String? token;
  VeraUser? currentUser;

  bool get isLoggedIn => token != null && currentUser != null;

  void setSession({required String authToken, required VeraUser user}) {
    token = authToken;
    currentUser = user;
  }

  void updateUser(VeraUser user) {
    currentUser = user;
  }

  void setServerBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    serverBaseUrl = trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  void clear() {
    token = null;
    currentUser = null;
  }
}
