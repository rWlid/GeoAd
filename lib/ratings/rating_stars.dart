import 'package:flutter/material.dart';

import 'package:geo_ad/shared/branch_status.dart';

// Everything the rating screens share: the four things a customer rates,
// the star color, and the two star widgets (one to pick, one to show).

// The four things, in order: the database column, and the Arabic name.
const ratingCategories = [
  ['quality', 'جودة المنتج'],
  ['price', 'السعر'],
  ['speed', 'سرعة التجهيز'],
  ['communication', 'التعامل'],
];

// The words for counting reviews, for countText.
const reviewWords = ['تقييم واحد', 'تقييمان', 'تقييمات', 'تقييمًا'];

const starColor = Color(0xFFF5A623);

// An average as "٤٫٥".
String ratingText(num value) {
  return arabicDigits(value.toStringAsFixed(1)).replaceAll('.', '٫');
}

// One thing to rate: its name, the word for the chosen stars, and five
// big stars to tap. [value] is 0 until a star is tapped.
class StarPicker extends StatelessWidget {
  const StarPicker({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  // The word under each number of stars: 1 = ضعيف ... 5 = ممتاز.
  static const words = ['', 'ضعيف', 'مقبول', 'جيد', 'جيد جدًا', 'ممتاز'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.titleSmall),
                Text(
                  words[value],
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          for (var star = 1; star <= 5; star++)
            IconButton(
              visualDensity: VisualDensity.compact,
              iconSize: 32,
              onPressed: () => onChanged(star),
              icon: Icon(
                star <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                color: star <= value ? starColor : theme.colorScheme.outline,
              ),
            ),
        ],
      ),
    );
  }
}

// Five small stars showing an average, rounded to the nearest half.
class StarLine extends StatelessWidget {
  const StarLine({super.key, required this.value, this.size = 18});

  final num value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final halves = (value * 2).round(); // 4.3 → 9 halves = 4½ stars
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          Icon(iconFor(star, halves), size: size, color: starColor),
      ],
    );
  }

  // Full, half or empty. The half star is mirrored by Flutter in Arabic,
  // so it fills from the right like the row.
  IconData iconFor(int star, int halves) {
    if (halves >= star * 2) return Icons.star_rounded;
    if (halves == star * 2 - 1) return Icons.star_half_rounded;
    return Icons.star_outline_rounded;
  }
}
