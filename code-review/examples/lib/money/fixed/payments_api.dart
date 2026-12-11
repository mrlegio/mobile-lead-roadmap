import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../payment_models.dart';

part 'payments_api.g.dart';

@RestApi()
abstract class PaymentsApi {
  factory PaymentsApi(Dio dio) = _PaymentsApi;

  @POST('/payments')
  Future<PaymentResponse> createPayment(
    @Header('Idempotency-Key') String idempotencyKey,
    @Body() CreatePaymentRequest request,
  );
}
