part of 'demo_backend.dart';

// Payments (no backend yet, docs/apis-payments.md): a demo of how Razorpay's Standard Checkout works, so the app is
// built the way the real one will be. The flow follows Razorpay's docs:
//   1. the SERVER creates an order (POST /me/payments/orders), the amount is decided here and never by the app;
//   2. the app opens checkout and the person pays; the gateway returns order id, payment id and a signature;
//   3. the SERVER verifies the signature (HMAC-SHA256 of "order|payment" with the secret key) before it believes it
//      (POST /me/payments/verify); only then is the order paid and its effect applied (visit confirmed, bill settled,
//      plan active). A webhook stand-in captures a payment whose verify call never arrived.
// Test values (shown in the checkout): card 4111 1111 1111 1111 (4000 0000 0000 0002 is declined, 4000 0000 0009 995
// has no funds), OTP 123456, UPI success@razorpay (failure@razorpay fails), netbanking and wallet pages with Success
// and Failure. SaveIN no-cost EMI: any PAN (ending Z is not eligible), a card, OTP 123456.
// Nothing here moves money and no real card data is kept: only a brand and the last four digits.

const _rzpKey = 'rzp_test_FMDdemo01';
const _rzpSecret = 'demo_secret_not_for_real_use';
const _emiMin = 3000;
const _emiMonths = [3, 6, 9, 12];
const _banks = {
  'HDFC': 'HDFC Bank',
  'ICIC': 'ICICI Bank',
  'SBIN': 'State Bank of India',
  'UTIB': 'Axis Bank',
  'KKBK': 'Kotak Mahindra Bank',
  'YESB': 'Yes Bank',
  'IDFB': 'IDFC First Bank',
};
const _wallets = {'paytm': 'Paytm', 'phonepe': 'PhonePe', 'amazonpay': 'Amazon Pay', 'mobikwik': 'MobiKwik'};

/// What a dentist's bill can hold, by the visit it follows (a demo stand-in for the dentist's own estimate).
const _billItems = {
  'consultation': [
    ('Root canal treatment (single sitting)', 8500),
    ('Ceramic crown (per tooth)', 9500),
    ('Wisdom tooth surgical removal', 6000),
    ('Teeth whitening (in-clinic)', 6500),
  ],
  'cleaning': [('Scaling and polishing', 1500), ('Fluoride application', 600)],
  'followup': [('Composite filling (one surface)', 1800)],
  'treatment': [('Dental implant with abutment (single)', 36000)],
};

extension DemoPayments on DemoBackend {
  List<dynamic> get _orderList => (_s['pay_orders'] ??= <dynamic>[]) as List<dynamic>;
  List<J> get _orders => objs(_orderList);

  String _sign(String order, String payment) =>
      Hmac(sha256, utf8.encode(_rzpSecret)).convert(utf8.encode('$order|$payment')).toString();

  bool _luhn(String n) {
    var sum = 0, alt = false;
    for (var i = n.length - 1; i >= 0; i--) {
      var d = int.parse(n[i]);
      if (alt) {
        d *= 2;
        if (d > 9) d -= 9;
      }
      sum += d;
      alt = !alt;
    }
    return sum % 10 == 0;
  }

  // ───────────────────────────── appointments: fee, policy, view ─────────────────────────────

  int _apptFee(J a) {
    final v = _venues(a['public_id'] as String).where((v) => v['id'] == a['clinic_id']).firstOrNull;
    return (v?['fee'] as num?)?.toInt() ?? 0;
  }

  DateTime _apptStart(J a) => DateTime.parse('${a['date']}T${a['time']}:00+05:30');

  /// Free cancellation more than 24 hours ahead; half back from 4 to 24 hours; nothing inside 4 hours.
  ({int percent, String text}) _refundPolicy(J a) {
    final hours = _apptStart(a).difference(DateTime.now()).inMinutes / 60;
    if (hours > 24) return (percent: 100, text: 'Free cancellation: full refund');
    if (hours >= 4) return (percent: 50, text: 'Within 24 hours: 50% is refunded');
    return (percent: 0, text: 'Within 4 hours: no refund');
  }

  void _apptEvent(J a, String kind, [String? note]) {
    final events =
        (a['events'] ??= <dynamic>[
              {'at': a['created_at'], 'kind': 'requested'},
            ])
            as List;
    events.add({'at': _now(), 'kind': kind, 'note': ?note});
  }

  J? _orderFor(String kind, Object? refId, {bool paidOnly = true}) {
    final list = _orders.where(
      (o) =>
          o['kind'] == kind &&
          o['ref_id'] == refId &&
          (!paidOnly || const ['paid', 'refunded', 'partially_refunded'].contains(o['status'])),
    );
    return list.isEmpty ? null : list.last;
  }

  /// The appointment as the patient sees it: fee, how it is paid, bill, history, and what cancelling would refund.
  J _apptView(J a) {
    _payWebhook();
    final fee = _apptFee(a);
    final active = const ['requested', 'confirmed'].contains(a['status']);
    final order = _orderFor('consultation', a['id']);
    final mode = a['pay_mode'] == 'online' ? 'online' : 'clinic';
    final policy = _refundPolicy(a);
    final status = order != null
        ? '${order['status']}'
        : (fee == 0 ? 'free' : (mode == 'online' && a['status'] != 'cancelled' ? 'unpaid' : 'pay_at_clinic'));
    final refund = order == null ? null : objs(order['refunds']).lastOrNull;
    final bill = a['bill'] as J?;
    final billOrder = bill == null ? null : _orderFor('treatment', a['id']);
    return {
      ...a,
      'booking_ref':
          'FMD-A-${'${a['id']}'.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase().padLeft(6, '0').substring(('${a['id']}'.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').length - 6).clamp(0, 99))}',
      'fee': fee,
      'pay_mode': mode,
      'events':
          a['events'] ??
          [
            {'at': a['created_at'], 'kind': 'requested'},
          ],
      'payment': {
        'status': status,
        'amount': fee,
        'order_id': order?['order_id'],
        'payment_id': order?['payment_id'],
        'method': order?['method_label'],
        'paid_at': order?['paid_at'],
        'refund': refund,
        'can_pay': active && fee > 0 && order == null,
      },
      'bill': bill == null
          ? null
          : {
              ...bill,
              'status': billOrder == null ? 'unpaid' : billOrder['status'],
              'order_id': billOrder?['order_id'],
              'payment_id': billOrder?['payment_id'],
              'method': billOrder?['method_label'],
            },
      'policy': {
        'percent': policy.percent,
        'text': policy.text,
        'refund_amount': order == null || order['status'] != 'paid' ? 0 : (fee * policy.percent / 100).round(),
      },
      'can_edit': active,
      'can_cancel': active,
      'can_reschedule': active,
    };
  }

  /// Cancels an appointment; an online payment is refunded by the policy. Returns the refund, if any.
  J? _cancelAppointment(J a) {
    final policy = _refundPolicy(a);
    a['status'] = 'cancelled';
    _apptEvent(a, 'cancelled', 'Cancelled by you');
    final order = _orderFor('consultation', a['id']);
    if (order == null || order['status'] != 'paid') return null;
    final amount = (order['amount'] as int) * policy.percent ~/ 100;
    if (amount == 0) return null;
    final refund = <String, dynamic>{
      'id': _id('rfnd'),
      'amount': amount,
      'percent': policy.percent,
      'status': 'processed',
      'speed': 'normal',
      'reason': 'Appointment cancelled by you',
      'created_at': _now(),
      'eta': order['method'] == 'emi'
          ? 'Your SaveIN EMI is cancelled. No further instalments will be charged.'
          : 'It reaches your ${order['method_label']} in 5 to 7 working days.',
    };
    (order['refunds'] as List).add(refund);
    order['status'] = amount >= (order['amount'] as int) ? 'refunded' : 'partially_refunded';
    _notify(
      a['user_id'],
      'appointments',
      'Refund started',
      '₹$amount is on its way back to you.',
      '/payments/${order['order_id']}',
    );
    return refund;
  }

  /// Demo only: pretends the visit happened, so the dentist's bill (and paying it, even by EMI) can be tried at once.
  J _completeVisit(J a) {
    if (!const ['requested', 'confirmed'].contains(a['status'])) _conflict('Only a booked visit can be completed.');
    a['status'] = 'completed';
    _apptEvent(a, 'completed', 'Visit completed');
    final items = _billItems[a['reason']] ?? _billItems['consultation']!;
    final pick = items[(('${a['id']}'.hashCode).abs()) % items.length];
    final lines = items.length > 2 || a['reason'] != 'consultation' ? items : [pick];
    final lines2 = a['reason'] == 'consultation' ? [pick] : lines;
    final subtotal = lines2.fold<int>(0, (s, l) => s + l.$2);
    final paid = _orderFor('consultation', a['id']);
    final credit = paid != null && paid['status'] == 'paid' ? paid['amount'] as int : 0;
    a['bill'] = <String, dynamic>{
      'id': _id('bill'),
      'items': [
        for (final l in lines2) {'name': l.$1, 'amount': l.$2},
      ],
      'subtotal': subtotal,
      'credit': credit,
      'total': subtotal - credit,
      'created_at': _now(),
      'note': 'Dental treatment is exempt from GST. The estimate is valid for 30 days.',
    };
    _apptEvent(a, 'bill', 'Treatment bill ready');
    _notify(
      a['user_id'],
      'appointments',
      'Your treatment bill is ready',
      'See it and pay, or choose a no-cost EMI.',
      '/appointments/${a['id']}',
    );
    return a;
  }

  // ───────────────────────────── orders ─────────────────────────────

  J _orderRead(J o) {
    final amount = o['amount'] as num; // a clinic's bill can have paise
    final eligible = amount >= _emiMin;
    return {
      for (final k in const [
        'order_id',
        'kind',
        'ref_id',
        'description',
        'amount',
        'currency',
        'breakdown',
        'status',
        'created_at',
        'payment_id',
        'receipt_no',
        'method',
        'method_label',
        'paid_at',
        'refunds',
        'emi',
        'meta',
        'billed_to',
      ])
        k: o[k],
      'amount_paise': (amount * 100).round(),
      'key_id': _rzpKey,
      'attempts': objs(o['attempts']).length,
      'emi_offer': {
        'provider': 'SaveIN',
        'eligible': eligible,
        'min_amount': _emiMin,
        'plans': eligible
            ? [
                for (final m in _emiMonths)
                  {
                    'months': m,
                    'per_month': (amount / m).ceil(),
                    'total': (amount / m).ceil() * m,
                    'interest': 0,
                    'fee': 0,
                  },
              ]
            : <J>[],
      },
    };
  }

  J _orderForUser(String id, J me) {
    final o = _orders
        .where((o) => (o['order_id'] == id || o['payment_id'] == id) && o['user_id'] == me['id'])
        .firstOrNull;
    if (o == null) _notFound('We could not find that payment.');
    return o;
  }

  _Res _createOrder(J b, J me) {
    final kind = '${b['kind']}';
    final ref = '${b['ref_id']}';
    String description;
    List<J> breakdown;
    J meta = {};
    switch (kind) {
      case 'consultation':
        final a = _appointments.where((a) => a['id'] == ref && a['user_id'] == me['id']).firstOrNull;
        if (a == null) _notFound('Appointment not found');
        if (!const ['requested', 'confirmed'].contains(a['status'])) {
          _conflict('This appointment is not open for payment.');
        }
        if (_orderFor('consultation', ref) != null) _conflict('This appointment is already paid.');
        final fee = _apptFee(a);
        if (fee <= 0) _invalid('There is nothing to pay for this visit.');
        description = 'Consultation with ${rules.drName('${a['dentist_name']}')}';
        breakdown = [
          {'label': 'Consultation fee', 'amount': fee},
          {'label': 'FMD booking fee', 'amount': 0},
        ];
        meta = {'dentist': a['dentist_name'], 'clinic': a['clinic_name'], 'date': a['date'], 'time': a['time']};
      case 'treatment':
        final a = _appointments.where((a) => a['id'] == ref && a['user_id'] == me['id']).firstOrNull;
        final bill = a?['bill'] as J?;
        if (a == null || bill == null) _notFound('There is no bill to pay.');
        if (_orderFor('treatment', ref) != null) _conflict('This bill is already paid.');
        description = 'Treatment bill · ${rules.drName('${a['dentist_name']}')}';
        breakdown = [
          for (final i in objs(bill['items'])) {'label': i['name'], 'amount': i['amount']},
          if ((bill['credit'] as int) > 0)
            {'label': 'Consultation fee already paid', 'amount': -(bill['credit'] as int)},
        ];
        meta = {'dentist': a['dentist_name'], 'clinic': a['clinic_name'], 'date': a['date'], 'time': a['time']};
      case 'membership':
        final plan = objs(data.business['plans']).where((p) => p['id'] == ref).firstOrNull;
        if (plan == null) _invalid('Choose a plan');
        final allowed = switch (plan['id']) {
          'dentist' => me['dentist_profile'] != null,
          'student' => _kind(me) == 'student',
          'company' => _kind(me) == 'company',
          _ => false,
        };
        if (!allowed) _forbid("This plan isn't for your account.");
        final price = _price(plan);
        description = '${plan['name']} membership, 1 year';
        breakdown = [
          {'label': '${plan['name']} (1 year)', 'amount': price.base},
          {'label': 'GST (18%)', 'amount': price.gst},
        ];
      default:
        _invalid('Choose what you are paying for.');
    }
    final amount = breakdown.fold<int>(0, (s, l) => s + (l['amount'] as int));
    if (amount <= 0) _invalid('There is nothing to pay.');
    // one open order per thing; a new try reuses it (Razorpay lets one order take many attempts)
    final open = _orders
        .where((o) => o['user_id'] == me['id'] && o['kind'] == kind && o['ref_id'] == ref && o['status'] == 'created')
        .firstOrNull;
    if (open != null) return _Res(200, _orderRead(open));
    final o = <String, dynamic>{
      'order_id': _id('order'),
      'user_id': me['id'],
      'kind': kind,
      'ref_id': ref,
      'description': description,
      'amount': amount,
      'currency': 'INR',
      'breakdown': breakdown,
      'status': 'created',
      'created_at': _now(),
      'attempts': <dynamic>[],
      'refunds': <dynamic>[],
      'meta': meta,
      'billed_to': {'name': me['full_name'], 'phone': me['phone']},
    };
    _orderList.add(o);
    return _Res(201, _orderRead(o));
  }

  // ───────────────────────────── the gateway ─────────────────────────────

  J _fail(J o, J attempt, String code, String description, [String reason = 'Payment failed']) {
    attempt['status'] = 'failed';
    attempt['error'] = {'code': code, 'description': description, 'reason': reason};
    return {'status': 'failed', 'error': attempt['error'], 'order': _orderRead(o)};
  }

  J _authorize(J o, J attempt) {
    final pid = _id('pay');
    attempt['status'] = 'authorized';
    attempt['payment_id'] = pid;
    attempt['authorized_at'] = _now();
    return {
      'status': 'authorized',
      'razorpay_order_id': o['order_id'],
      'razorpay_payment_id': pid,
      'razorpay_signature': _sign('${o['order_id']}', pid),
      'method_label': attempt['label'],
      'emi': attempt['emi'],
    };
  }

  /// Starts a payment try. A card, a bank or UPI usually needs one more step from the person (OTP, approval), so the
  /// answer is often `requires_action`; [_completeAttempt] finishes it.
  _Res _payAttempt(J o, J b) {
    if (o['status'] != 'created') _conflict('This order is already ${o['status'] == 'paid' ? 'paid' : 'closed'}.');
    final method = '${b['method']}';
    final attempt = <String, dynamic>{
      'id': _id('att'),
      'method': method,
      'status': 'pending',
      'created_at': _now(),
      'otp_tries': 0,
    };
    String? failCode, failMsg;
    String action;
    switch (method) {
      case 'card' || 'emi':
        final card = method == 'emi' ? (b['card'] as J? ?? {}) : b;
        final number = '${card['number'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
        if (!RegExp(r'^\d{13,19}$').hasMatch(number) || !_luhn(number)) _invalid('Enter a valid card number.');
        final exp = RegExp(r'^(\d{2})\s*/\s*(\d{2})$').firstMatch('${card['expiry'] ?? ''}');
        final mm = int.tryParse(exp?.group(1) ?? ''), yy = int.tryParse(exp?.group(2) ?? '');
        if (mm == null || yy == null || mm < 1 || mm > 12) _invalid('Enter the expiry as MM/YY.');
        final now = DateTime.now();
        if (2000 + yy < now.year || (2000 + yy == now.year && mm < now.month)) _invalid('This card has expired.');
        if (!RegExp(r'^\d{3,4}$').hasMatch('${card['cvv'] ?? ''}')) _invalid('Enter the 3 or 4 digit CVV.');
        if ('${card['name'] ?? ''}'.trim().length < 2) _invalid('Enter the name on the card.');
        final brand = switch (number[0]) {
          '4' => 'Visa',
          '5' || '2' => 'Mastercard',
          '3' => 'Amex',
          _ => 'RuPay',
        };
        attempt['label'] = '$brand card •••• ${number.substring(number.length - 4)}';
        if (number == '4000000000000002') {
          (failCode, failMsg) = ('card_declined', 'Your card was declined by the bank. Try another card.');
        }
        if (number == '4000000000009995') {
          (failCode, failMsg) = ('insufficient_funds', 'The card has insufficient funds. Try another card.');
        }
        action = 'otp';
        if (method == 'emi') {
          final months = (b['months'] as num?)?.toInt();
          final amount = o['amount'] as num;
          if (amount < _emiMin) _invalid('EMI is available on orders of ₹$_emiMin and above.');
          if (!_emiMonths.contains(months)) _invalid('Choose an EMI plan.');
          final pan = '${b['pan'] ?? ''}'.trim().toUpperCase();
          if (!RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$').hasMatch(pan)) _invalid('Enter a valid PAN, like ABCDE1234F.');
          if (!RegExp(r'^[6-9]\d{9}$').hasMatch(
            '${b['mobile'] ?? ''}'.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^91(?=\d{10}$)'), ''),
          )) {
            _invalid('Enter the 10-digit mobile number linked to your card.');
          }
          final limit = 40000 + (pan.hashCode.abs() % 5) * 20000;
          if (pan.endsWith('Z')) {
            (failCode, failMsg) = (
              'emi_not_eligible',
              "SaveIN couldn't approve an EMI for this PAN right now. Pay by card, UPI or netbanking instead.",
            );
          } else if (amount > limit) {
            (failCode, failMsg) = (
              'emi_limit',
              'Your approved SaveIN limit is ₹$limit, lower than this amount. Pay by card, UPI or netbanking instead.',
            );
          }
          final per = (amount / months!).ceil();
          final first = DateTime.now().add(const Duration(days: 30));
          attempt['label'] = 'SaveIN no-cost EMI · $months months · ${attempt['label']}';
          attempt['emi'] = {
            'provider': 'SaveIN',
            'loan_ref': 'SVN-${_rand.nextInt(900000) + 100000}',
            'months': months,
            'per_month': per,
            'interest': 0,
            'fee': 0,
            'limit': limit,
            'card': attempt['label'].toString().split(' · ').last,
            'schedule': [
              for (var i = 0; i < months; i++)
                {
                  'no': i + 1,
                  'due': DateTime(first.year, first.month + i, first.day).toIso8601String().substring(0, 10),
                  'amount': i == months - 1 ? amount - per * (months - 1) : per,
                },
            ],
          };
        }
      case 'upi':
        final vpa = '${b['vpa'] ?? ''}'.trim();
        if (!RegExp(r'^[\w.\-]{2,}@[a-zA-Z]{2,}$').hasMatch(vpa)) _invalid('Enter a valid UPI ID, like name@okhdfc.');
        attempt['label'] = 'UPI · $vpa';
        action = 'upi';
        if (vpa.toLowerCase() == 'failure@razorpay') {
          (failCode, failMsg) = ('upi_declined', 'The UPI payment failed. You can try again.');
        }
      case 'netbanking':
        final bank = _banks['${b['bank']}'];
        if (bank == null) _invalid('Choose your bank.');
        attempt['label'] = 'Netbanking · $bank';
        action = 'bank';
      case 'wallet':
        final w = _wallets['${b['wallet']}'];
        if (w == null) _invalid('Choose a wallet.');
        attempt['label'] = 'Wallet · $w';
        action = 'bank';
      default:
        _invalid('Choose how you want to pay.');
    }
    attempt['action'] = action;
    attempt['fail_code'] = failCode;
    attempt['fail_msg'] = failMsg;
    (o['attempts'] as List).add(attempt);
    // an EMI that is not approved says so at once, before any OTP
    if (method == 'emi' && failCode != null && failCode.startsWith('emi_')) {
      return _Res(200, _fail(o, attempt, failCode, failMsg!, 'SaveIN eligibility'));
    }
    return _Res(200, {
      'status': 'requires_action',
      'attempt_id': attempt['id'],
      'action': action,
      'label': attempt['label'],
      'emi': attempt['emi'],
    });
  }

  _Res _completeAttempt(String id, J b, J me) {
    for (final o in _orders.where((o) => o['user_id'] == me['id'])) {
      final a = objs(o['attempts']).where((a) => a['id'] == id).firstOrNull;
      if (a == null) continue;
      if (a['status'] != 'pending') _conflict('This payment step is already finished.');
      switch (a['action']) {
        case 'otp':
          if ('${b['otp']}' != '123456') {
            a['otp_tries'] = (a['otp_tries'] as int) + 1;
            if ((a['otp_tries'] as int) >= 3) {
              return _Res(
                200,
                _fail(
                  o,
                  a,
                  'otp_attempts_exceeded',
                  'Too many wrong OTPs. This try was stopped.',
                  'Authentication failed',
                ),
              );
            }
            _invalid('Incorrect OTP. In this demo the OTP is 123456.');
          }
        case 'upi':
          if (b['approve'] != true) {
            return _Res(200, _fail(o, a, 'upi_declined', 'The UPI request was declined.', 'Cancelled by you'));
          }
        default:
          if (b['approve'] != true) {
            return _Res(
              200,
              _fail(o, a, 'payment_cancelled', 'The payment was cancelled on the bank page.', 'Cancelled by you'),
            );
          }
      }
      if (a['fail_code'] != null) return _Res(200, _fail(o, a, '${a['fail_code']}', '${a['fail_msg']}'));
      return _Res(200, {..._authorize(o, a), 'order': _orderRead(o)});
    }
    _notFound('We could not find that payment step.');
  }

  /// The server's check, as in Razorpay's docs: the signature must be HMAC-SHA256("order|payment") with the secret.
  _Res _verify(J b, J me) {
    final order = _orders.where((o) => o['order_id'] == b['razorpay_order_id'] && o['user_id'] == me['id']).firstOrNull;
    if (order == null) _notFound('We could not find that payment.');
    final pid = '${b['razorpay_payment_id']}';
    final a = objs(order['attempts']).where((a) => a['payment_id'] == pid).firstOrNull;
    if (a == null || '${b['razorpay_signature']}' != _sign('${order['order_id']}', pid)) {
      _bad('Payment verification failed: the signature does not match. You have not been charged.');
    }
    _capture(order, a);
    return _Res(200, _orderRead(order));
  }

  /// Webhook stand-in (Razorpay's `payment.captured`): a payment the person finished but whose verify call never came
  /// (the app was closed) is still captured, a few seconds later.
  void _payWebhook() {
    for (final o in _orders.where((o) => o['status'] == 'created' && o['server_payment'] == null)) {
      final a = objs(o['attempts']).where((a) => a['status'] == 'authorized').firstOrNull;
      if (a != null && DateTime.now().difference(DateTime.parse(a['authorized_at'] as String)).inSeconds >= 8) {
        _capture(o, a);
      }
    }
  }

  void _capture(J o, J a) {
    if (o['status'] != 'created') return; // verify and the webhook can both arrive: the second one changes nothing
    a['status'] = 'captured';
    o['status'] = 'paid';
    o['payment_id'] = a['payment_id'];
    o['method'] = a['method'];
    o['method_label'] = a['label'];
    o['emi'] = a['emi'];
    o['paid_at'] = _now();
    o['receipt_no'] = 'FMD-RCT-${(DateTime.now().millisecondsSinceEpoch % 1000000).toString().padLeft(6, '0')}';
    final uid = o['user_id'];
    final amount = o['amount'];
    switch (o['kind']) {
      case 'consultation':
        final ap = _appointments.where((x) => x['id'] == o['ref_id']).firstOrNull;
        if (ap != null) {
          ap['pay_mode'] = 'online';
          _apptEvent(ap, 'paid', '₹$amount paid by ${o['method_label']}');
          if (ap['status'] == 'requested') {
            ap['status'] = 'confirmed';
            _apptEvent(ap, 'confirmed', 'Confirmed on payment');
          }
        }
        _notify(
          uid,
          'appointments',
          'Payment received',
          '₹$amount paid. Your visit is confirmed.',
          '/appointments/${o['ref_id']}',
        );
      case 'treatment':
        final ap = _appointments.where((x) => x['id'] == o['ref_id']).firstOrNull;
        if (ap != null) _apptEvent(ap, 'bill_paid', '₹$amount paid by ${o['method_label']}');
        _notify(uid, 'appointments', 'Bill paid', '₹$amount received. Thank you.', '/payments/${o['order_id']}');
      case 'membership':
        final plan = objs(data.business['plans']).firstWhere((p) => p['id'] == o['ref_id']);
        final me = _accounts.firstWhere((x) => x['id'] == uid);
        final price = _price(plan);
        final until = DateTime.now().add(const Duration(days: 365)).toIso8601String().substring(0, 10);
        me['membership'] = <String, dynamic>{'plan': plan['id'], 'until': until};
        (_biz['payments'] as List).add(<String, dynamic>{
          'id': o['payment_id'],
          'user_id': uid,
          'plan': plan['name'],
          'amount': price.base,
          'gst': price.gst,
          'total': price.base + price.gst,
          'invoice': 'FMD-INV-${DateTime.now().millisecondsSinceEpoch % 1000000}',
          'at': _now(),
          'demo': true,
        });
        _notify(uid, 'security', 'Membership active', '${plan['name']} until $until.', '/membership');
    }
  }

  // ───────────────────────────── routes ─────────────────────────────

  _Res _paymentRoutes(String m, List<String> seg, J b, J me) {
    _payWebhook();
    if (m == 'GET' && seg.isEmpty) {
      final mine = _orders.where((o) => o['user_id'] == me['id'] && o['status'] != 'created').toList();
      return _Res(200, [
        for (final o in mine.reversed)
          {
            'order_id': o['order_id'],
            'payment_id': o['payment_id'],
            'receipt_no': o['receipt_no'],
            'kind': o['kind'],
            'description': o['description'],
            'amount': o['amount'],
            'status': o['status'],
            'method_label': o['method_label'],
            'paid_at': o['paid_at'],
            'refunded': objs(o['refunds']).fold<int>(0, (s, r) => s + (r['amount'] as int)),
          },
      ]);
    }
    if (m == 'POST' && seg.length == 1 && seg[0] == 'orders') return _createOrder(b, me);
    if (m == 'POST' && seg.length == 1 && seg[0] == 'verify') return _verify(b, me);
    if (m == 'POST' && seg.length == 3 && seg[0] == 'attempts' && seg[2] == 'complete') {
      return _completeAttempt(seg[1], b, me);
    }
    if (seg.length >= 2 && seg[0] == 'orders') {
      final o = _orderForUser(seg[1], me);
      if (m == 'GET' && seg.length == 2) return _Res(200, _orderRead(o));
      if (m == 'POST' && seg.length == 3 && seg[2] == 'pay') return _payAttempt(o, b);
    }
    if (m == 'GET' && seg.length == 1) return _Res(200, _orderRead(_orderForUser(seg[0], me)));
    _notFound('Not Found');
  }
}
