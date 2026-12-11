class CreatePaymentRequest {
  const CreatePaymentRequest({required this.amountCents});

  final int amountCents;

  Map<String, dynamic> toJson() => {'amount': amountCents};
}

class PaymentResponse {
  const PaymentResponse({required this.id, required this.status});

  factory PaymentResponse.fromJson(Map<String, dynamic> json) =>
      PaymentResponse(id: json['id'] as String, status: json['status'] as String);

  final String id;
  final String status;
}
