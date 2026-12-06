import 'package:flutter/material.dart';

import 'package:geo_ad/shared/branch_status.dart';

const distanceChoices = [1, 3, 5, 10]; // km

// The choice after km, or null when km is already the largest.
int? nextDistance(int km) {
  for (final choice in distanceChoices) {
    if (choice > km) return choice;
  }
  return null;
}

// The button next to the search box: shows the km, tap to pick another.
class DistanceButton extends StatelessWidget {
  const DistanceButton({super.key, required this.km, required this.onChanged});

  final int km;
  final void Function(int km) onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'المسافة',
      initialValue: km,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final choice in distanceChoices)
          CheckedPopupMenuItem(
            value: choice,
            checked: choice == km,
            child: Text('${arabicDigits('$choice')} كم'),
          ),
      ],
      child: Material(
        elevation: 3,
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.radar, size: 20),
                const SizedBox(width: 4),
                Text('${arabicDigits('$km')} كم'),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
