import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_widgets.dart';

// "إعادة ١٣٥ ر.س إلى نورة؟" / "تحويل ١٣٥ ر.س إلى متجر أبو فهد؟" with an
// optional admin note. Closes with the note ("" when empty) on yes, or
// null on "تراجع".
class ResolveDialog extends StatefulWidget {
  const ResolveDialog({super.key, required this.order, required this.refund});

  final Map order;
  final bool refund;

  @override
  State<ResolveDialog> createState() => ResolveDialogState();
}

class ResolveDialogState extends State<ResolveDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final amount = arabicPrice(order['total']);
    final title = widget.refund
        ? 'إعادة $amount إلى ${customerNameOf(order)}؟'
        : 'تحويل $amount إلى ${storeNameOf(order)}؟';
    final result = widget.refund
        ? 'يُلغى الطلب وتعود الكمية للمخزون.'
        : 'يُعتبر الطلب مُسلَّمًا ويُضاف المبلغ لرصيد المتجر.';
    return AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('الطلب ${shortNumber(order)}. $result'),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'ملاحظة الإدارة (اختياري)',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('تراجع'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: Text(widget.refund ? 'إعادة المبلغ' : 'تحويل المبلغ'),
        ),
      ],
    );
  }
}
