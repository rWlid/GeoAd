import 'package:flutter/material.dart';

// "هل تريد إلغاء الطلب؟" with an optional reason. Closes with the reason
// text ("" when left empty) when the customer confirms, or null for
// "تراجع".
class CancelDialog extends StatefulWidget {
  const CancelDialog({super.key, required this.wasPaid});

  final bool wasPaid; // a paid order: tell them the money comes back

  @override
  State<CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<CancelDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('هل تريد إلغاء الطلب؟'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.wasPaid) ...[
            const Text('سيُعاد المبلغ إليك'),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'سبب الإلغاء (اختياري)',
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
        TextButton(
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: const Text('إلغاء الطلب'),
        ),
      ],
    );
  }
}
