import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/cancel_dialog.dart';
import 'package:geo_ad/orders/dispute_sheet.dart';
import 'package:geo_ad/ratings/order_rating_box.dart';
import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/orders/pay_sheet.dart';
import 'package:geo_ad/stores/store_screen.dart';

// One of my orders in "طلباتي": store, number, items, total, status, the
// 4-step progress line, the time left, and the next step: "ادفع" when
// accepted, the handover code when paid, "قيّم المتجر" when picked up,
// and "إلغاء الطلب". A paid order can be reported to the admin
// ("الإبلاغ عن مشكلة"); the card then shows the dispute's line.
class CustomerOrderCard extends StatefulWidget {
  const CustomerOrderCard({
    super.key,
    required this.order,
    required this.onChanged,
  });

  final Map order;
  final VoidCallback onChanged; // reloads the list after an action

  @override
  State<CustomerOrderCard> createState() => _CustomerOrderCardState();
}

class _CustomerOrderCardState extends State<CustomerOrderCard> {
  bool _busy = false; // true while an action is being sent

  // Asks first (with an optional reason), then cancels. A paid order
  // gets its money back.
  Future<void> cancelOrder() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => CancelDialog(wasPaid: widget.order['status'] == 'paid'),
    );
    if (note == null || !mounted) return; // null = "تراجع"
    setState(() => _busy = true);
    final error = await callOrderFunction('cancel_order', {
      'the_order_id': widget.order['id'],
      'note': note,
    });
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? 'تم إلغاء الطلب')));
    widget.onChanged();
  }

  // Opens the report sheet. After sending, the list reloads and the
  // card shows "قيد المراجعة لدى الإدارة".
  Future<void> openDisputeSheet() async {
    final sent = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DisputeSheet(orderId: widget.order['id']),
    );
    if (sent != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('أُرسل البلاغ للإدارة، المبلغ محجوز')),
    );
    widget.onChanged();
  }

  // Opens the pay sheet. After paying, the list reloads and the card
  // shows the handover code.
  Future<void> openPaySheet() async {
    final paid = await showModalBottomSheet<bool>(
      context: context,
      // Lets the sheet grow so the card form and its errors fit.
      isScrollControlled: true,
      builder: (_) => PaySheet(order: widget.order),
    );
    if (paid != true || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('تم الدفع، المبلغ محجوز')));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = widget.order;
    final status = currentStatus(order);
    final reason = endReason(order, status, false); // why it ended
    final dispute = disputeOf(order);
    final branch = order['locations'];
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isIndividualSpot(branch)
                  ? (branch['stores']?['business_name'] ?? '')
                  : '${branch['stores']?['business_name'] ?? ''}، ${branch['name'] ?? ''}',
              style: theme.textTheme.titleMedium,
            ),
            Text(orderNumber(order)),
            const SizedBox(height: 8),
            Text(itemsLine(order)),
            Text(
              arabicPrice(order['total']),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(
              customerStatusText(status),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (stepOf(status) >= 0) ...[
              const SizedBox(height: 8),
              ProgressLine(step: stepOf(status)),
            ],
            CountdownLine(order: order, acceptWords: 'لقبول البائع'),
            if (reason != null) Text(reason),
            if (status == 'accepted') payButton(),
            if (status == 'paid') ...codeBox(theme),
            if (status == 'done') ...[
              const Text('تم الاستلام، حُوّل المبلغ للبائع'),
              OrderRatingBox(order: order, onRated: widget.onChanged),
            ],
            if (status == 'cancelled' && order['escrow'] == 'refunded')
              const Text('أُعيد المبلغ إليك'),
            if (dispute != null) DisputeLine(dispute: dispute, isSeller: false),
            if (status == 'paid' && dispute == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.report_problem),
                  label: const Text('الإبلاغ عن مشكلة'),
                  onPressed: _busy ? null : openDisputeSheet,
                ),
              ),
            // "راسل المتجر": my chat with whoever runs this branch.
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: MessageStoreButton(
                branch: {...branch, 'id': order['location_id']},
                fromOrder: true,
              ),
            ),
            if (status == 'pending' || status == 'accepted' || status == 'paid')
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: _busy ? null : cancelOrder,
                  child: const Text('إلغاء الطلب'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // The big "ادفع ١٣٥ ر.س" button.
  Widget payButton() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: _busy ? null : openPaySheet,
        child: Text('ادفع ${arabicPrice(widget.order['total'])}'),
      ),
    );
  }

  // The handover code in a big box ("٤٨٢٧"), and where the money is.
  // Only the customer can read the code (see the orders migration).
  List<Widget> codeBox(ThemeData theme) {
    final code = widget.order['order_codes']?['code'] ?? '';
    return [
      const SizedBox(height: 12),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.primary, width: 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            const Text('رمز الاستلام'),
            Text(
              arabicDigits(code),
              style: theme.textTheme.displayMedium?.copyWith(letterSpacing: 8),
            ),
            const Text('أرِ هذا الرمز للبائع عند الاستلام فقط'),
          ],
        ),
      ),
      const SizedBox(height: 8),
      const Text('المبلغ محجوز لدى GeoAd حتى تستلم طلبك'),
    ];
  }

  // The progress step: 0 sent, 1 accepted, 2 paid, 3 picked up.
  // -1 = the order ended without pickup, so no progress line.
  int stepOf(String status) {
    const steps = ['pending', 'accepted', 'paid', 'done'];
    return steps.indexOf(status);
  }
}

// أُرسل → قُبل → دُفع → استُلم: a bar per step, colored up to [step],
// the current step's name in bold. Starts on the right in Arabic.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const names = ['أُرسل', 'قُبل', 'دُفع', 'استُلم'];
    return Row(
      children: [
        for (var i = 0; i < names.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                children: [
                  Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= step ? colors.primary : colors.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    names[i],
                    style: TextStyle(
                      fontWeight: i == step ? FontWeight.bold : null,
                      color: i <= step ? null : colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
