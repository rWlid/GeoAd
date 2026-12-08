import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/seller/branches_screen.dart';
import 'package:geo_ad/account/driver_card.dart';
import 'package:geo_ad/account/edit_account_screen.dart';
import 'package:geo_ad/account/my_spot_card.dart';
import 'package:geo_ad/seller/saved_places_screen.dart';
import 'package:geo_ad/account/start_selling_card.dart';
import 'package:geo_ad/shared/branch_runner.dart';
import 'package:geo_ad/home_screen.dart';
import 'package:geo_ad/seller/my_products_screen.dart';
import 'package:geo_ad/seller/sales_stats_screen.dart';
import 'package:geo_ad/stores/store_rating_card.dart';
import 'package:geo_ad/orders/order_status.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _db = Supabase.instance.client;
  late Future<Map<String, dynamic>> _profile = _loadProfile();
  int _spotVersion = 0; // bumped to reload MySpotCard after أماكني المحفوظة

  // قراءة بيانات الحساب: لعرض حقل إضافي أضف اسمه داخل select
  // has_spot: an individual who started selling (he has a spot). Only read, never created here.
  Future<Map<String, dynamic>> _loadProfile() async {
    final myId = _db.auth.currentUser!.id;
    final profile = await _db
        .from('profiles')
        .select('name, phone, email, is_business, business_name, business_logo')
        .eq('id', myId)
        .single();
    // Stores have many branches; only an individual can have a spot.
    if (profile['is_business'] == true) {
      profile['has_spot'] = false;
      return profile;
    }
    final spots = await _db.from('locations').select('id').eq('owner', myId);
    profile['has_spot'] = spots.isNotEmpty;
    // A branch's number only runs that branch: no "ابدأ البيع".
    profile['is_runner'] = spots.isEmpty && await isBranchRunner();
    return profile;
  }

  // Opens "تعديل الحساب". After a save, reloads the card and says so.
  Future<void> _editAccount(Map<String, dynamic> profile) async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditAccountScreen(profile: profile)),
    );
    if (!mounted) return;
    // Always reload, so a saved name shows at once.
    setState(() => _profile = _loadProfile());
    if (saved != true) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('تم حفظ التغييرات')));
  }

  // "حذف الحساب": asks first; the database refuses while an order is open
  // (see delete_my_account). Then signs out, and main.dart shows sign in.
  Future<void> _deleteAccount() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الحساب'),
        content: const Text(
          'سيُحذف حسابك وكل بياناته (إعلاناتك ومنتجاتك وفروعك ومحادثاتك) '
          'ولا يمكن استرجاعه. هل أنت متأكد؟',
        ),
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
    if (yes != true) return;
    try {
      await _db.rpc('delete_my_account');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '$e'.contains('open_orders')
                  ? 'لا يمكن حذف الحساب وعندك طلبات جارية'
                  : 'تعذّر حذف الحساب',
            ),
          ),
        );
      return;
    }
    // The sign-in is gone on the server; only clear it on this phone.
    try {
      await _db.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('حسابي'), centerTitle: true),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _profile,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('حدث خطأ: ${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final name = snapshot.data!['name'] as String;
          final phone = snapshot.data!['phone'] as String;
          final isBusiness = snapshot.data!['is_business'] as bool;
          final businessName = snapshot.data!['business_name'] as String?;
          final logo = snapshot.data!['business_logo'] as String?;
          final hasSpot = snapshot.data!['has_spot'] as bool;
          final isRunner = snapshot.data!['is_runner'] == true;
          final theme = Theme.of(context);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // My card: tap it (or the button) to edit the account.
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _editAccount(snapshot.data!),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.all(32),
                    child: Column(
                      children: [
                        // My photo or store logo, else an icon.
                        CircleAvatar(
                          radius: 36,
                          backgroundImage: logo != null
                              ? NetworkImage(imageUrl(logo))
                              : null,
                          child: logo != null
                              ? null
                              : Icon(
                                  isBusiness ? Icons.storefront : Icons.person,
                                  size: 36,
                                ),
                        ),
                        const SizedBox(height: 12),
                        Text(name, style: theme.textTheme.titleLarge),
                        if (isBusiness && businessName != null)
                          Text(
                            businessName,
                            style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        Text(phone),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('تعديل الحساب'),
                            onPressed: () => _editAccount(snapshot.data!),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Shows only for people who drive a mobile branch. A store drives
              // its own branch; an individual's own spot is shown below instead.
              DriverCard(phone: phone, includeOwnBranch: isBusiness),
              // Selling: stores, and individuals who started selling.
              // An individual who has not started yet sees the invite.
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!isBusiness && !hasSpot && !isRunner) ...[
                      const SizedBox(height: 8),
                      StartSellingCard(
                        onStarted: () =>
                            setState(() => snapshot.data!['has_spot'] = true),
                      ),
                    ],
                    if (isBusiness || hasSpot) ...[
                      const SizedBox(height: 8),
                      // An individual's one selling spot, at the top.
                      if (hasSpot) MySpotCard(key: ValueKey(_spotVersion)),
                      const BalanceCard(),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.insights),
                          title: const Text('إحصائيات المبيعات'),
                          subtitle: const Text(
                            'مبيعاتك وأفضل أيامك وأوقاتك ومنتجاتك',
                          ),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SalesStatsScreen(),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // What customers rated my store, the same card as my store page.
                      const Padding(
                        padding: EdgeInsets.fromLTRB(4, 8, 4, 8),
                        child: Text(
                          'تقييماتي',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      StoreRatingCard(storeId: _db.auth.currentUser!.id),
                      const SizedBox(height: 8),
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.inventory_2),
                          title: const Text('منتجاتي'),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const MyProductsScreen(),
                            ),
                          ),
                        ),
                      ),
                      // An individual's private places; MySpotCard reloads after.
                      if (hasSpot)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.bookmark_outline),
                            title: const Text('أماكني المحفوظة'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const SavedPlacesScreen(),
                                ),
                              );
                              if (mounted) setState(() => _spotVersion++);
                            },
                          ),
                        ),
                      // Individuals have no branches, only their one spot.
                      if (isBusiness)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.storefront),
                            title: const Text('فروعي'),
                            trailing: const Icon(Icons.chevron_left),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const BranchesScreen(),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('تسجيل الخروج'),
                // main.dart hears the sign out and shows the sign in screen.
                onPressed: () => _db.auth.signOut(),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.delete_forever_outlined),
                label: const Text('حذف الحساب'),
                onPressed: _deleteAccount,
              ),
            ],
          );
        },
      ),
    );
  }
}

// "رصيدي": the store's balance (money released to it at handover) and the
// money still held for it. Summed from the orders of my branches, so it
// can never go out of sync. Reloads each time "حسابي" is opened.
class BalanceCard extends StatefulWidget {
  const BalanceCard({super.key});

  @override
  State<BalanceCard> createState() => _BalanceCardState();
}

class _BalanceCardState extends State<BalanceCard> {
  final _db = Supabase.instance.client;
  List _orders = [];

  @override
  void initState() {
    super.initState();
    loadBalance();
    homeTab.addListener(onTabChanged);
  }

  @override
  void dispose() {
    homeTab.removeListener(onTabChanged);
    super.dispose();
  }

  // Opening "حسابي" (tab 0) reloads the balance.
  void onTabChanged() {
    if (homeTab.value == 0) loadBalance();
  }

  // My branches' orders that are paid or handed over. Orders where I am
  // the customer are left out.
  Future<void> loadBalance() async {
    try {
      final rows = await _db
          .from('orders')
          .select('total, escrow')
          .neq('customer', _db.auth.currentUser!.id)
          .inFilter('escrow', ['held', 'released']);
      if (!mounted) return;
      setState(() => _orders = rows);
    } catch (_) {
      // Keep the last numbers; the next opening tries again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final held = escrowSum(_orders, 'held');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('رصيدي'),
            Text(
              arabicPrice(escrowSum(_orders, 'released')),
              style: theme.textTheme.headlineMedium,
            ),
            if (held > 0)
              Text(
                'محجوز لك ${arabicPrice(held)}، يصلك بعد التسليم',
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }
}
