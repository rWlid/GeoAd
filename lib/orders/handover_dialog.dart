import 'package:flutter/material.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/order_status.dart';

// The seller types the 4-digit code the customer shows at pickup. A
// right code finishes the order and releases the held money to the
// seller. A wrong code shows "الرمز غير صحيح" and the dialog stays open.
// Closes with true when the handover worked.
class HandoverDialog extends StatefulWidget {
  const HandoverDialog({super.key, required this.orderId});

  final int orderId;

  @override
  State<HandoverDialog> createState() => _HandoverDialogState();
}

class _HandoverDialogState extends State<HandoverDialog> {
  final _code = TextEditingController();
  bool _sending = false;
  String? _error; // shown under the field

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  // Sends the code. Arabic digits (٤٨٢٧) become 4827 first.
  Future<void> confirmHandover() async {
    setState(() => _sending = true);
    final error = await callOrderFunction('confirm_handover', {
      'the_order_id': widget.orderId,
      'the_code': latinDigits(_code.text.trim()),
    });
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _sending = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تسليم الطلب'),
      content: TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        autofocus: true,
        maxLength: 4,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineMedium,
        decoration: InputDecoration(
          labelText: 'رمز الاستلام من العميل',
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() => _error = null),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('تراجع'),
        ),
        FilledButton(
          onPressed: _sending ? null : confirmHandover,
          child: _sending
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(),
                )
              : const Text('تأكيد'),
        ),
      ],
    );
  }
}
