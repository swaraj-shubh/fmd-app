import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/state.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ui.dart';
import '../../booking/data/booking_repository.dart';
import '../../business/business_repository.dart' show rupees;
import '../data/payments_repository.dart';
import 'pay_forms.dart';

enum _Phase { choose, action, working, done, failed }

/// The demo payment gateway, shaped like Razorpay's Standard Checkout: order summary, methods, an OTP or approval step,
/// the server's signature check, then success or a failure you can retry. Nothing is charged.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen(this.orderId, {super.key});
  final String orderId;
  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  _Phase _phase = _Phase.choose;
  String _method = 'upi';
  Map<String, Object?>? _body;
  PayStep? _step;
  PayOrder? _paid;
  String? _error;
  final _otp = TextEditingController();

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  void _setMethod(String m) => setState(() {
    _method = m;
    _body = null;
    _error = null;
  });

  Future<void> _pay() async {
    final body = _body;
    if (body == null) return;
    setState(() {
      _phase = _Phase.working;
      _error = null;
    });
    try {
      final s = await ref.read(paymentsRepoProvider).pay(widget.orderId, body);
      await _handle(s);
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.choose;
          _error = ApiError.from(e).message;
        });
      }
    }
  }

  Future<void> _complete({String? otp, bool? approve}) async {
    setState(() {
      _phase = _Phase.working;
      _error = null;
    });
    try {
      final s = await ref.read(paymentsRepoProvider).complete(_step!.attemptId!, otp: otp, approve: approve);
      await _handle(s);
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = _Phase.action;
          _error = ApiError.from(e).message;
        });
      }
    }
  }

  /// Razorpay's rule: the app never decides a payment worked. It hands the gateway's proof to the server to check.
  Future<void> _handle(PayStep s) async {
    if (!mounted) return;
    if (s.failed) {
      setState(() {
        _step = s;
        _phase = _Phase.failed;
      });
    } else if (s.authorized) {
      final order = await ref.read(paymentsRepoProvider).verify(s);
      ref.invalidate(appointmentsProvider);
      ref.invalidate(sessionProvider);
      if (order.kind != 'membership') ref.invalidate(appointmentProvider(order.refId));
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _paid = order;
        _phase = _Phase.done;
      });
    } else {
      _otp.clear();
      setState(() {
        _step = s;
        _phase = _Phase.action;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = ref.watch(orderProvider(widget.orderId));
    return order.when(
      loading: () => const PushedPage(title: 'Payment', children: [SkeletonList(count: 3)]),
      error: (e, _) => PushedPage(title: 'Payment', children: [ErrorView(e, onRetry: () => ref.invalidate(orderProvider(widget.orderId)))]),
      data: (o) {
        if (_phase == _Phase.done) return _Success(_paid ?? o);
        if (o.paid) return _Success(o);
        return switch (_phase) {
          _Phase.working => const PushedPage(title: 'Payment', children: [_Working()]),
          _Phase.action => _action(o),
          _Phase.failed => _failed(o),
          _ => _choose(o),
        };
      },
    );
  }

  // ───────── step 1: summary and methods ─────────

  Widget _choose(PayOrder o) {
    final me = ref.watch(sessionProvider).value;
    final methods = <(String, String, String, String?)>[
      ('upi', 'UPI', 'Pay with any UPI app', null),
      ('card', 'Cards', 'Credit and debit cards', null),
      ('netbanking', 'Netbanking', 'All major banks', null),
      ('wallet', 'Wallets', 'Paytm, PhonePe and more', null),
      if (o.emiEligible) ('emi', 'No-cost EMI', 'Split into monthly instalments with SaveIN', 'SaveIN'),
    ];
    return PushedPage(
      title: 'Pay securely',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) ErrorBox(_error!),
          Btn('Pay ${rupees(o.amount)}', onPressed: _body == null ? null : _pay),
          const Gap(6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const FmdIcon('lock', size: 12, color: T.muted),
              const SizedBox(width: 5),
              Text('Demo payment gateway · nothing is charged', style: T.small),
            ],
          ),
        ],
      ),
      children: [
        CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(o.description, style: T.cardTitle),
              const Gap(10),
              for (final l in o.breakdown)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(l.label, style: T.bodyMuted)),
                      Text(l.amount < 0 ? '−${rupees(-l.amount)}' : rupees(l.amount), style: T.body),
                    ],
                  ),
                ),
              const Divider(height: 22, color: T.border),
              Row(
                children: [
                  const Expanded(child: Text('Total to pay', style: TextStyle(color: T.fg, fontWeight: FontWeight.w700))),
                  Text(rupees(o.amount), style: T.title.copyWith(fontSize: 22)),
                ],
              ),
            ],
          ),
        ),
        const Gap(8),
        _TestHint(method: _method),
        const SectionTitle('Choose how to pay'),
        for (final m in methods)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _MethodTile(
              title: m.$2,
              subtitle: m.$3,
              badge: m.$4,
              open: _method == m.$1,
              onTap: () => _setMethod(m.$1),
              child: switch (m.$1) {
                'upi' => UpiForm(key: ValueKey('upi${o.orderId}'), onBody: (b) => _bodyChanged(b)),
                'card' => CardForm(key: ValueKey('card${o.orderId}'), name: me?.fullName ?? '', onBody: (b) => _bodyChanged(b)),
                'netbanking' => ListedForm(key: const ValueKey('nb'), method: 'netbanking', items: banks, onBody: (b) => _bodyChanged(b)),
                'wallet' => ListedForm(key: const ValueKey('wl'), method: 'wallet', items: wallets, onBody: (b) => _bodyChanged(b)),
                _ => EmiForm(key: ValueKey('emi${o.orderId}'), order: o, name: me?.fullName ?? '', mobile: o.billedPhone, onBody: (b) => _bodyChanged(b)),
              },
            ),
          ),
        if (!o.emiEligible)
          Notice(
            'No-cost EMI (SaveIN) opens at ${rupees(o.emiMin)}. This amount is below it, so it is not offered here. '
            'You will see it on a treatment bill.',
            icon: 'info',
          ),
      ],
    );
  }

  void _bodyChanged(Map<String, Object?>? b) {
    if ((b == null) == (_body == null) && b?['method'] == _body?['method'] && b == null) return;
    setState(() => _body = b);
  }

  // ───────── step 2: OTP, UPI approval or bank page ─────────

  Widget _action(PayOrder o) {
    final s = _step!;
    final emi = s.emi;
    final (title, body, icon) = switch (s.action) {
      'otp' => (
        'Enter the OTP',
        emi != null
            ? 'Your bank sent an OTP to confirm this SaveIN EMI on ${s.label?.split(' · ').last ?? 'your card'}.'
            : 'Your bank sent an OTP to approve this payment on ${s.label}.',
        'lock',
      ),
      'upi' => ('Approve in your UPI app', 'A collect request for ${rupees(o.amount)} was sent to ${s.label?.replaceFirst('UPI · ', '')}.', 'phone'),
      _ => ('Complete on ${s.label?.split(' · ').last ?? 'the bank'}', 'You are on the bank\'s secure page. Confirm to pay ${rupees(o.amount)}.', 'building'),
    };
    return PushedPage(
      title: 'Confirm payment',
      onBack: () => setState(() => _phase = _Phase.choose),
      bottom: s.action == 'otp'
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null) ErrorBox(_error!),
                Btn('Pay ${rupees(o.amount)}', onPressed: () => _otp.text.length == 6 ? _complete(otp: _otp.text) : null),
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null) ErrorBox(_error!),
                Btn(s.action == 'upi' ? 'I approved it' : 'Pay ${rupees(o.amount)}', onPressed: () => _complete(approve: true)),
                const Gap(8),
                Btn(s.action == 'upi' ? 'Decline the request' : 'Cancel payment', kind: BtnKind.secondary, onPressed: () => _complete(approve: false)),
              ],
            ),
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            margin: const EdgeInsets.only(top: 10, bottom: 14),
            decoration: BoxDecoration(color: T.soft, shape: BoxShape.circle),
            child: Center(child: FmdIcon(icon, size: 28, color: T.accent)),
          ),
        ),
        Center(child: Text(title, style: T.h3, textAlign: TextAlign.center)),
        const Gap(6),
        Text(body, style: T.bodyMuted, textAlign: TextAlign.center),
        const Gap(16),
        if (s.action == 'otp') ...[
          OtpField(controller: _otp, onCompleted: (v) => _complete(otp: v)),
          const Notice('Demo: the OTP is 123456. Three wrong tries stop the payment.', icon: 'info'),
        ] else if (s.action == 'upi')
          const Notice('Demo: there is no real UPI app. Tap "I approved it" to act as the person approving.', icon: 'info')
        else
          const Notice('Demo bank page: no real bank is contacted. Choose to pay or cancel.', icon: 'info'),
      ],
    );
  }

  // ───────── failure ─────────

  Widget _failed(PayOrder o) {
    final s = _step!;
    return PushedPage(
      title: 'Payment failed',
      onBack: () => context.canPop() ? context.pop() : context.go('/appointments'),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Btn('Try again', onPressed: () => setState(() {
            _phase = _Phase.choose;
            _body = null;
            _error = null;
          })),
          const Gap(8),
          Btn('Pay at the clinic instead', kind: BtnKind.secondary, onPressed: () => context.canPop() ? context.pop() : context.go('/appointments')),
        ],
      ),
      children: [
        StateView(
          icon: 'alert',
          title: s.errorReason ?? 'Payment failed',
          body: '${s.errorText ?? 'The payment did not go through.'}\n\nYou have not been charged. Your order stays open, so you can try another method.',
        ),
        if (s.errorCode != null) Center(child: Text('Reference: ${s.errorCode}', style: T.small)),
      ],
    );
  }
}

class _Working extends StatelessWidget {
  const _Working();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 80),
    child: Column(
      children: [
        SizedBox(width: 44, height: 44, child: CircularProgressIndicator(strokeWidth: 3, color: T.accent)),
        Gap(18),
        Text('Processing your payment…', style: TextStyle(color: T.fg, fontWeight: FontWeight.w600, fontSize: 16)),
        Gap(6),
        Text('Please do not close this screen.', style: TextStyle(color: T.muted)),
      ],
    ),
  );
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.title, required this.subtitle, required this.open, required this.onTap, required this.child, this.badge});
  final String title, subtitle;
  final String? badge;
  final bool open;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    decoration: BoxDecoration(
      color: T.surface,
      borderRadius: BorderRadius.circular(T.radius),
      border: Border.all(color: open ? T.accent : T.border, width: open ? 1.5 : 1),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: title,
          child: InkWell(
            borderRadius: BorderRadius.circular(T.radius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(open ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: open ? T.accent : T.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [Text(title, style: T.cardTitle), if (badge != null) ...[const SizedBox(width: 8), Pill(badge!, color: saveinGreen)]]),
                        Text(subtitle, style: T.small),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child),
      ],
    ),
  );
}

/// Razorpay's test values, one line for the method that is open.
class _TestHint extends StatelessWidget {
  const _TestHint({required this.method});
  final String method;
  @override
  Widget build(BuildContext context) => Notice(
    switch (method) {
      'card' => 'Test mode. Card 4111 1111 1111 1111 works, any future expiry, any CVV. 4000 0000 0000 0002 is declined; 4000 0000 0009 995 has no funds. OTP 123456.',
      'upi' => 'Test mode. success@razorpay pays; failure@razorpay fails.',
      'emi' => 'Test mode. Any PAN works (one ending in Z is not eligible), card 4111 1111 1111 1111, OTP 123456.',
      _ => 'Test mode. You will see a demo bank page with Pay and Cancel.',
    },
    icon: 'info',
  );
}

class _Success extends StatelessWidget {
  const _Success(this.o);
  final PayOrder o;
  @override
  Widget build(BuildContext context) {
    final emi = o.emi;
    return PushedPage(
      title: 'Payment successful',
      onBack: () => context.canPop() ? context.pop() : context.go('/appointments'),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Btn('Done', onPressed: () => context.canPop() ? context.pop() : context.go('/appointments')),
          const Gap(8),
          Btn('View receipt', kind: BtnKind.secondary, onPressed: () => context.push('/payments/${o.orderId}')),
        ],
      ),
      children: [
        Center(
          child: Container(
            width: 76,
            height: 76,
            margin: const EdgeInsets.only(top: 10, bottom: 14),
            decoration: BoxDecoration(color: T.ok.withValues(alpha: .15), shape: BoxShape.circle),
            child: const Center(child: FmdIcon('check', size: 38, color: T.ok)),
          ),
        ),
        Center(child: Text(rupees(o.amount), style: T.title.copyWith(fontSize: 30))),
        const Gap(4),
        Center(child: Text(o.description, style: T.bodyMuted, textAlign: TextAlign.center)),
        const Gap(18),
        CardBox(
          child: Column(
            children: [
              InfoRow('Paid with', o.methodLabel),
              InfoRow('Payment ID', o.paymentId),
              InfoRow('Order ID', o.orderId),
              InfoRow('Receipt', o.receiptNo),
            ],
          ),
        ),
        if (emi != null) ...[
          const Gap(10),
          Notice(
            '${emi.provider} EMI approved: ${rupees(emi.perMonth)} a month for ${emi.months} months, no interest. '
            'Loan ref ${emi.loanRef}. The schedule is on your receipt.',
            color: saveinGreen,
            icon: 'check',
          ),
        ],
        if (o.kind == 'consultation') const Notice('Your visit is confirmed. You can see it under Appointments.', color: T.ok, icon: 'check'),
        if (o.kind == 'membership') const Notice('Your plan is active. The invoice is under Membership.', color: T.ok, icon: 'check'),
      ],
    );
  }
}
