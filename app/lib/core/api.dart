import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session.dart';

class ApiError implements Exception {
  ApiError(this.message, {this.status});
  final String message;
  final int? status;

  @override
  String toString() => message;
}

class Api {
  Api(this.dio, this.baseUrl, this.onUnauthorized);

  final Dio dio;
  final String baseUrl;
  final void Function() onUnauthorized;

  /// Absolute URL for a server path such as /uploads/x.jpg.
  String url(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$baseUrl$path';
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _run(() => dio.get(path, queryParameters: query));

  Future<dynamic> post(String path, {Object? data}) => _run(() => dio.post(path, data: data));

  Future<dynamic> put(String path, {Object? data}) => _run(() => dio.put(path, data: data));

  Future<dynamic> patch(String path, {Object? data}) => _run(() => dio.patch(path, data: data));

  Future<dynamic> delete(String path) => _run(() => dio.delete(path));

  Future<List<int>> downloadBytes(String path) async {
    final res = await _run(() => dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes)));
    return (res as List).cast<int>();
  }

  Future<dynamic> upload(
    String path,
    FormData form, {
    void Function(int sent, int total)? onProgress,
    CancelToken? cancel,
    String method = 'POST',
  }) =>
      _run(() => dio.request(
            path,
            data: form,
            onSendProgress: onProgress,
            cancelToken: cancel,
            options: Options(method: method, sendTimeout: const Duration(minutes: 10), receiveTimeout: const Duration(minutes: 5)),
          ));

  Future<dynamic> _run(Future<Response<dynamic>> Function() call) async {
    try {
      return await guard(call);
    } on ApiError catch (e) {
      if (e.status == 401) onUnauthorized();
      rethrow;
    }
  }

  static Future<dynamic> guard(Future<Response<dynamic>> Function() call) async {
    try {
      final res = await call();
      return res.data;
    } on DioException catch (e) {
      throw ApiError(_message(e), status: e.response?.statusCode);
    }
  }

  static String _message(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['detail'] != null) {
      final detail = data['detail'];
      if (detail is String) return detail;
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map && first['msg'] != null) {
          final field = (first['loc'] is List && (first['loc'] as List).isNotEmpty) ? (first['loc'] as List).last : '';
          return '$field: ${first['msg']}'.replaceFirst(RegExp(r'^: '), '');
        }
      }
    }
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
        return "Can't reach the SAFAR server. Is the backend running, and is the server address right?";
      case DioExceptionType.receiveTimeout:
        return 'The server took too long to answer. Try again.';
      case DioExceptionType.cancel:
        return 'Cancelled';
      default:
        return 'Something went wrong (${e.response?.statusCode ?? e.type.name}).';
    }
  }
}

final apiProvider = Provider<Api>((ref) {
  final session = ref.watch(sessionProvider);
  final dio = Dio(BaseOptions(
    baseUrl: session.serverUrl,
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(minutes: 3), // AI planning can take a while
  ));
  final token = session.token;
  if (token != null) {
    dio.options.headers['Authorization'] = 'Bearer $token';
  }
  return Api(dio, session.serverUrl, () => ref.read(sessionProvider.notifier).logout());
});
