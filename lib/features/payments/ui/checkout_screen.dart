import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../core/api/api_error.dart';
import '../../../core/state.dart';
import '../../../core/widgets/fx.dart';
import '../../../core/widgets/scaffolds.dart';
import '../../../core/widgets/ticket.dart';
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

  @override
  void initState() {
    super.initState();
    Sfx.warmUp();
  }

  void _setMethod(String m) {
    setState(() {
      _method = m;
      _body = null;
      _error = null;
    });
  }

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
      error: (e, _) => PushedPage(
        title: 'Payment',
        children: [ErrorView(e, onRetry: () => ref.invalidate(orderProvider(widget.orderId)))],
      ),
      data: (o) {
        if (_phase == _Phase.done) return _Success(_paid ?? o);
        if (o.paid) return _Success(o);
        return switch (_phase) {
          _Phase.working => PushedPage(title: 'Payment', onBack: () {}, children: [_Working(o.amount)]),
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
    final methods = <_Method>[
      const _Method('upi', 'UPI', 'GPay, PhonePe, Paytm and more', 'rupee', T.ok, 'Fastest'),
      const _Method('card', 'Cards', 'Credit and debit cards', 'rupee', T.accent),
      const _Method('netbanking', 'Netbanking', 'All major banks', 'building', Color(0xFFB07CFF)),
      const _Method('wallet', 'Wallets', 'Paytm, PhonePe and more', 'wallet', Color(0xFFFF8A5B)),
      if (o.emiEligible)
        const _Method(
          'emi',
          'No-cost EMI',
          'Split into monthly instalments with SaveIN',
          'cal',
          saveinGreen,
          '0% interest',
        ),
    ];
    return PushedPage(
      title: 'Pay securely',
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) ErrorBox(_error!),
          Btn('Pay ${rupees(o.amount)}', icon: 'lock', onPressed: _body == null ? null : _pay),
          const Gap(8),
          Text(
            _body == null ? 'Choose a method and fill it in to continue' : 'Demo payment gateway · nothing is charged',
            style: T.small,
          ),
        ],
      ),
      children: [
        RiseIn(child: _Hero(o)),
        const Gap(12),
        RiseIn(delay: const Duration(milliseconds: 70), child: _Perks(o.kind)),
        const SectionTitle('Choose how to pay'),
        for (final (i, m) in methods.indexed)
          RiseIn(
            delay: Duration(milliseconds: 110 + i * 55),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _MethodTile(
                m: m,
                open: _method == m.id,
                onTap: () => _setMethod(m.id),
                child: switch (m.id) {
                  'upi' => UpiForm(key: ValueKey('upi${o.orderId}'), onBody: _bodyChanged),
                  'card' => CardForm(key: ValueKey('card${o.orderId}'), name: me?.fullName ?? '', onBody: _bodyChanged),
                  'netbanking' => ListedForm(
                    key: const ValueKey('nb'),
                    method: 'netbanking',
                    items: banks,
                    onBody: _bodyChanged,
                  ),
                  'wallet' => ListedForm(
                    key: const ValueKey('wl'),
                    method: 'wallet',
                    items: wallets,
                    onBody: _bodyChanged,
                  ),
                  _ => EmiForm(
                    key: ValueKey('emi${o.orderId}'),
                    order: o,
                    name: me?.fullName ?? '',
                    mobile: o.billedPhone,
                    onBody: _bodyChanged,
                  ),
                },
              ),
            ),
          ),
        if (!o.emiEligible)
          Notice(
            'No-cost EMI with SaveIN opens at ${rupees(o.emiMin)}. You will see it on a treatment bill.',
            color: saveinGreen,
            icon: 'info',
          ),
        const Gap(6),
        _TestHint(method: _method),
      ],
    );
  }

  void _bodyChanged(Map<String, Object?>? b) {
    if (b == null && _body == null) return;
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
      'upi' => (
        'Approve in your UPI app',
        'A request for ${rupees(o.amount)} was sent to ${s.label?.replaceFirst('UPI · ', '')}.',
        'rupee',
      ),
      _ => (
        'Complete on ${s.label?.split(' · ').last ?? 'the bank'}',
        "You are on the bank's secure page. Confirm to pay ${rupees(o.amount)}.",
        'rupee',
      ),
    };
    return PushedPage(
      title: 'Confirm payment',
      onBack: () => setState(() => _phase = _Phase.choose),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) ShakeOnce(child: ErrorBox(_error!)),
          if (s.action == 'otp')
            Btn(
              'Confirm and pay ${rupees(o.amount)}',
              icon: 'lock',
              onPressed: () => _otp.text.length == 6 ? _complete(otp: _otp.text) : null,
            )
          else ...[
            Btn(
              s.action == 'upi' ? 'I approved it' : 'Pay ${rupees(o.amount)}',
              icon: 'check',
              onPressed: () => _complete(approve: true),
            ),
            const Gap(8),
            Btn(
              s.action == 'upi' ? 'Decline the request' : 'Cancel payment',
              kind: BtnKind.secondary,
              onPressed: () => _complete(approve: false),
            ),
          ],
        ],
      ),
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: PulseRings(size: 150, child: _IconDisc(icon, 64)),
          ),
        ),
        Center(
          child: CountUp(
            o.amount,
            format: rupees,
            style: T.title.copyWith(fontSize: 34),
            duration: const Duration(milliseconds: 600),
          ),
        ),
        const Gap(6),
        Center(
          child: Text(title, style: T.h3, textAlign: TextAlign.center),
        ),
        const Gap(6),
        Text(body, style: T.bodyMuted, textAlign: TextAlign.center),
        const Gap(18),
        if (s.action == 'otp') ...[
          OtpField(
            controller: _otp,
            onCompleted: (v) => _complete(otp: v),
          ),
          const Notice('Demo: the OTP is 123456. Three wrong tries stop the payment.', icon: 'info'),
        ] else if (s.action == 'upi')
          const Notice(
            'Demo: there is no real UPI app. Tap "I approved it" to act as the person approving.',
            icon: 'info',
          )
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
          Btn(
            'Try another way',
            icon: 'refresh',
            onPressed: () => setState(() {
              _phase = _Phase.choose;
              _body = null;
              _error = null;
            }),
          ),
          const Gap(8),
          Btn(
            'Pay at the clinic instead',
            kind: BtnKind.secondary,
            onPressed: () => context.canPop() ? context.pop() : context.go('/appointments'),
          ),
        ],
      ),
      children: [
        const Gap(14),
        const Center(
          child: ShakeOnce(child: DrawnTick(size: 104, color: T.error, icon: true)),
        ),
        const Gap(16),
        Center(
          child: Text(s.errorReason ?? 'Payment failed', style: T.h3, textAlign: TextAlign.center),
        ),
        const Gap(8),
        Text(s.errorText ?? 'The payment did not go through.', style: T.bodyMuted, textAlign: TextAlign.center),
        const Gap(16),
        const Notice(
          'You have not been charged. Your order is still open, so you can try another method.',
          color: T.ok,
          icon: 'shield',
        ),
        if (s.errorCode != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(child: Text('Reference: ${s.errorCode}', style: T.small)),
          ),
      ],
    );
  }
}

class _Method {
  const _Method(this.id, this.title, this.sub, this.icon, this.color, [this.badge]);
  final String id, title, sub, icon;
  final Color color;
  final String? badge;
}

/// A round icon on a soft gradient.
class _IconDisc extends StatelessWidget {
  const _IconDisc(this.icon, this.size, {this.color = T.accent});
  final String icon;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color.withValues(alpha: .32), color.withValues(alpha: .1)],
      ),
      border: Border.all(color: color.withValues(alpha: .45)),
    ),
    child: Center(
      child: FmdIcon(icon, size: size * .44, color: color),
    ),
  );
}

/// The amount, big, over the FMD picture with the shield mascot: what you are paying for and how it adds up.
class _Hero extends StatelessWidget {
  const _Hero(this.o);
  final PayOrder o;
  @override
  Widget build(BuildContext context) => HeroBanner(
    tint: const Color(0xFF2F5BFF),
    trailing: const ShieldMascot(height: 108),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('YOU PAY', style: T.eyebrow.copyWith(color: Colors.white70)),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: T.ok.withValues(alpha: .9), borderRadius: BorderRadius.circular(99)),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FmdIcon('shield', size: 12, color: Colors.white),
                  SizedBox(width: 5),
                  Text(
                    'Secured',
                    style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ],
        ),
        const Gap(6),
        CountUp(
          o.amount,
          format: rupees,
          style: T.title.copyWith(fontSize: 44, color: Colors.white, height: 1.1),
        ),
        const Gap(4),
        Padding(
          padding: const EdgeInsets.only(right: 96),
          child: Text(o.description, style: const TextStyle(color: Colors.white, fontSize: 13.5, height: 1.35)),
        ),
        const Gap(14),
        Container(height: 1, color: Colors.white.withValues(alpha: .22)),
        const Gap(10),
        for (final l in o.breakdown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: Row(
              children: [
                Expanded(
                  child: Text(l.label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ),
                Text(
                  l.amount < 0 ? '−${rupees(-l.amount)}' : rupees(l.amount),
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        if (o.emiEligible && o.emiPlans.isNotEmpty) ...[
          const Gap(10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'or from ${rupees(o.emiPlans.last.perMonth)} a month, 0% interest',
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Why paying here is better than paying in cash, in three short lines.
class _Perks extends StatelessWidget {
  const _Perks(this.kind);
  final String kind;
  @override
  Widget build(BuildContext context) {
    final items = switch (kind) {
      'consultation' => const [
        ('check', 'Confirmed instantly'),
        ('refresh', 'Refund if you cancel in time'),
        ('file', 'Receipt saved here'),
      ],
      'treatment' => const [
        ('cal', 'Pay in full or no-cost EMI'),
        ('file', 'Receipt saved here'),
        ('shield', 'Goes straight to your clinic'),
      ],
      _ => const [('check', 'Active right away'), ('file', 'GST invoice saved'), ('shield', 'Cancel renewal anytime')],
    };
    return Row(
      children: [
        for (final (i, e) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(
                color: T.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: T.border),
              ),
              child: Column(
                children: [
                  FmdIcon(e.$1, size: 17, color: T.ok),
                  const SizedBox(height: 6),
                  Text(
                    e.$2,
                    textAlign: TextAlign.center,
                    style: T.small.copyWith(fontSize: 11, color: T.fg, height: 1.25),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.m, required this.open, required this.onTap, required this.child});
  final _Method m;
  final bool open;
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    decoration: BoxDecoration(
      color: open ? T.surface2 : T.surface,
      borderRadius: BorderRadius.circular(T.radius),
      border: Border.all(color: open ? m.color : T.border, width: open ? 1.5 : 1),
      boxShadow: open
          ? [BoxShadow(color: m.color.withValues(alpha: .16), blurRadius: 20, offset: const Offset(0, 6))]
          : null,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: m.title,
          child: InkWell(
            borderRadius: BorderRadius.circular(T.radius),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  _IconDisc(m.icon, 44, color: m.color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(m.title, style: T.cardTitle)),
                            if (m.badge != null) ...[const SizedBox(width: 8), Pill(m.badge!, color: m.color)],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(m.sub, style: T.small, maxLines: 2),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: const FmdIcon('chevdown', size: 18, color: T.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: open
              ? Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 14), child: child)
              : const SizedBox(width: double.infinity),
        ),
      ],
    ),
  );
}

/// Razorpay's test values, tucked away until you want them.
class _TestHint extends StatefulWidget {
  const _TestHint({required this.method});
  final String method;
  @override
  State<_TestHint> createState() => _TestHintState();
}

class _TestHintState extends State<_TestHint> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      GestureDetector(
        onTap: () => setState(() => _open = !_open),
        child: Row(
          children: [
            const FmdIcon('info', size: 14, color: T.muted),
            const SizedBox(width: 6),
            Text(
              _open ? 'Hide test details' : 'Test mode: show test details',
              style: T.small.copyWith(decoration: TextDecoration.underline),
            ),
          ],
        ),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        alignment: Alignment.topCenter,
        child: !_open
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Notice(switch (widget.method) {
                  'card' => 'Card 4111 1111 1111 1111 works, any future expiry, any CVV. 4000 0000 0000 0002 is declined; 4000 0000 0009 995 has no funds. OTP 123456.',
                  'upi' => 'success@razorpay pays; failure@razorpay fails.',
                  'emi' => 'Any PAN works (one ending in Z is not eligible), card 4111 1111 1111 1111, OTP 123456.',
                  _ => 'You will see a demo bank page with Pay and Cancel.',
                }, icon: 'info'),
              ),
      ),
    ],
  );
}

/// "Talking to your bank": rings, and a line that changes as the steps go by.
class _Working extends StatefulWidget {
  const _Working(this.amount);
  final num amount;
  @override
  State<_Working> createState() => _WorkingState();
}

class _WorkingState extends State<_Working> {
  static const _lines = [
    'Contacting your bank…',
    'Checking it is really you…',
    'Verifying the payment securely…',
    'Almost there…',
  ];
  int _i = 0;
  @override
  void initState() {
    super.initState();
    _tick();
  }

  Future<void> _tick() async {
    while (mounted && _i < _lines.length - 1) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) setState(() => _i++);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 50),
    child: Column(
      children: [
        PulseRings(size: 190, child: const _IconDisc('rupee', 72)),
        const Gap(14),
        Text(rupees(widget.amount), style: T.title.copyWith(fontSize: 32)),
        const Gap(10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(
            _lines[_i],
            key: ValueKey(_i),
            style: const TextStyle(color: T.fg, fontWeight: FontWeight.w600, fontSize: 15.5),
          ),
        ),
        const Gap(6),
        Text("Please don't close this screen.", style: T.small),
      ],
    ),
  );
}

class _Success extends StatefulWidget {
  const _Success(this.o);
  final PayOrder o;
  @override
  State<_Success> createState() => _SuccessState();
}

class _SuccessState extends State<_Success> {
  @override
  void initState() {
    super.initState();
    Sfx.success();
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    final emi = o.emi;
    void leave() => context.canPop() ? context.pop() : context.go('/appointments');
    return Stack(
      children: [
        PushedPage(
          title: 'Payment successful',
          onBack: leave,
          bottom: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Btn('Done', onPressed: leave),
              const Gap(8),
              Btn(
                'View receipt',
                kind: BtnKind.secondary,
                icon: 'file',
                onPressed: () => context.push('/payments/${o.orderId}'),
              ),
            ],
          ),
          children: [
            const Gap(4),
            const Center(child: DrawnTick(size: 84)),
            const Gap(14),
            RiseIn(
              delay: const Duration(milliseconds: 350),
              child: TicketCard(
                code: o.receiptNo,
                header: HeroBanner(
                  tint: T.ok,
                  radius: 0,
                  glow: false,
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('PAYMENT RECEIPT', style: T.eyebrow.copyWith(color: Colors.white70)),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                            decoration: BoxDecoration(color: T.ok, borderRadius: BorderRadius.circular(99)),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FmdIcon('check', size: 12, color: Colors.white),
                                SizedBox(width: 5),
                                Text(
                                  'PAID',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: .6,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Gap(8),
                      CountUp(
                        o.amount,
                        format: rupees,
                        style: T.title.copyWith(fontSize: 40, color: Colors.white),
                      ),
                      const Gap(2),
                      Text(o.description, style: const TextStyle(color: Colors.white, fontSize: 13.5)),
                    ],
                  ),
                ),
                rows: [
                  InfoRow('Paid with', o.methodLabel),
                  InfoRow('Payment ID', o.paymentId),
                  InfoRow('Order ID', o.orderId),
                  InfoRow('Receipt', o.receiptNo),
                ],
              ),
            ),
            if (emi != null)
              RiseIn(
                delay: const Duration(milliseconds: 700),
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Notice(
                    '${emi.provider} EMI approved: ${rupees(emi.perMonth)} a month for ${emi.months} months, no interest. Loan ref ${emi.loanRef}. The schedule is on your receipt.',
                    color: saveinGreen,
                    icon: 'check',
                  ),
                ),
              ),
            if (o.kind == 'consultation')
              RiseIn(
                delay: const Duration(milliseconds: 700),
                child: const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Notice(
                    'Your visit is confirmed. Cancel more than 24 hours ahead for a full refund, or 4 hours ahead for half.',
                    color: T.ok,
                    icon: 'check',
                  ),
                ),
              ),
            if (o.kind == 'membership')
              RiseIn(
                delay: const Duration(milliseconds: 700),
                child: const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Notice('Your plan is active. The invoice is under Membership.', color: T.ok, icon: 'check'),
                ),
              ),
          ],
        ),
        const Positioned.fill(child: Confetti()),
      ],
    );
  }
}
