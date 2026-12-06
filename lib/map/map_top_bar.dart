import 'package:flutter/material.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/map/distance_button.dart';
import 'package:geo_ad/map/map_filters.dart';

// The controls floating at the top of the map:
// 1. the distance button (only with a position), the search box and "تصفية";
// 2. the "turn on location" line, only when we have no position;
// 3. the chosen category chip;
// 4. a "nothing here" card when no offer matches.
class MapTopBar extends StatelessWidget {
  const MapTopBar({
    super.key,
    required this.radiusKm,
    required this.hasPosition,
    required this.findingMe,
    required this.adCount,
    required this.onRadius,
    required this.onAskLocation,
    required this.filters,
    required this.categories,
    required this.search,
    required this.onSearch,
    required this.onOpenFilters,
    required this.onClearCategory,
    required this.onClearFilters,
  });

  final int radiusKm;
  final bool hasPosition; // false = location off, so no circle
  final bool findingMe; // still waiting for the first position
  final int adCount;
  final void Function(int km) onRadius;
  final VoidCallback onAskLocation;
  final MapFilters filters;
  final List categories; // for the chosen category's name
  final TextEditingController search;
  final void Function(String text) onSearch;
  final VoidCallback onOpenFilters;
  final VoidCallback onClearCategory;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final categoryId = filters.subId ?? filters.mainId;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (hasPosition) ...[
                DistanceButton(km: radiusKm, onChanged: onRadius),
                const SizedBox(width: 8),
              ],
              Expanded(child: searchBox()),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: onOpenFilters,
                icon: Badge(
                  isLabelVisible: filters.count > 0,
                  label: Text(arabicDigits('${filters.count}')),
                  child: const Icon(Icons.tune),
                ),
                label: const Text('تصفية'),
              ),
            ],
          ),
          if (!hasPosition && !findingMe) ...[
            const SizedBox(height: 8),
            _Pill(child: locationOffLine()),
          ],
          if (categoryId != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: InputChip(
                label: Text(
                  categoryName(categories, categoryId),
                  overflow: TextOverflow.ellipsis,
                ),
                elevation: 3,
                onDeleted: onClearCategory,
              ),
            ),
          ],
          // No offers: a full-width card under the top row, at most two lines.
          if (adCount == 0) ...[
            const SizedBox(height: 8),
            _Pill(child: nothingHere()),
          ],
        ],
      ),
    );
  }

  // The search box; the ✕ shows only when there is text.
  Widget searchBox() {
    return _Pill(
      padding: EdgeInsets.zero,
      child: TextField(
        controller: search,
        onChanged: onSearch,
        textInputAction: TextInputAction.search,
        // Tapping the map closes the keyboard.
        onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
        decoration: InputDecoration(
          hintText: 'ابحث عن منتج أو متجر',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'مسح البحث',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    search.clear();
                    onSearch('');
                  },
                ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }

  // Shown when we have no position: why, and a button to ask again.
  Widget locationOffLine() {
    return Row(
      children: [
        const Icon(Icons.location_off, size: 20),
        const SizedBox(width: 8),
        const Expanded(child: Text('فعّل الموقع لعرض العروض القريبة')),
        TextButton(onPressed: onAskLocation, child: const Text('تفعيل')),
      ],
    );
  }

  // The friendly card when no offer matches, with quick ways out.
  Widget nothingHere() {
    final next = hasPosition ? nextDistance(radiusKm) : null;
    final canGrow = next != null;
    final hasFilters = filters.count > 0 || filters.search.isNotEmpty;
    return Column(
      children: [
        Text(canGrow ? 'لا توجد عروض، جرّب توسّع المسافة' : 'لا توجد عروض'),
        if (canGrow || hasFilters)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (canGrow)
                TextButton(
                  onPressed: () => onRadius(next),
                  child: const Text('وسّع المسافة'),
                ),
              if (hasFilters)
                TextButton(
                  onPressed: onClearFilters,
                  child: const Text('مسح الفلاتر'),
                ),
            ],
          ),
      ],
    );
  }
}

// Shown instead of the map when the first load fails: why, and a retry.
class LoadFailed extends StatelessWidget {
  const LoadFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off,
            size: 72,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          const Text('تعذّر تحميل العروض، تحقق من الاتصال'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
        ],
      ),
    );
  }
}

// A rounded box with a soft shadow that floats over the map.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: Padding(padding: padding, child: child),
    );
  }
}
