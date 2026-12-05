import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/ratings/rating_stars.dart';

// The store's ratings on its page: the overall average with stars and
// how many reviews, then a bar for each of the four things. Loads its
// own row from the store_ratings view (no row = no reviews yet).
class StoreRatingCard extends StatefulWidget {
  const StoreRatingCard({super.key, required this.storeId});

  final String storeId; // the branch owner's id

  @override
  State<StoreRatingCard> createState() => _StoreRatingCardState();
}

class _StoreRatingCardState extends State<StoreRatingCard> {
  late final Future<Map?> _ratings = loadStoreRatings(widget.storeId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map?>(
      future: _ratings,
      builder: (context, snapshot) {
        // Still loading, or failed: show nothing rather than a wrong card.
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError) {
          return const SizedBox.shrink();
        }
        final ratings = snapshot.data;
        if (ratings == null) return const NoRatingsLine();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                OverallRow(ratings: ratings),
                const Divider(height: 24),
                for (final category in ratingCategories)
                  CategoryBar(label: category[1], value: ratings[category[0]]),
              ],
            ),
          ),
        );
      },
    );
  }
}

// One store's row from the store_ratings view: review_count, overall and
// the four averages. null = nobody has rated the store yet.
Future<Map?> loadStoreRatings(String storeId) {
  return Supabase.instance.client
      .from('store_ratings')
      .select()
      .eq('store_id', storeId)
      .maybeSingle();
}

// The short line on the map's branch sheet: "★ ٤٫٥ (تقييمان)". (A "·"
// next to Arabic digits looks like the Arabic zero "٠".) Shows
// nothing while loading, on an error, or when nobody has rated yet.
class StoreRatingLine extends StatefulWidget {
  const StoreRatingLine({super.key, required this.storeId});

  final String storeId; // the branch owner's id

  @override
  State<StoreRatingLine> createState() => _StoreRatingLineState();
}

class _StoreRatingLineState extends State<StoreRatingLine> {
  late final Future<Map?> _ratings = loadStoreRatings(widget.storeId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map?>(
      future: _ratings,
      builder: (context, snapshot) {
        final ratings = snapshot.data;
        if (ratings == null) return const SizedBox.shrink();
        final count = countText(ratings['review_count'], reviewWords);
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            children: [
              const Icon(Icons.star_rounded, color: starColor, size: 20),
              const SizedBox(width: 4),
              Text(
                ratingText(ratings['overall']),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(' ($count)'),
            ],
          ),
        );
      },
    );
  }
}

// "٤٫٥ ★★★★½ ١٢ تقييمًا"
class OverallRow extends StatelessWidget {
  const OverallRow({super.key, required this.ratings});

  final Map ratings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(
          ratingText(ratings['overall']),
          style: theme.textTheme.displaySmall,
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StarLine(value: ratings['overall'], size: 22),
            Text(
              countText(ratings['review_count'], reviewWords),
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ],
    );
  }
}

// One thing's name, a bar filled to its average out of 5, and "٤٫٢".
class CategoryBar extends StatelessWidget {
  const CategoryBar({super.key, required this.label, required this.value});

  final String label;
  final num value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 104, child: Text(label)),
          Expanded(
            child: LinearProgressIndicator(
              value: value / 5,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: starColor,
            ),
          ),
          const SizedBox(width: 12),
          Text(ratingText(value)),
        ],
      ),
    );
  }
}

// A store nobody has rated yet.
class NoRatingsLine extends StatelessWidget {
  const NoRatingsLine({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Icon(Icons.star_outline_rounded, color: color),
        const SizedBox(width: 8),
        Text('لا توجد تقييمات بعد', style: TextStyle(color: color)),
      ],
    );
  }
}
