import 'package:bloc/bloc.dart';
import 'package:dio/dio.dart';

import 'payment_models.dart';
import 'payments_api.dart';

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

class PaymentFailure extends PaymentState {
  const PaymentFailure(this.message);
  final String message;
}

class PaymentCubit extends Cubit<PaymentState> {
  PaymentCubit(this._api) : super(const PaymentIdle());

  final PaymentsApi _api;

  Future<void> pay(int amountCents) async {
    if (state is PaymentInProgress) return;
    emit(const PaymentInProgress());
    try {
      await _api.createPayment(CreatePaymentRequest(amountCents: amountCents));
      emit(const PaymentSuccess());
    } on DioException {
      emit(const PaymentFailure('Payment failed. Try again.'));
    }
  }
}
