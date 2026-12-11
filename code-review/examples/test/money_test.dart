import 'dart:convert';
import 'dart:io';

import 'package:code_review_examples/money/dio_client.dart' as buggy_client;
import 'package:code_review_examples/money/fixed/dio_client.dart' as fixed_client;
import 'package:code_review_examples/money/fixed/payment_cubit.dart' as fixed;
import 'package:code_review_examples/money/fixed/payments_api.dart' as fixed_api;
import 'package:code_review_examples/money/payment_cubit.dart' as buggy;
import 'package:code_review_examples/money/payments_api.dart' as buggy_api;
import 'package:bloc/bloc.dart';
import 'package:code_review_examples/money/payment_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

/// The code from "Check yourself", question 1: a key, but created inside pay().
class Question1Cubit extends Cubit<buggy.PaymentState> {
  Question1Cubit(this._api) : super(const buggy.PaymentIdle());
  final fixed_api.PaymentsApi _api;

  Future<void> pay(int amountCents) async {
    if (state is buggy.PaymentInProgress) return;
    emit(const buggy.PaymentInProgress());
    final key = const Uuid().v4();
    try {
      await _api.createPayment(key, CreatePaymentRequest(amountCents: amountCents));
      emit(const buggy.PaymentSuccess());
    } on DioException {
      emit(const buggy.PaymentFailure('Payment failed. Try again.'));
    }
  }
}

/// A fake payment server. It charges the card for every new request
/// (or for every new idempotency key). The first response is slow.
class FakePaymentServer {
  late final HttpServer _server;
  final charges = <String>[];
  final _results = <String, String>{};
  var requests = 0;
  Duration firstResponseDelay = const Duration(milliseconds: 600);
  bool everyResponseSlow = false;
  int statusCode = 200;
  String responseBody = jsonEncode({'id': 'p1', 'status': 'succeeded'});

  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind('127.0.0.1', 0);
    _server.listen((request) async {
      final body = await utf8.decodeStream(request);
      final key = request.headers.value('Idempotency-Key');
      final isFirst = ++requests == 1;
      if (key == null || !_results.containsKey(key)) {
        charges.add(body);
        if (key != null) _results[key] = responseBody;
      }
      if (isFirst || everyResponseSlow) await Future<void>.delayed(firstResponseDelay);
      request.response.statusCode = statusCode;
      request.response.headers.contentType = ContentType.json;
      request.response.write(responseBody);
      await request.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

const timeout = Duration(milliseconds: 300);
const retryDelays = [Duration(milliseconds: 50)];

void main() {
  late FakePaymentServer server;
  setUp(() async {
    server = FakePaymentServer();
    await server.start();
  });
  tearDown(() => server.stop());

  test('the PR code: one tap, slow response -> charged twice, app says success', () async {
    final dio = buggy_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = buggy.PaymentCubit(buggy_api.PaymentsApi(dio));
    await cubit.pay(5000);
    expect(server.charges.length, 2);
    expect(cubit.state, isA<buggy.PaymentSuccess>());
  });

  test('the PR code: unexpected response body -> stuck in progress', () async {
    server.firstResponseDelay = Duration.zero;
    server.responseBody = jsonEncode({'id': 'p1'}); // no "status"
    final dio = buggy_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = buggy.PaymentCubit(buggy_api.PaymentsApi(dio));
    await expectLater(cubit.pay(5000), throwsA(isA<TypeError>()));
    expect(cubit.state, isA<buggy.PaymentInProgress>()); // the button stays disabled
  });

  test('fixed: one key per payment -> charged once', () async {
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final payment = fixed.PendingPayment.create(orderId: 'order-1', amountCents: 5000);
    final cubit = fixed.PaymentCubit(fixed_api.PaymentsApi(dio), payment);
    await cubit.pay();
    expect(server.charges.length, 1);
    expect(cubit.state, isA<fixed.PaymentSuccess>());
  });

  test('fixed client: a POST without a key is not retried automatically', () async {
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = buggy.PaymentCubit(buggy_api.PaymentsApi(dio));
    await cubit.pay(5000);
    expect(server.requests, 1);
    expect(server.charges.length, 1);
  });

  test('fixed: unexpected response body -> result unknown, not stuck', () async {
    server.firstResponseDelay = Duration.zero;
    server.responseBody = jsonEncode({'id': 'p1'});
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = fixed.PaymentCubit(
      fixed_api.PaymentsApi(dio),
      fixed.PendingPayment.create(orderId: 'order-1', amountCents: 5000),
    );
    await cubit.pay();
    expect(cubit.state, isA<fixed.PaymentResultUnknown>());
  });

  test('question 1: key inside pay(), timeout, then Try again -> charged twice', () async {
    server.everyResponseSlow = true;
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = Question1Cubit(fixed_api.PaymentsApi(dio));
    await cubit.pay(5000); // every attempt times out, same key: one charge
    expect(cubit.state, isA<buggy.PaymentFailure>());
    await cubit.pay(5000); // "Try again": a new key
    expect(server.charges.length, 2);
  });

  test('fixed: 5xx -> result unknown, charged once', () async {
    server.firstResponseDelay = Duration.zero;
    server.statusCode = 500;
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = fixed.PaymentCubit(
      fixed_api.PaymentsApi(dio),
      fixed.PendingPayment.create(orderId: 'order-1', amountCents: 5000),
    );
    await cubit.pay();
    expect(cubit.state, isA<fixed.PaymentResultUnknown>());
    expect(server.charges.length, 1);
  });

  test('fixed: a 429 is not a decline -> result unknown', () async {
    server.firstResponseDelay = Duration.zero;
    server.statusCode = 429;
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = fixed.PaymentCubit(
      fixed_api.PaymentsApi(dio),
      fixed.PendingPayment.create(orderId: 'order-1', amountCents: 5000),
    );
    await cubit.pay();
    expect(cubit.state, isA<fixed.PaymentResultUnknown>());
  });

  test('fixed: 402 decline -> declined, and pay() does nothing after it', () async {
    server.firstResponseDelay = Duration.zero;
    server.statusCode = 402;
    final dio = fixed_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = fixed.PaymentCubit(
      fixed_api.PaymentsApi(dio),
      fixed.PendingPayment.create(orderId: 'order-1', amountCents: 5000),
    );
    await cubit.pay();
    expect(cubit.state, isA<fixed.PaymentDeclined>());
    await cubit.pay();
    expect(server.requests, 1);
  });

  test('the PR code: 200 with status "requires_action" -> shows success', () async {
    server.firstResponseDelay = Duration.zero;
    server.responseBody = jsonEncode({'id': 'p1', 'status': 'requires_action'});
    final dio = buggy_client.createDio(server.url, timeout: timeout, retryDelays: retryDelays);
    final cubit = buggy.PaymentCubit(buggy_api.PaymentsApi(dio));
    await cubit.pay(5000);
    expect(cubit.state, isA<buggy.PaymentSuccess>());
  });
}
