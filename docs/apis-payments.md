# Payments and the appointment page (proposed, demo only)

The backend has none of this yet. The demo backend answers these so the app is built the way the real thing will work.
Nothing is charged and no card data is kept (a brand and the last four digits only).

## The flow (Razorpay Standard Checkout)

1. **Server makes the order.** `POST /me/payments/orders {kind, ref_id}`, kind is `consultation | treatment | membership`.
   The amount comes from the server (the clinic fee, the dentist's bill, the plan with GST), never from the app. One open
   order per thing; a second call returns it.
2. **Person pays.** `POST /me/payments/orders/{order}/pay {method, ...}` with `upi | card | netbanking | wallet | emi`.
   Answer: `requires_action` (`otp`, `upi` approval or a `bank` page) or `failed {code, description, reason}`.
   `POST /me/payments/attempts/{id}/complete {otp | approve}` finishes the step. A failure leaves the order open to retry.
3. **Server verifies.** The gateway returns `razorpay_order_id`, `razorpay_payment_id`, `razorpay_signature`.
   `POST /me/payments/verify` recomputes HMAC-SHA256(secret, `order|payment`) and only then marks the order `paid` and
   applies the effect: visit confirmed, bill settled, plan active. Verify and the webhook (`payment.captured`) can both
   arrive; the second changes nothing.

The app never decides a payment worked. Test values: card `4111 1111 1111 1111` (declined `4000 0000 0000 0002`, no funds
`4000 0000 0009 995`), OTP `123456`, UPI `success@razorpay` / `failure@razorpay`.

## SaveIN no-cost EMI

SaveIN splits a bill into 3, 6, 9 or 12 equal monthly instalments on a credit card, with no interest and no fee. It
suits big bills (a treatment), so it is offered from ₹3,000 only; a consultation fee is too small. The method is `emi`:
`{months, pan, mobile, card}`. It checks eligibility first (a PAN ending in `Z` is refused, and so is an amount over the
approved limit), then the card OTP. The receipt shows the loan ref and the whole schedule.

## Refunds

Cancelling a paid visit refunds by policy, shown before you confirm: more than 24 h ahead 100%, 4 to 24 h 50%, under 4 h
none. A refund is `rfnd_…`, `processed`, "5 to 7 working days" (an EMI is cancelled instead).

## Reading

- `GET /me/payments`, `GET /me/payments/{order}`: history and receipt (breakdown, refunds, EMI schedule).
- `GET /me/appointments/{id}`: the visit with `fee`, `booking_ref`, `events` (history), `payment`, `bill`, `policy`.
- `PATCH /me/appointments/{id} {note, reason}`: edit an open visit.
- `POST /me/appointments {…, pay: "online" | "clinic"}`: an online visit stays `requested` until paid, then confirms.
- `POST /me/appointments/{id}/complete` is demo only: it fakes the visit so the bill can be tried.
