---
title: Money charged twice
problem: A user taps Pay once on a slow network and pays twice.
levels: [junior, middle, senior, tech-lead, head-of-mobile]
platform: flutter
topics: [payments, networking, retries, idempotency]
status: draft
---

# Money charged twice

> **The problem.** A user taps **Pay $50** once, on a slow mobile network. The spinner turns for a while, then the app shows "Payment successful". The next day the user sees two charges of $50 on the card and writes to support.

## 1. The pull request

A teammate (or an AI assistant) opens a PR: *"Add bill payment"*. The project uses [Retrofit](https://pub.dev/packages/retrofit) on top of [Dio](https://pub.dev/packages/dio), and a Cubit for state. The Pay button calls `cubit.pay(5000)` and is disabled while the state is `PaymentInProgress`.

The diff:

```dart
// payments_api.dart
@RestApi()
abstract class PaymentsApi {
  factory PaymentsApi(Dio dio) = _PaymentsApi;

  @POST('/payments')
  Future<PaymentResponse> createPayment(@Body() CreatePaymentRequest request);
}

// payment_cubit.dart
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
```

The `Dio` instance is not in the diff. It comes from the shared network module, which someone wrote a year ago:

```dart
// core/network/dio_client.dart (not changed in this PR)
final dio = Dio(BaseOptions(
  baseUrl: baseUrl,
  connectTimeout: const Duration(seconds: 10),
  receiveTimeout: const Duration(seconds: 10),
));
dio.interceptors.add(RetryInterceptor(dio: dio)); // flaky mobile networks
```

`RetryInterceptor` comes from the [`dio_smart_retry`](https://pub.dev/packages/dio_smart_retry) package. The full code and the tests are in [examples](examples/).

**Your turn.** Review this as a pull request. Write down every problem you see. Then open your level, and the level above it. You don't need to read all levels.

## 2. The review, level by level

<details>
<summary><b>Junior:</b> "What if the error is not a DioException?"</summary>

A good Junior reads the diff line by line and follows every path through `pay()`.

- **Only `DioException` is caught.** If the server returns JSON in an unexpected shape, `PaymentResponse.fromJson` throws a `TypeError`. Retrofit's generated code rethrows it as it is. The state stays `PaymentInProgress` forever: the spinner turns, and the Pay button stays disabled.
- **The answer is not checked.** `PaymentResponse` has a `status`, but the Cubit ignores it. A `200` with `"status": "requires_action"` (for example, 3-D Secure) still shows "Payment successful".
- **Fix:** handle every error, not only `DioException`, so the screen never gets stuck, and show success only for a successful status.

This is a real finding. But what should the screen show after an error? That is the next level's question.

</details>

<details>
<summary><b>Middle:</b> "A timeout is not a failure"</summary>

A Middle developer thinks about what the user sees on a bad network.

- **After a timeout, the user sees "Payment failed. Try again."** But the request may have reached the server and charged the card. Only the response is slow or lost. When the app stops waiting, the server does not undo anything. The user taps **Try again** and pays twice.
- **The same is true for a lost connection, a 5xx error, and a `200` the app cannot read (the Junior's case).** The card may already be charged. The result is unknown, not failed.
- **Fix:** a separate state for "result unknown". Show "We're checking your payment", not "Try again".

This fixes the manual retry. But the user from our story tapped **once** and saw "Payment successful". Something else charged the card twice.

</details>

<details>
<summary><b>Senior:</b> "The bug is not in the diff"</summary>

A Senior asks: *what happens to this request under the API call?* And opens `dio_client.dart`.

**1. The shared client retries POST requests.** The default rule of `RetryInterceptor` retries after timeouts, connection errors, and some status codes (408, 429, 500, 502, 503, 504, and a few more). It does not look at the HTTP method. By default it makes up to 3 retries, so one tap can mean up to 4 charges, and the spinner can turn for almost a minute. One slow response is enough:

```mermaid
sequenceDiagram
    participant C as Cubit
    participant D as Dio + RetryInterceptor
    participant S as Payment server
    C->>D: createPayment(5000)
    D->>S: POST /payments {amount: 5000}
    S->>S: Charge the card
    Note over D,S: The response is slow
    D->>D: Timeout after 10 s
    D->>S: Automatic retry: POST /payments {amount: 5000}
    S->>S: Charge the card again
    S-->>D: 200 OK
    D-->>C: Success
```

The app shows "Payment successful", and the user is charged twice. We checked this with `dio_smart_retry` 7.0.1 and a fake server: two charges from one call (see [examples](examples/)).

**2. The fix: an idempotency key.** The app creates one unique key per payment (for example, a v4 UUID from the [`uuid`](https://pub.dev/packages/uuid) package) and sends it with every attempt in an `Idempotency-Key` header. The server stores the key with the result. When the same key comes again, the server returns the saved result and does not charge again. A retry must send the same data: same key, same amount, same order. With Retrofit, the key is a header parameter:

```dart
@POST('/payments')
Future<PaymentResponse> createPayment(
  @Header('Idempotency-Key') String idempotencyKey,
  @Body() CreatePaymentRequest request,
);
```

`RetryInterceptor` re-sends the same request with the same headers, so the key survives automatic retries.

```mermaid
sequenceDiagram
    participant A as App
    participant S as Payment server
    A->>S: POST /payments, Idempotency-Key: k1
    S->>S: Charge the card, save result for k1
    Note over A,S: The response is slow or lost
    A->>S: Retry: POST /payments, Idempotency-Key: k1
    S-->>A: Saved result for k1 (no new charge)
```

What if the first request is still running when the retry arrives? There is no saved result yet, so the server may answer `409 Conflict`. Here it means "wait", not "failed". The payment code (not the interceptor: `409` is not in its default list) should wait a little and retry with the same key, or check the status.

This is a common pattern, not a trick. For example, [Stripe's API](https://docs.stripe.com/api/idempotent_requests) (v1) works this way, and there is an [IETF draft](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/) that standardizes the header (still a draft, not an RFC).

**3. Where you create the key matters.** This is where good-looking fixes fail:

- **Inside `pay()`:** automatic retries are safe now, but every tap on **Try again** creates a new key, and the server sees a new payment.
- **In a Cubit that lives only as long as the screen:** the user leaves, comes back, and gets a new key for the same order.
- **Right:** create the key before the Pay button can be tapped, for example when checkout opens for this order. Store it with the order, outside the screen. `pay()` only reads it.

When do you need a new key? Only after the server confirms a final failure, for example "card declined". The next try is then a new payment. With the old key, the server may just return the old "declined" again. But "final" must be an explicit decline agreed with the backend, not just any 4xx. A `429` or an expired-token `401` can come back on the second attempt, after the first one already charged the card.

**4. The app can die in the middle.** The user taps Pay, the phone loses network, the OS kills the app. On the next start, the app does not know the result. Before you send the request, save the key, the amount, the order, and a "pending" status on the device. On start, ask the server what happened to that payment. Don't start a new one.

- **The server has no record, and the key is still valid:** send again with the same key.
- **The key may have expired:** do not send again. Servers do not keep keys forever (Stripe can remove them after 24 hours), and an old key then looks like a new payment. Let the backend or support check it.

**5. Fix the shared client too.** Let it retry automatically only when a repeat is safe: a `GET`, or a request with an idempotency key.

```dart
retryEvaluator: (error, attempt) async {
  final request = error.requestOptions;
  final safeToRepeat = request.method == 'GET' ||
      request.headers.containsKey('Idempotency-Key');
  return safeToRepeat && await defaultEvaluator.evaluate(error, attempt);
},
```

Here `defaultEvaluator` is `DefaultRetryEvaluator(defaultRetryableStatuses)` from the same package, so the old rules still apply to safe requests.

**What changed between Middle and Senior:** Middle looked at the diff and at the user. Senior looked under the diff: who sends this request, and how many times.

</details>

<details>
<summary><b>Tech Lead:</b> "Fixing this PR is not enough"</summary>

A Tech Lead asks: *how many other places in our apps send money, and who will write the next one?* Often the answer is "an AI assistant, next week". So the goal is to make the wrong code hard to write, not only to fix this PR.

- **Review the defaults, not only the diff.** Nobody changed `dio_client.dart`, so nobody reviewed it again. A retry interceptor in a shared client affects every POST in the app. Changing it affects every feature too, so roll the change out carefully and check other POST calls.
- **One client for money-moving calls.** All payment and transfer requests go through one API client. Its method takes a saved `PendingPayment` object that already has its key, not a raw string. Then it is hard to forget the key or create it in the wrong place.
- **A test for the bad network.** A fake server that charges the card, then delays the response past the timeout. The test passes only if the card is charged once. The [examples](examples/) have one.
- **A contract with the backend.** A client key is useless if the server ignores it. Agree with the backend team: which endpoints accept the key, how long the server keeps it, and what happens when the same key comes with a different amount. Also agree which errors are final, what the server returns while a payment is still running, and how the app looks up a payment by its key. The header alone does not give you that lookup.
- **Old app versions.** After the release, many users still have the old app, which sends no key. If the backend starts to require the key on day one, these users cannot pay. Watch the share of requests without a key, and make the key required only when it is low enough, or force an update.
- **A review rule and an AI rule.** Add the rule below to your review checklist and to your AI tools. Then the AI writes the right code first, and the reviewer checks one clear rule instead of guessing.

</details>

<details>
<summary><b>Head of Mobile:</b> "Is this a bug or a system problem?"</summary>

A Head of Mobile looks at the whole picture: all apps, all teams, the business.

- **Measure it.** How many duplicate charges and refunds do we have per month? How many support tickets? Without a number, this fix competes with features and loses.
- **Explain it to the business in its language.** Refunds, support cost, lost trust, and in fintech, possibly questions from the regulator. Compare that with the cost of the fix.
- **Help the users who already paid twice.** Find the duplicate charges and refund them. Don't wait for each user to write to support.
- **Make it a standard, not a hero fix.** iOS, Android, Flutter, and web must follow the same payment contract. Put it in the shared engineering standards and in the shared AI rules for all teams.
- **Learn from the incident without blame.** The question is not "who wrote this code" (it may be an AI). The question is "why did our process let it reach production": a shared default nobody checked, no test for a bad network, no contract with the backend.

</details>

## 3. Check yourself

<details>
<summary><b>Question 1.</b> A teammate adds a key. Is this code correct?</summary>

```dart
Future<void> pay(int amountCents) async {
  if (state is PaymentInProgress) return;
  emit(const PaymentInProgress());
  final key = const Uuid().v4();
  try {
    await _api.createPayment(key, CreatePaymentRequest(amountCents: amountCents));
    emit(const PaymentSuccess());
  } on DioException {
    emit(const PaymentFailure('Payment failed. Try again.'));
  }
}
```

**Answer.** Only partly. Automatic retries are safe now, because the interceptor re-sends the same headers. But every call to `pay()` creates a new key, so **Try again** after a timeout is a new payment (our test: two charges). The screen still says "failed" when the result is unknown, and it still catches only `DioException`. Create the key once per payment, before Pay can be tapped, and show "We're checking your payment" after a timeout.

</details>

<details>
<summary><b>Question 2.</b> All automatic retries timed out. What should the user see?</summary>

**Answer.** Not "Payment failed. Try again." The money may already be gone. Show that the payment is being checked, keep the payment in a "pending" state, and ask the server for its status. While the result is unknown, every retry uses the same key. Offer "Try again" only when the server confirms a final failure, for example "card declined". That is a new payment, so it gets a new key.

</details>

<details>
<summary><b>Question 3 (Tech Lead and up).</b> You have four mobile apps and three teams. How do you make sure this never happens again in any of them?</summary>

**A strong answer covers:** a shared client that retries only safe requests; one client or package for money-moving calls that requires a key; a bad-network test in CI; a written contract with the backend; a plan for old app versions; the rule in the review checklist and in the shared AI rules; and a metric (duplicate charges per month) so you know it worked.

</details>

## 4. Take the rule into your AI tools

Copy this into your project rules (for example `CLAUDE.md`, `AGENTS.md`, or your editor's AI rules file):

```markdown
## Money-moving requests (payments, transfers, top-ups)
- Never send or retry a request that moves money without an idempotency key.
- Before adding a POST, check the shared HTTP client: automatic retries are allowed
  only for GET requests or requests with an idempotency key.
- Create the key once, when the payment is created and before the Pay button can be tapped.
  Never create it inside the method that sends the request, in `onPressed`, or in `build`.
- Before sending, save the key, amount, order, and a "pending" status on disk, outside the screen.
- Show success only for a successful status in the response, not for any 200.
- Timeout, lost connection, 5xx, 409 "in progress", and any unexpected error mean
  "result unknown", not "failed". Check the status, or retry with the same key and the same body.
- Use a new key only after an explicit decline agreed with the backend (for example, card declined).
  Any other 4xx is "result unknown", not a decline.
- After an app restart, check pending payments first. Never resend a key that may have expired.
- Disable the pay button while a payment is in progress or its result is unknown.
```

## 5. In an interview

This problem often hides inside a bigger question: *"Design the checkout flow for a mobile app"* or *"What happens if the user taps Pay and the network drops?"*

- **Junior answer:** handle errors, disable the button, show a spinner.
- **Middle answer:** a timeout is not a failure; show "checking", not "try again".
- **Senior answer:** look at what retries the request (interceptors, libraries), an idempotency key created once per payment, a pending state that survives an app restart, a status check instead of a blind retry.
- **Tech Lead / Head of Mobile answer:** the Senior answer, plus how the team and the backend make this the default everywhere and how you know it works (tests, contract, metric), including users on old app versions.

## How we checked
These scenarios run as tests in [examples](examples/) (Flutter 3.47.9, `dio` 5.11.1, `dio_smart_retry` 7.0.1, `retrofit` 4.10.0):

- The PR code: one call with a slow response charges twice and shows success; an unexpected response body leaves the state stuck in progress; a `200` with `"requires_action"` shows success.
- Question 1: a key created inside `pay()`, then **Try again** after timeouts, charges twice.
- The fix: one key per payment charges once; a `5xx` and a `429` give "result unknown", not a decline; only a `402` is a decline, and after it `pay()` sends nothing; an unexpected body gives "result unknown"; the fixed client does not retry a POST without a key.

Not covered by tests: the app restart with a pending payment, and expired keys. These depend on your backend.

## Sources
- pub.dev: [`dio_smart_retry`](https://pub.dev/packages/dio_smart_retry): `RetryInterceptor`, `retryEvaluator`, `DefaultRetryEvaluator`.
- pub.dev: [`retrofit`](https://pub.dev/packages/retrofit), [`dio`](https://pub.dev/packages/dio), [`uuid`](https://pub.dev/packages/uuid).
- Stripe: [Idempotent requests](https://docs.stripe.com/api/idempotent_requests), an example of a real payment API that uses idempotency keys. See also [Advanced error handling](https://docs.stripe.com/error-low-level): what to do after a lost connection, a 409, or a 500.
- IETF: [The Idempotency-Key HTTP Header Field](https://datatracker.ietf.org/doc/draft-ietf-httpapi-idempotency-key-header/) (Internet-Draft).
