import 'package:flutter/material.dart';

import 'package:geo_ad/ratings/rate_sheet.dart';
import 'package:geo_ad/ratings/rating_stars.dart';

// Under a picked-up order: "قيّم المتجر", or the thank-you line once it
// is rated. [order] needs reviews(order_id): the database gives each
// customer only their own reviews, so a row here means "I rated it".
class OrderRatingBox extends StatelessWidget {
  const OrderRatingBox({super.key, required this.order, required this.onRated});

  final Map order;
  final VoidCallback onRated; // reloads the list after rating

  @override
  Widget build(BuildContext context) {
    if (order['reviews'] != null) return const ThanksLine();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilledButton.tonalIcon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        icon: const Icon(Icons.star_rounded, color: starColor),
        label: const Text('قيّم المتجر'),
        onPressed: () => openRateSheet(context),
      ),
    );
  }

  Future<void> openRateSheet(BuildContext context) async {
    final rated = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true, // so the keyboard doesn't cover the comment
      showDragHandle: true,
      builder: (_) => RateSheet(order: order),
    );
    if (rated != true || !context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('شكرًا، تم إرسال تقييمك')));
    onRated();
  }
}

// "✓ شكرًا على تقييمك"
class ThanksLine extends StatelessWidget {
  const ThanksLine({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 18, color: color),
          const SizedBox(width: 6),
          Text('شكرًا على تقييمك', style: TextStyle(color: color)),
        ],
      ),
    );
  }
}
