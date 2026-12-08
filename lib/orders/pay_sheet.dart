import 'dart:async';

import 'package:flutter/material.dart';
import 'package:moyasar/moyasar.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/orders/order_status.dart';

// The pay sheet: the total, why the money is safe, the time left, and
// Moyasar's card form (test mode: no real money). When Moyasar says the
// card was paid, the database moves the money into "held" and takes the
// stock. Closes with true when the payment worked.
class PaySheet extends StatefulWidget {
  const PaySheet({super.key, required this.order});

  final Map order;

  @override
  State<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<PaySheet> {
  bool _paying = false;
  String? _error; // the last error, shown above the card form
  Timer? _clockTimer; // redraws the countdown every second

  // Moyasar wants the amount in halalas (1 SAR = 100 halalas).
  late final PaymentConfig paymentConfig = PaymentConfig(
    publishableApiKey: const String.fromEnvironment('MOYASAR_PUBLISHABLE_KEY'),
    amount: (widget.order['total'] * 100).round(),
    description: orderNumber(widget.order),
    creditCard: CreditCardConfig(saveCard: false, manual: false),
  );

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  // Called by the card form once Moyasar has an answer.
  void onPaymentResult(dynamic result) {
    if (!mounted) return;
    if (result is PaymentResponse && result.status == PaymentStatus.paid) {
      payOrder();
    } else if (result is PaymentResponse &&
        result.status == PaymentStatus.failed) {
      setState(() => _error = 'رُفضت البطاقة، جرّب بطاقة ثانية');
    } else {
      setState(() => _error = 'تعذّر الدفع، حاول مرة ثانية');
    }
  }

  // Pays, then closes the sheet so the card shows the handover code.
  Future<void> payOrder() async {
    setState(() => _paying = true);
    final error = await callOrderFunction('pay_order', {
      'the_order_id': widget.order['id'],
    });
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _paying = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLate = currentStatus(widget.order) == 'expired';
    // Scrolls so the card form still fits when the keyboard is open.
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(orderNumber(widget.order), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              arabicPrice(widget.order['total']),
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            const Text(
              'يبقى المبلغ محجوزًا ولا يصل للبائع إلا بعد استلامك الطلب',
            ),
            const SizedBox(height: 8),
            Text(
              'وضع الاختبار في ميسر، لا يُخصم أي مبلغ حقيقي',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            // The order is accepted here, so this reads "باقي ٢:١٠ للدفع".
            CountdownLine(order: widget.order, acceptWords: ''),
            if (isLate || _error != null) ...[
              const SizedBox(height: 8),
              Text(
                isLate ? 'انتهت المهلة' : _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            if (_paying)
              const Center(child: CircularProgressIndicator())
            else if (!isLate)
              CreditCard(
                config: paymentConfig,
                onPaymentResult: onPaymentResult,
                locale: const Localization.ar(),
              ),
          ],
        ),
      ),
    );
  }
}
