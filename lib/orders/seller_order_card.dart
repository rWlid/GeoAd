import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/dispute_sheet.dart';
import 'package:geo_ad/orders/handover_dialog.dart';
import 'package:geo_ad/ratings/order_review_box.dart';
import 'package:geo_ad/orders/order_status.dart';
import 'package:geo_ad/messages/chat_screen.dart';

// One incoming order for the seller: number, branch, items (with the
// branch's current stock on a new order), total, status, time left, and
// the one next action: "قبول" / "رفض" on a new order, "تسليم الطلب" on
// a paid one. A done order shows the customer's rating. While the
// customer's dispute is open, handover is hidden (the database refuses it
// too) and the card says why; after, it shows the admin's decision.
class SellerOrderCard extends StatefulWidget {
  const SellerOrderCard({
    super.key,
    required this.order,
    required this.stock,
    required this.onChanged,
  });

  final Map order;
  final List stock; // product_locations rows: product_id, location_id, quantity
  final VoidCallback onChanged; // reloads the list after an action

  @override
  State<SellerOrderCard> createState() => _SellerOrderCardState();
}

class _SellerOrderCardState extends State<SellerOrderCard> {
  bool _busy = false; // true while an action is being sent

  // Accepts, or (after asking) rejects, the new order.
  Future<void> respond(bool accept) async {
    if (!accept) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('هل تريد رفض الطلب؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('تراجع'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('رفض الطلب'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _busy = true);
    final error = await callOrderFunction('respond_order', {
      'the_order_id': widget.order['id'],
      'accept': accept,
    });
    final doneText = accept ? 'تم قبول الطلب' : 'تم رفض الطلب';
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? doneText)));
    widget.onChanged();
  }

  // Opens the code dialog. A right code finishes the order and the held
  // money is released to the seller.
  Future<void> handOver() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => HandoverDialog(orderId: widget.order['id']),
    );
    if (done != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم التسليم، حُوّل المبلغ لك')),
    );
    widget.onChanged();
  }

  // How many of a product the order's branch has now. null = no count
  // (a service, or no stock row at this branch).
  int? stockNow(int productId) {
    for (final row in widget.stock) {
      if (row['product_id'] == productId &&
          row['location_id'] == widget.order['location_id']) {
        return row['quantity'];
      }
    }
    return null;
  }

  // "راسل المشتري": the database opens (or starts) my chat with this
  // order's buyer (see open_order_chat), then the chat screen shows it.
  Future<void> messageBuyer() async {
    final db = Supabase.instance.client;
    setState(() => _busy = true);
    try {
      final chatId = await db.rpc(
        'open_order_chat',
        params: {'p_order': widget.order['id']},
      ) as int;
      final chat = await db
          .from('chats')
          .select('customer_name')
          .eq('id', chatId)
          .single();
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: chatId,
            otherName: chat['customer_name'] as String,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر فتح المحادثة')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = widget.order;
    final status = currentStatus(order);
    final reason = endReason(order, status, true); // why it ended
    final dispute = disputeOf(order);
    final inDispute = dispute != null && dispute['status'] == 'open';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(orderNumber(order), style: theme.textTheme.titleMedium),
            Text(order['locations']['name'] ?? ''),
            const SizedBox(height: 8),
            for (final item in order['order_items'])
              itemLine(item, status == 'pending'),
            Text(
              arabicPrice(order['total']),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Text(
              sellerStatusText(
                status,
                byAdmin: dispute?['status'] == 'refunded',
              ),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            CountdownLine(order: order, acceptWords: 'للقبول'),
            if (reason != null) Text(reason),
            if (status == 'pending') acceptButtons(),
            if (dispute != null) DisputeLine(dispute: dispute, isSeller: true),
            if (status == 'done') OrderReviewBox(order: order),
            if (status == 'paid' && !inDispute)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: handOver,
                  child: const Text('تسليم الطلب'),
                ),
              ),
            // A buyer who deleted the account has no chat.
            if (order['customer'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text('راسل المشتري'),
                  onPressed: _busy ? null : messageBuyer,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // "آيفون ×٢" and, on a new order, "المتوفر: ٥" (error color when the
  // branch has fewer than asked, so the seller doesn't accept it).
  Widget itemLine(Map item, bool showStock) {
    final stock = stockNow(item['product_id']);
    final tooFew = stock != null && stock < item['quantity'];
    return Row(
      children: [
        Expanded(
          child: Text(
            '${item['name']} ×${arabicDigits('${item['quantity']}')}',
          ),
        ),
        if (showStock && stock != null)
          Text(
            'المتوفر: ${arabicDigits('$stock')}',
            style: TextStyle(
              color: tooFew ? Theme.of(context).colorScheme.error : null,
            ),
          ),
      ],
    );
  }

  // "قبول" (the main action, filled) and "رفض" (outlined).
  Widget acceptButtons() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _busy ? null : () => respond(true),
              child: _busy
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(),
                    )
                  : const Text('قبول'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _busy ? null : () => respond(false),
              child: const Text('رفض'),
            ),
          ),
        ],
      ),
    );
  }
}
