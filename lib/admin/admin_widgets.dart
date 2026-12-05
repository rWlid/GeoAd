import 'package:flutter/material.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/order_status.dart';

// Asks "are you sure?" before a serious admin action (sign out, block,
// hide). Returns true only when the admin taps [yes]. [danger] paints
// the yes button red.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  required String yes,
  bool danger = false,
}) async {
  final colors = Theme.of(context).colorScheme;
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('تراجع'),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(yes),
        ),
      ],
    ),
  );
  return answer == true;
}

// Choice chips, e.g. الكل / المتاجر / العملاء, wrapping onto a second
// line when they don't fit. Each option is a [key, label] pair; tapping
// one calls [onSelected] with its key.
class ChipsRow extends StatelessWidget {
  const ChipsRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<List<String>> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final option in options)
            ChoiceChip(
              label: Text(option[1]),
              selected: selected == option[0],
              onSelected: (_) => onSelected(option[0]),
            ),
        ],
      ),
    );
  }
}

// A small red label, e.g. "موقوف" or "مخفي من الإدارة".
class RedLabel extends StatelessWidget {
  const RedLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: colors.onErrorContainer),
      ),
    );
  }
}

// An empty list that can still be pulled down to refresh.
class EmptyList extends StatelessWidget {
  const EmptyList({super.key, required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 120),
      children: [EmptyState(text: text, icon: icon)],
    );
  }
}

// A small spinner in a 48×48 box, in place of a busy button.
class SmallSpinner extends StatelessWidget {
  const SmallSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

// An order's status in neutral words, for the admin (the customer and
// the seller each have their own wording in order_status.dart).
String adminStatusText(String status) {
  switch (status) {
    case 'pending':
      return 'بانتظار قبول المتجر';
    case 'accepted':
      return 'بانتظار الدفع';
    case 'paid':
      return 'مدفوع، بانتظار التسليم';
    case 'done':
      return 'تم التسليم';
    case 'rejected':
      return 'رفضه المتجر';
    case 'cancelled':
      return 'ملغي';
    default:
      return 'انتهت المهلة';
  }
}

// Where an order's money is now.
String escrowText(String escrow) {
  switch (escrow) {
    case 'held':
      return 'محجوز';
    case 'released':
      return 'حُوِّل للمتجر';
    case 'refunded':
      return 'أُعيد للعميل';
    default:
      return '—'; // not paid
  }
}

// "#١٢"
String shortNumber(Map order) => '#${arabicDigits('${order['id']}')}';

// The order's store name and customer name (loaded with the order).
String storeNameOf(Map order) {
  return order['locations']['stores']?['business_name'] ?? 'متجر';
}

String customerNameOf(Map order) => order['profiles']?['name'] ?? 'عميل';
