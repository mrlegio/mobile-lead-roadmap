import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';

/// Shared client, added to the app long before the payment feature.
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
  dio.interceptors.add(
    RetryInterceptor(dio: dio, retryDelays: retryDelays), // flaky mobile networks
  );
  return dio;
}
