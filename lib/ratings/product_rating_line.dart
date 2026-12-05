import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/ratings/rating_stars.dart';

// "★ ٤٫٦ (٨)" under a product's name: its average stars and how many
// rated it, from the product_ratings view. Shows nothing while loading,
// on an error, or when nobody has rated it yet.
class ProductRatingLine extends StatefulWidget {
  const ProductRatingLine({super.key, required this.productId});

  final int productId;

  @override
  State<ProductRatingLine> createState() => _ProductRatingLineState();
}

class _ProductRatingLineState extends State<ProductRatingLine> {
  late final Future<Map?> _rating = Supabase.instance.client
      .from('product_ratings')
      .select()
      .eq('product_id', widget.productId)
      .maybeSingle();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map?>(
      future: _rating,
      builder: (context, snapshot) {
        final rating = snapshot.data;
        if (rating == null) return const SizedBox.shrink();
        final count = arabicDigits('${rating['review_count']}');
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              const Icon(Icons.star_rounded, color: starColor, size: 18),
              const SizedBox(width: 4),
              Text(
                ratingText(rating['average']),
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
