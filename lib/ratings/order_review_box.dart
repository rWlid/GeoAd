import 'package:flutter/material.dart';

import 'package:geo_ad/ratings/rating_stars.dart';

// Under a done order on the seller's side: the customer's stars for each
// of the four things, for each product, and their comment, or "لم يقيّم
// العميل بعد". [order] needs reviews(*) and order_items(review_items).
class OrderReviewBox extends StatelessWidget {
  const OrderReviewBox({super.key, required this.order});

  final Map order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final review = order['reviews'] as Map?;
    if (review == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'لم يقيّم العميل بعد',
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }
    final comment = review['comment'] as String?;
    final ratedItems = [
      for (final item in order['order_items'])
        if (item['review_items'] != null) item,
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('تقييم العميل', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          for (final category in ratingCategories)
            StarsRow(label: category[1], stars: review[category[0]]),
          // Each product's stars (older ratings have none).
          if (ratedItems.isNotEmpty) ...[
            const Divider(height: 16),
            for (final item in ratedItems)
              StarsRow(
                label: item['name'],
                stars: item['review_items']['stars'],
              ),
          ],
          if (comment != null) ...[
            const SizedBox(height: 8),
            Text('«$comment»'),
          ],
        ],
      ),
    );
  }
}

// "جودة المنتج      ★★★★☆"
class StarsRow extends StatelessWidget {
  const StarsRow({super.key, required this.label, required this.stars});

  final String label;
  final int stars;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 120,
            child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          StarLine(value: stars),
        ],
      ),
    );
  }
}
