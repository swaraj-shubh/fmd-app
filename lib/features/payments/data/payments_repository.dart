// Payments. The backend has NO payments yet (docs/07-roadmap.md); these are the proposed endpoints
// (docs/apis-payments.md), answered only by the demo backend, which works the way Razorpay's Standard Checkout does:
// the server makes the order and decides the amount, the person pays, and the server verifies the gateway's signature
// before anything is treated as paid.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/json.dart';
import '../../../core/state.dart';

class Refund {
  Refund.fromJson(J j)
    : id = j['id'] as String,
      amount = (j['amount'] as num).toInt(),
      percent = (j['percent'] as num?)?.toInt() ?? 100,
      status = j['status'] as String,
      reason = j['reason'] as String? ?? '',
      eta = j['eta'] as String? ?? '',
      createdAt = DateTime.parse(j['created_at'] as String);
  final String id, status, reason, eta;
  final int amount, percent;
  final DateTime createdAt;
}

class EmiInstalment {
  EmiInstalment.fromJson(J j)
    : no = (j['no'] as num).toInt(),
      due = j['due'] as String,
      amount = (j['amount'] as num).toInt();
  final int no, amount;
  final String due;
}

/// A SaveIN no-cost EMI: the plan and the schedule of monthly instalments.
class EmiLoan {
  EmiLoan.fromJson(J j)
    : provider = j['provider'] as String? ?? 'SaveIN',
      loanRef = j['loan_ref'] as String,
      months = (j['months'] as num).toInt(),
      perMonth = (j['per_month'] as num).toInt(),
      card = j['card'] as String? ?? '',
      schedule = objs(j['schedule']).map(EmiInstalment.fromJson).toList();
  final String provider, loanRef, card;
  final int months, perMonth;
  final List<EmiInstalment> schedule;
}

class EmiPlan {
  EmiPlan.fromJson(J j)
    : months = (j['months'] as num).toInt(),
      perMonth = (j['per_month'] as num).toInt(),
      total = (j['total'] as num).toInt();
  final int months, perMonth, total;
}

class PayLine {
  PayLine(this.label, this.amount);
  final String label;
  final num amount;
}

/// One thing to pay for: an appointment's fee, a treatment bill or a membership. The server owns the amount.
class PayOrder {
  PayOrder.fromJson(J j)
    : orderId = j['order_id'] as String,
      kind = j['kind'] as String,
      refId = j['ref_id'] as String,
      description = j['description'] as String,
      amount = j['amount'] as num,
      breakdown = objs(j['breakdown']).map((l) => PayLine(l['label'] as String, l['amount'] as num)).toList(),
      status = j['status'] as String,
      paymentId = j['payment_id'] as String?,
      receiptNo = j['receipt_no'] as String?,
      method = j['method'] as String?,
      methodLabel = j['method_label'] as String?,
      createdAt = DateTime.parse(j['created_at'] as String),
      paidAt = j['paid_at'] == null ? null : DateTime.parse(j['paid_at'] as String),
      refunds = objs(j['refunds']).map(Refund.fromJson).toList(),
      emi = j['emi'] == null ? null : EmiLoan.fromJson(j['emi'] as J),
      meta = (j['meta'] as Map?)?.cast<String, dynamic>() ?? const {},
      billedName = ((j['billed_to'] as Map?)?['name']) as String? ?? '',
      billedPhone = ((j['billed_to'] as Map?)?['phone']) as String? ?? '',
      emiMin = ((j['emi_offer'] as Map)['min_amount'] as num).toInt(),
      emiEligible = (j['emi_offer'] as Map)['eligible'] as bool,
      emiPlans = objs((j['emi_offer'] as Map)['plans']).map(EmiPlan.fromJson).toList();
  final String orderId, kind, refId, description, status, billedName, billedPhone;
  final String? paymentId, receiptNo, method, methodLabel;
  final num amount; // rupees, with paise when a bill has GST
  final int emiMin;
  final List<PayLine> breakdown;
  final DateTime createdAt;
  final DateTime? paidAt;
  final List<Refund> refunds;
  final EmiLoan? emi;
  final Map<String, dynamic> meta;
  final bool emiEligible;
  final List<EmiPlan> emiPlans;

  bool get paid => const ['paid', 'refunded', 'partially_refunded'].contains(status);
  int get refunded => refunds.fold(0, (s, r) => s + r.amount);
  String get title => switch (kind) {
    'consultation' => 'Consultation fee',
    'treatment' => 'Treatment bill',
    _ => 'Membership',
  };
}

/// A row of the payments list.
class PaymentRow {
  PaymentRow.fromJson(J j)
    : orderId = j['order_id'] as String,
      receiptNo = j['receipt_no'] as String?,
      kind = j['kind'] as String,
      description = j['description'] as String,
      amount = j['amount'] as num,
      status = j['status'] as String,
      methodLabel = j['method_label'] as String?,
      paidAt = j['paid_at'] == null ? null : DateTime.parse(j['paid_at'] as String),
      refunded = j['refunded'] as num;
  final String orderId, kind, description, status;
  final String? receiptNo, methodLabel;
  final num amount, refunded;
  final DateTime? paidAt;
}

/// The gateway's answer to a payment try, or to its next step.
class PayStep {
  PayStep.fromJson(J j)
    : status = j['status'] as String,
      attemptId = j['attempt_id'] as String?,
      action = j['action'] as String?,
      label = (j['label'] ?? j['method_label']) as String?,
      errorCode = (j['error'] as Map?)?['code'] as String?,
      errorText = (j['error'] as Map?)?['description'] as String?,
      errorReason = (j['error'] as Map?)?['reason'] as String?,
      orderId = j['razorpay_order_id'] as String?,
      paymentId = j['razorpay_payment_id'] as String?,
      signature = j['razorpay_signature'] as String?,
      emi = j['emi'] == null ? null : EmiLoan.fromJson(j['emi'] as J);
  final String status; // requires_action | authorized | failed
  final String? attemptId, action, label, errorCode, errorText, errorReason, orderId, paymentId, signature;
  final EmiLoan? emi;
  bool get failed => status == 'failed';
  bool get authorized => status == 'authorized';
}

final orderProvider = FutureProvider.autoDispose.family<PayOrder, String>(
  (ref, id) async => PayOrder.fromJson(await ref.read(apiProvider).get<J>('/me/payments/orders/$id')),
);

final paymentsProvider = FutureProvider.autoDispose<List<PaymentRow>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.value?.id));
  final list = await ref.read(apiProvider).get<List<dynamic>>('/me/payments');
  return list.cast<J>().map(PaymentRow.fromJson).toList();
});

/// A paid (or refunded) payment with everything a receipt shows.
final receiptProvider = FutureProvider.autoDispose.family<PayOrder, String>(
  (ref, id) async => PayOrder.fromJson(await ref.read(apiProvider).get<J>('/me/payments/$id')),
);

final paymentsRepoProvider = Provider((ref) => PaymentsRepository(ref));

class PaymentsRepository {
  PaymentsRepository(this._ref);
  final Ref _ref;

  /// Step 1 of Razorpay's flow: ask the server for an order. The server decides the amount.
  Future<PayOrder> createOrder(String kind, String refId) async =>
      PayOrder.fromJson(await _ref.read(apiProvider).post<J>('/me/payments/orders', {'kind': kind, 'ref_id': refId}));

  /// Step 2: pay. [body] holds the method and its details (card, UPI id, bank, wallet or an EMI plan).
  Future<PayStep> pay(String orderId, Map<String, Object?> body) async =>
      PayStep.fromJson(await _ref.read(apiProvider).post<J>('/me/payments/orders/$orderId/pay', body));

  /// The extra step a method asks for: an OTP, or approving on the bank or UPI page.
  Future<PayStep> complete(String attemptId, {String? otp, bool? approve}) async => PayStep.fromJson(
    await _ref.read(apiProvider).post<J>('/me/payments/attempts/$attemptId/complete', {'otp': otp, 'approve': approve}),
  );

  /// Step 3: the server checks the gateway's signature; only then is the order paid.
  Future<PayOrder> verify(PayStep s) async {
    final o = PayOrder.fromJson(
      await _ref.read(apiProvider).post<J>('/me/payments/verify', {
        'razorpay_order_id': s.orderId,
        'razorpay_payment_id': s.paymentId,
        'razorpay_signature': s.signature,
      }),
    );
    _ref.invalidate(paymentsProvider);
    return o;
  }
}
