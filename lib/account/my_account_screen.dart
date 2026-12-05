import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/seller/branches_screen.dart';
import 'package:geo_ad/account/driver_card.dart';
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
  // قراءة بيانات الحساب: لعرض حقل إضافي أضف اسمه داخل select
  late final Future<Map<String, dynamic>> _profile = _db
      .from('profiles')
      .select('name, phone, email, is_business')
      .eq('id', _db.auth.currentUser!.id)
      .single();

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

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsetsDirectional.all(32),
                  child: Column(
                    children: [
                      const CircleAvatar(
                        radius: 36,
                        child: Icon(Icons.person, size: 36),
                      ),
                      const SizedBox(height: 12),
                      Text(name, style: Theme.of(context).textTheme.titleLarge),
                      Text(phone),
                    ],
                  ),
                ),
              ),
              // Shows only for people who drive a mobile branch.
              DriverCard(phone: phone),
              // Products and branches are for store accounts only.
              if (isBusiness) ...[
                const SizedBox(height: 8),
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
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.storefront),
                    title: const Text('فروعي'),
                    trailing: const Icon(Icons.chevron_left),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BranchesScreen()),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              TextButton.icon(
                icon: const Icon(Icons.logout),
                label: const Text('تسجيل الخروج'),
                // main.dart hears the sign out and shows the sign in screen.
                onPressed: () => _db.auth.signOut(),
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
