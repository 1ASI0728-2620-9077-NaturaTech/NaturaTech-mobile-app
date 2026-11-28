import 'package:dio/dio.dart';
import '../services/session_manager.dart';

class DioInterceptor extends Interceptor {
  final SessionManager sessionManager;

  DioInterceptor(this.sessionManager);

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await sessionManager.getToken();

    if (token != null &&
        token.isNotEmpty &&
        !options.headers.containsKey('Authorization') &&
        !options.path.contains('/authentication/')) {
      options.headers['Authorization'] = 'Bearer $token';
    }

    handler.next(options);
  }
}
