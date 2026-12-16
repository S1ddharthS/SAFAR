import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

/// Default backend address for each platform. Override in the app (login screen → Server)
/// or at build time with --dart-define=API_URL=http://192.168.1.20:8000
String defaultServerUrl() {
  const fromEnv = String.fromEnvironment('API_URL');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (kIsWeb) return 'http://localhost:8000';
  if (defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:8000';
  return 'http://localhost:8000';
}

class SessionState {
  const SessionState({required this.serverUrl, this.token, this.user});

  final String serverUrl;
  final String? token;
  final Map<String, dynamic>? user;

  bool get signedIn => token != null && user != null;
  String get userId => (user?['id'] ?? '') as String;
  String get userName => (user?['name'] ?? '') as String;

  SessionState copyWith({String? serverUrl, String? token, Map<String, dynamic>? user, bool clear = false}) =>
      SessionState(
        serverUrl: serverUrl ?? this.serverUrl,
        token: clear ? null : (token ?? this.token),
        user: clear ? null : (user ?? this.user),
      );
}

class SessionNotifier extends Notifier<SessionState> {
  static const _kToken = 'token';
  static const _kUser = 'user';
  static const _kServer = 'server_url';

  SharedPreferences get _prefs => ref.read(prefsProvider);

  @override
  SessionState build() {
    final prefs = ref.read(prefsProvider);
    final rawUser = prefs.getString(_kUser);
    return SessionState(
      serverUrl: prefs.getString(_kServer) ?? defaultServerUrl(),
      token: prefs.getString(_kToken),
      user: rawUser == null ? null : jsonDecode(rawUser) as Map<String, dynamic>,
    );
  }

  Dio _bareDio() => Dio(BaseOptions(baseUrl: state.serverUrl, connectTimeout: const Duration(seconds: 8)));

  Future<void> login(String email, String password) async {
    final data = await Api.guard(() => _bareDio().post('/auth/login', data: {'email': email, 'password': password}));
    await _save(data as Map<String, dynamic>);
  }

  Future<void> register(String name, String email, String password) async {
    final data = await Api.guard(
      () => _bareDio().post('/auth/register', data: {'name': name, 'email': email, 'password': password}),
    );
    await _save(data as Map<String, dynamic>);
  }

  Future<void> _clearImageCaches() async {
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
    try {
      await CachedNetworkImageProvider.defaultCacheManager.emptyCache().timeout(const Duration(milliseconds: 500));
    } catch (_) {}
  }

  Future<void> _save(Map<String, dynamic> data) async {
    final prevUserId = state.userId;
    final token = data['token'] as String;
    final user = Map<String, dynamic>.from(data['user'] as Map);
    final nextUserId = (user['id'] ?? '') as String;
    if (prevUserId.isNotEmpty && prevUserId != nextUserId) {
      await _clearImageCaches();
    }
    await _prefs.setString(_kToken, token);
    await _prefs.setString(_kUser, jsonEncode(user));
    state = state.copyWith(token: token, user: user);
  }

  Future<void> updateUser(Map<String, dynamic> user) async {
    await _prefs.setString(_kUser, jsonEncode(user));
    state = state.copyWith(user: user);
  }

  Future<void> setServer(String url) async {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (!clean.startsWith('http')) clean = 'http://$clean';
    await _prefs.setString(_kServer, clean);
    state = state.copyWith(serverUrl: clean);
  }

  Future<void> logout() async {
    await _clearImageCaches();
    await _prefs.remove(_kToken);
    await _prefs.remove(_kUser);
    state = state.copyWith(clear: true);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

/// Whether the welcome / landing pages have been seen on this device.
class OnboardingNotifier extends Notifier<bool> {
  static const _key = 'onboarding_seen';

  @override
  bool build() => ref.read(prefsProvider).getBool(_key) ?? false;

  Future<void> complete() async {
    await ref.read(prefsProvider).setBool(_key, true);
    state = true;
  }
}

final onboardingSeenProvider = NotifierProvider<OnboardingNotifier, bool>(OnboardingNotifier.new);
