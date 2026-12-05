import 'package:flutter/material.dart';

import 'package:geo_ad/messages/dispute_chat_screen.dart';
import 'package:geo_ad/orders/order_status.dart';

// The customer's "الإبلاغ عن مشكلة" sheet on a paid order: one of four
// reasons and an optional note. Sends open_dispute and closes with true.
// The money stays held until the admin decides.
class DisputeSheet extends StatefulWidget {
  const DisputeSheet({super.key, required this.orderId});

  final int orderId;

  @override
  State<DisputeSheet> createState() => _DisputeSheetState();
}

class _DisputeSheetState extends State<DisputeSheet> {
  final _note = TextEditingController();
  String? _reason; // nothing picked yet
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  // Sends the report; on success closes the sheet.
  Future<void> send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await callOrderFunction('open_dispute', {
      'p_order': widget.orderId,
      'p_reason': _reason,
      'p_note': _note.text,
    });
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + keyboard),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'الإبلاغ عن مشكلة',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'يبقى المبلغ محجوزًا حتى تقرر الإدارة',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final reason in disputeReasons)
                  ChoiceChip(
                    label: Text(reason[1]),
                    selected: _reason == reason[0],
                    onSelected: (_) => setState(() => _reason = reason[0]),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              maxLength: 300,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'ملاحظة (اختياري)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: colors.error)),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _reason == null || _busy ? null : send,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(),
                    )
                  : const Text('إرسال للإدارة'),
            ),
          ],
        ),
      ),
    );
  }
}

// The dispute's line on an order card, for the customer or the seller:
// while open, why the order is frozen (amber); after, the admin's
// decision and note. Under it, the "محادثة الدعم" button.
class DisputeLine extends StatelessWidget {
  const DisputeLine({super.key, required this.dispute, required this.isSeller});

  final Map dispute;
  final bool isSeller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          dispute['status'] == 'open' ? openLine() : decisionLine(),
          SupportChatButton(dispute: dispute),
        ],
      ),
    );
  }

  // Why the order is frozen, in amber.
  Widget openLine() {
    final text = isSeller
        ? 'فتح العميل نزاعًا، التسليم موقوف حتى قرار الإدارة'
        : 'قيد المراجعة لدى الإدارة، المبلغ محجوز';
    return Row(
      children: [
        Icon(Icons.gavel, size: 20, color: Colors.amber.shade800),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: TextStyle(color: Colors.amber.shade900)),
        ),
      ],
    );
  }

  // The admin's decision, and the admin's note if any.
  Widget decisionLine() {
    final note = dispute['admin_note'];
    return Text(
      'قرار الإدارة: ${decisionText(dispute['status'])}'
      '${note == null ? '' : '\nملاحظة الإدارة: $note'}',
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
  }
}
