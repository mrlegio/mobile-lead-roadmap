import 'package:bloc/bloc.dart';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../payment_models.dart';
import 'payments_api.dart';

/// Created when checkout opens for this order, before Pay can be tapped.
/// In a real app it is also saved on disk with a "pending" status,
/// and restored from disk with the same key after an app restart.
class PendingPayment {
  const PendingPayment({
    required this.orderId,
    required this.amountCents,
    required this.idempotencyKey,
  });

  /// A new payment gets a new key. Restoring a saved one uses the constructor.
  factory PendingPayment.create({required String orderId, required int amountCents}) =>
      PendingPayment(
        orderId: orderId,
        amountCents: amountCents,
        idempotencyKey: const Uuid().v4(),
      );

  final String orderId;
  final int amountCents;
  final String idempotencyKey;
}

sealed class PaymentState {
  const PaymentState();
}

class PaymentIdle extends PaymentState {
  const PaymentIdle();
}

class PaymentInProgress extends PaymentState {
  const PaymentInProgress();
}

class PaymentSuccess extends PaymentState {
  const PaymentSuccess();
}

/// Only an explicit decline from the backend contract (here: 402).
/// The next try is a new payment: a new PendingPayment and a new key.
class PaymentDeclined extends PaymentState {
  const PaymentDeclined();
}

/// Timeout, lost connection, 5xx, 409, any other 4xx, a status we don't expect,
/// or an answer we can't read. The money may be gone:
/// check the status with the same key, never show "Try again".
class PaymentResultUnknown extends PaymentState {
  const PaymentResultUnknown();
}

class PaymentCubit extends Cubit<PaymentState> {
  PaymentCubit(this._api, this._payment) : super(const PaymentIdle());

  final PaymentsApi _api;
  final PendingPayment _payment;

  Future<void> pay() async {
    // Unknown: check the status instead (not shown here).
    // Declined: start a new PendingPayment with a new key.
    if (state is! PaymentIdle) return;
    emit(const PaymentInProgress());
    try {
      final response = await _api.createPayment(
        _payment.idempotencyKey,
        CreatePaymentRequest(amountCents: _payment.amountCents),
      );
      emit(response.status == 'succeeded'
          ? const PaymentSuccess()
          : const PaymentResultUnknown());
    } on DioException catch (e) {
      final declined = e.response?.statusCode == 402;
      emit(declined ? const PaymentDeclined() : const PaymentResultUnknown());
    } catch (_) {
      emit(const PaymentResultUnknown());
    }
  }
}
