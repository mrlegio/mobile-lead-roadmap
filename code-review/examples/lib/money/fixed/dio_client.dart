import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';

/// The shared client retries a request automatically only when a repeat is safe:
/// a GET, or a request that carries an idempotency key.
Dio createDio(
  String baseUrl, {
  Duration timeout = const Duration(seconds: 10),
  List<Duration> retryDelays = const [
    Duration(seconds: 1),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ],
}) {
  final dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: timeout,
    receiveTimeout: timeout,
  ));
  final defaultEvaluator = DefaultRetryEvaluator(defaultRetryableStatuses);
  dio.interceptors.add(RetryInterceptor(
    dio: dio,
    retryDelays: retryDelays,
    retryEvaluator: (error, attempt) async {
      final request = error.requestOptions;
      final safeToRepeat = request.method == 'GET' ||
          request.headers.containsKey('Idempotency-Key');
      return safeToRepeat && await defaultEvaluator.evaluate(error, attempt);
    },
  ));
  return dio;
}
