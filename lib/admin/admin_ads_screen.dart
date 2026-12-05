import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/orders/order_status.dart';

// الإعلانات: every ad, with a search by title and three chips. The admin
// hides or shows an ad here (set_ad_hidden in the database). A hidden ad
// disappears from the map and the store page for every customer.
class AdminAdsScreen extends StatefulWidget {
  const AdminAdsScreen({super.key});

  @override
  State<AdminAdsScreen> createState() => _AdminAdsScreenState();
}

class _AdminAdsScreenState extends State<AdminAdsScreen> {
  // Each chip: key, label, and the line when nothing matches.
  static const filters = [
    ['all', 'الكل', 'لا توجد إعلانات'],
    ['shown', 'الظاهرة', 'لا توجد إعلانات ظاهرة'],
    ['hidden', 'المخفية', 'لا توجد إعلانات مخفية'],
  ];

  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  List _ads = [];
  Set<int> _hidden = {}; // ids of ads the admin hid
  String _filter = 'all';
  int? _busyId; // the ad whose button is busy now
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    loadAds();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // Loads every ad (newest first) with its store, and the hidden ad ids.
  Future<void> loadAds() async {
    try {
      final ads = await _db
          .from('ads')
          .select('id, title, is_active, profiles(name, business_name)')
          .order('created_at', ascending: false);
      final hidden = await _db.from('hidden_ads').select('ad_id');
      if (!mounted) return;
      setState(() {
        _ads = ads;
        _hidden = {for (final row in hidden) row['ad_id'] as int};
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  // The ads that pass the chip and the search by title.
  List shownAds() {
    final wanted = _search.text.trim().toLowerCase();
    final result = [];
    for (final ad in _ads) {
      final isHidden = _hidden.contains(ad['id']);
      if (_filter == 'shown' && isHidden) continue;
      if (_filter == 'hidden' && !isHidden) continue;
      if (!'${ad['title']}'.toLowerCase().contains(wanted)) continue;
      result.add(ad);
    }
    return result;
  }

  // Hides (after a confirm) or shows one ad, then updates its row.
  Future<void> setHidden(Map ad, bool hide) async {
    if (hide) {
      final yes = await confirmAction(
        context,
        title: 'إخفاء «${ad['title']}»؟',
        message:
            'إعلان ${storeOf(ad)}. لن يظهر لأي عميل في الخريطة أو صفحة المتجر.',
        yes: 'إخفاء',
        danger: true,
      );
      if (!yes || !mounted) return;
    }
    setState(() => _busyId = ad['id']);
    final error = await callOrderFunction('set_ad_hidden', {
      'p_ad': ad['id'],
      'p_hide': hide,
    });
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (error == null && hide) _hidden.add(ad['id']);
      if (error == null && !hide) _hidden.remove(ad['id']);
    });
    final done = hide ? 'أُخفي الإعلان' : 'ظهر الإعلان من جديد';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? done)));
  }

  // The store's name (or the owner's name if it has none).
  String storeOf(Map ad) {
    final owner = ad['profiles'];
    return owner['business_name'] ?? owner['name'] ?? 'متجر';
  }

  // The line for an empty list: no search match, or the open chip's line.
  String emptyText() {
    if (_search.text.trim().isNotEmpty) return 'لا توجد نتائج للبحث';
    for (final filter in filters) {
      if (filter[0] == _filter) return filter[2];
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final ads = shownAds();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث بعنوان الإعلان',
              prefixIcon: const Icon(Icons.search),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        ChipsRow(
          options: filters,
          selected: _filter,
          onSelected: (key) => setState(() => _filter = key),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadAds,
            child: _failed && _ads.isEmpty
                ? const EmptyList(
                    icon: Icons.cloud_off,
                    text: 'تعذّر تحميل الإعلانات، اسحب للتحديث',
                  )
                : ads.isEmpty
                ? EmptyList(icon: Icons.campaign, text: emptyText())
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: ads.length,
                    itemBuilder: (context, i) => adRow(ads[i]),
                  ),
          ),
        ),
      ],
    );
  }

  // One ad: title (+ "مخفي من الإدارة"), store · the seller's own switch,
  // and the hide/show button.
  Widget adRow(Map ad) {
    final isHidden = _hidden.contains(ad['id']);
    final sellerSwitch = ad['is_active'] == true ? 'مفعّل' : 'موقوف من المتجر';
    return ListTile(
      leading: const Icon(Icons.campaign),
      title: Row(
        children: [
          Flexible(
            child: Text(
              ad['title'],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (isHidden) ...[
            const SizedBox(width: 8),
            const RedLabel('مخفي من الإدارة'),
          ],
        ],
      ),
      subtitle: Text(
        '${storeOf(ad)} · $sellerSwitch',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: hideButton(ad, isHidden),
    );
  }

  // "إخفاء" (red) or "إظهار"; a spinner while busy, and every button is
  // off while one is busy (no double tap).
  Widget hideButton(Map ad, bool isHidden) {
    if (_busyId == ad['id']) return const SmallSpinner();
    final free = _busyId == null;
    if (isHidden) {
      return TextButton(
        onPressed: free ? () => setHidden(ad, false) : null,
        child: const Text('إظهار'),
      );
    }
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      onPressed: free ? () => setHidden(ad, true) : null,
      child: const Text('إخفاء'),
    );
  }
}
