import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/order_status.dart';

// Opens one order's details from the bottom (read only).
void showAdminOrderSheet(BuildContext context, Map order) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AdminOrderSheet(order: order),
  );
}

// One order for the admin: who, what, when, and any dispute.
class AdminOrderSheet extends StatelessWidget {
  const AdminOrderSheet({super.key, required this.order});

  final Map order;

  @override
  Widget build(BuildContext context) {
    final dispute = disputeOf(order);
    final phone = order['profiles']?['phone'] ?? '';
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            '${shortNumber(order)} · ${storeNameOf(order)}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          line(
            context,
            'العميل',
            '${customerNameOf(order)} · ${arabicDigits(phone)}',
          ),
          heading(context, 'المنتجات'),
          for (final item in order['order_items'])
            line(
              context,
              '${item['name']} ×${arabicDigits('${item['quantity']}')}',
              arabicPrice(item['price'] * item['quantity']),
            ),
          line(context, 'المجموع', arabicPrice(order['total'])),
          heading(context, 'الحالة'),
          line(context, 'الطلب', adminStatusText(currentStatus(order))),
          line(context, 'المبلغ', escrowText(order['escrow'])),
          if (order['cancel_note'] != null)
            line(context, 'سبب الإلغاء', order['cancel_note']),
          heading(context, 'الأوقات'),
          line(context, 'أُنشئ', dateText(context, order['created_at'])),
          if (order['paid_at'] != null)
            line(context, 'دُفع', dateText(context, order['paid_at'])),
          if (order['handed_at'] != null)
            line(context, 'سُلِّم', dateText(context, order['handed_at'])),
          if (dispute != null) ...[
            heading(context, 'النزاع'),
            line(context, 'السبب', reasonText(dispute['reason'])),
            if (dispute['note'] != null)
              line(context, 'ملاحظة العميل', dispute['note']),
            line(context, 'الحالة', decisionText(dispute['status'])),
            if (dispute['admin_note'] != null)
              line(context, 'ملاحظة الإدارة', dispute['admin_note']),
          ],
        ],
      ),
    );
  }

  // A small section title.
  Widget heading(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
  }

  // One "label    value" line.
  Widget line(BuildContext context, String label, String value) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: TextStyle(color: grey)),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  // A date and time in local time with Arabic digits: "٢٠٢٦/١٢/٣ ٤:٠٥ م".
  String dateText(BuildContext context, String iso) {
    final time = DateTime.parse(iso).toLocal();
    final date = '${time.year}/${time.month}/${time.day}';
    final clock = TimeOfDay.fromDateTime(time).format(context);
    return arabicDigits('$date $clock');
  }
}
