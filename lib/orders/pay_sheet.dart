import 'dart:async';

import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/orders/order_status.dart';

// The pay sheet: the total, why the money is safe, the time left, and
// "ادفع الآن". Payment is simulated: no card, no real money. The database
// moves the money into "held" and takes the stock. Closes with true
// when the payment worked.
class PaySheet extends StatefulWidget {
  const PaySheet({super.key, required this.order});

  final Map order;

  @override
  State<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<PaySheet> {
  bool _paying = false;
  String? _error; // the last error, shown above the button
  Timer? _clockTimer; // redraws the countdown every second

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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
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
              'يبقى المبلغ محجوزًا ولا يصل للمتجر إلا بعد استلامك الطلب',
            ),
            const SizedBox(height: 8),
            Text(
              'دفع تجريبي، لا يُخصم أي مبلغ حقيقي',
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
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _paying || isLate ? null : payOrder,
              child: _paying
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(),
                    )
                  : const Text('ادفع الآن'),
            ),
          ],
        ),
      ),
    );
  }
}
