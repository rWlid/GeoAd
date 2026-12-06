import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/seller/ad_form_screen.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/shared/swipe_background.dart';
import 'package:geo_ad/account/start_selling_card.dart';
import 'package:geo_ad/seller/my_spot.dart';

// The store owner's ads, newest first. Each card has an on/off switch
// that shows or hides the ad on the map. Tap or swipe left to edit,
// swipe right to delete.
class MyAdsScreen extends StatefulWidget {
  const MyAdsScreen({super.key});

  @override
  State<MyAdsScreen> createState() => _MyAdsScreenState();
}

class _MyAdsScreenState extends State<MyAdsScreen> {
  final _db = Supabase.instance.client;
  List<Map<String, dynamic>>? _ads; // null = still loading
  Set<int> _hiddenIds = {}; // my ads the admin hid
  bool _isBusiness = true;
  bool _hasSpot = false; // an individual who started selling
  String? _error;

  @override
  void initState() {
    super.initState();
    loadMyAds();
  }

  // Checks the account can sell (a store, or an individual with a spot),
  // then loads my ads with their
  // product ids and their branches (the edit screen starts from these).
  Future<void> loadMyAds() async {
    try {
      final userId = _db.auth.currentUser!.id;
      final profile = await _db
          .from('profiles')
          .select('is_business')
          .eq('id', userId)
          .single();
      final rows = await _db
          .from('ads')
          .select(
            'id, title, description, is_active, ad_products(product_id), '
            'locations(id, name, type, is_sharing, shared_at, place_id, driver_phone)',
          )
          .eq('owner', userId)
          .order('created_at', ascending: false);
      // the admin's hidden ads (I can read only the rows of my own ads)
      final hidden = await _db.from('hidden_ads').select('ad_id');
      // Only read, never created here (see "ابدأ البيع").
      final spots = profile['is_business'] == true
          ? []
          : await _db.from('locations').select('id').eq('owner', userId);
      if (!mounted) return;
      setState(() {
        _isBusiness = profile['is_business'] as bool;
        _hasSpot = spots.isNotEmpty;
        _ads = rows;
        _hiddenIds = {for (final row in hidden) row['ad_id'] as int};
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'تعذّر تحميل الإعلانات، تحقق من الاتصال');
    }
  }

  // Shows the spinner again and reloads.
  void retry() {
    setState(() => _error = null);
    loadMyAds();
  }

  // Flips the switch right away, then saves. If saving fails,
  // flips it back and says so.
  Future<void> setActive(Map<String, dynamic> ad, bool isActive) async {
    setState(() => ad['is_active'] = isActive);
    try {
      await _db.from('ads').update({'is_active': isActive}).eq('id', ad['id']);
    } catch (_) {
      if (!mounted) return;
      setState(() => ad['is_active'] = !isActive);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر حفظ التغيير، حاول مرة ثانية')),
      );
    }
  }

  void showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // Opens the form: no ad = create a new one, with an ad = edit it.
  // After saving, says so and reloads.
  Future<void> openForm([Map<String, dynamic>? ad]) async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => AdFormScreen(ad: ad)));
    if (saved != true || !mounted) return;
    showMessage(ad == null ? 'تم نشر الإعلان' : 'تم حفظ التعديلات');
    loadMyAds();
  }

  // Asks before deleting. Returns true to let the card slide away.
  Future<bool> confirmDelete(Map<String, dynamic> ad) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الإعلان'),
        content: Text('هل تريد حذف "${ad['title']}"؟ سيختفي من الخريطة.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  // Removes the card right away, then deletes the ad (its product and
  // branch links go with it). If that fails, says so and reloads the list.
  Future<void> deleteAd(Map<String, dynamic> ad) async {
    setState(() => _ads!.remove(ad));
    try {
      await _db.from('ads').delete().eq('id', ad['id']);
      if (!mounted) return;
      showMessage('تم حذف الإعلان');
    } catch (_) {
      if (!mounted) return;
      showMessage('تعذّر حذف الإعلان، حاول مرة ثانية');
      loadMyAds();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasAds = (_isBusiness || _hasSpot) && (_ads?.isNotEmpty ?? false);

    return Scaffold(
      appBar: AppBar(title: const Text('إعلاناتي'), centerTitle: true),
      floatingActionButton: hasAds
          ? FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('إعلان جديد'),
              onPressed: openForm,
            )
          : null,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: buildBody(),
      ),
    );
  }

  // Error, loading, not a store, empty, or the list. Each has a key so
  // AnimatedSwitcher fades between them.
  Widget buildBody() {
    if (_error != null) {
      return _Message(
        key: const ValueKey('error'),
        icon: Icons.cloud_off,
        text: _error!,
        buttonLabel: 'إعادة المحاولة',
        onPressed: retry,
      );
    }
    if (_ads == null) {
      return const Center(
        key: ValueKey('loading'),
        child: CircularProgressIndicator(),
      );
    }
    // An individual who has not started selling: the same invite as حسابي.
    if (!_isBusiness && !_hasSpot) {
      return Center(
        key: const ValueKey('start-selling'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StartSellingCard(
            onStarted: () => setState(() => _hasSpot = true),
          ),
        ),
      );
    }
    if (_ads!.isEmpty) {
      return _Message(
        key: const ValueKey('empty'),
        icon: Icons.campaign_outlined,
        text: 'لا توجد إعلانات بعد',
        buttonLabel: 'أنشئ أول إعلان',
        onPressed: openForm,
      );
    }
    return RefreshIndicator(
      key: const ValueKey('list'),
      onRefresh: loadMyAds,
      child: ListView(
        // Room at the bottom so the add button never covers the last card.
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          for (final ad in _ads!)
            // Swipe from the right = delete (after asking),
            // swipe from the left = edit (the card stays).
            Dismissible(
              key: ValueKey(ad['id']),
              confirmDismiss: (direction) async {
                if (direction == DismissDirection.startToEnd) {
                  return confirmDelete(ad);
                }
                openForm(ad);
                return false;
              },
              onDismissed: (_) => deleteAd(ad),
              background: const SwipeBackground(isDelete: true),
              secondaryBackground: const SwipeBackground(isDelete: false),
              child: _AdCard(
                ad: ad,
                isHidden: _hiddenIds.contains(ad['id']),
                isIndividual: !_isBusiness,
                onTap: () => openForm(ad),
                onChanged: (value) => setActive(ad, value),
              ),
            ),
        ],
      ),
    );
  }
}

// One ad: title, product count, branch names (tap to edit), and the on/off
// switch with a line saying whether customers can see it right now. An ad
// the admin hid gets a red "أخفته الإدارة" and stays hidden, whatever the
// switch says, until the admin shows it.
class _AdCard extends StatelessWidget {
  const _AdCard({
    required this.ad,
    required this.isHidden,
    required this.isIndividual,
    required this.onTap,
    required this.onChanged,
  });

  final Map<String, dynamic> ad;
  final bool isHidden;
  final bool isIndividual; // his spots by their labels, no counts
  final VoidCallback onTap;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isActive = ad['is_active'] as bool;
    final branches = ad['locations'] as List;
    final productCount = (ad['ad_products'] as List).length;

    // Fixed branches always show; mobile ones only while sharing.
    var visibleCount = 0;
    for (final branch in branches) {
      if (branch['type'] == 'fixed' || isVisibleNow(branch)) visibleCount++;
    }

    final String status;
    if (isHidden) {
      status = 'لا يظهر للعملاء حتى تُظهره الإدارة';
    } else if (!isActive) {
      status = 'متوقف';
    } else if (isIndividual) {
      status = visibleCount == 0
          ? 'غير ظاهر الآن: شغّل موقعك من حسابي'
          : 'ظاهر الآن';
    } else if (visibleCount == 0) {
      status = 'غير ظاهر الآن: الفرع المتنقل لا يشارك موقعه';
    } else if (visibleCount == 1) {
      status = 'ظاهر الآن في فرع واحد';
    } else if (visibleCount == 2) {
      status = 'ظاهر الآن في فرعين';
    } else {
      status = 'ظاهر الآن في $visibleCount فروع';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: const Icon(Icons.campaign),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      ad['title'],
                      style: theme.textTheme.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isHidden) ...[
                    const SizedBox(width: 8),
                    const RedLabel('أخفته الإدارة'),
                  ],
                ],
              ),
              subtitle: Text(
                '${productCount == 1 ? 'منتج واحد' : '$productCount منتجات'}'
                ' · ${[for (final b in branches) isIndividual ? spotLabel(b) : b['name']].join('، ')}',
              ),
              // chevron_right flips in Arabic, so it points left (forward).
              trailing: const Icon(Icons.chevron_right),
              onTap: onTap,
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile(
              title: const Text('ظاهر على الخريطة'),
              subtitle: StatusLabel(
                isActive: isActive && visibleCount > 0 && !isHidden,
                text: status,
              ),
              value: isActive,
              onChanged: onChanged,
            ),
          ],
        ),
      ),
    );
  }
}

// A centered icon, a message, and an optional button (empty, error, not a store).
class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.text,
    this.buttonLabel,
    this.onPressed,
  });

  final IconData icon;
  final String text;
  final String? buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 72, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (buttonLabel != null) ...[
              const SizedBox(height: 16),
              FilledButton(onPressed: onPressed, child: Text(buttonLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}
