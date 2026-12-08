import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/admin/admin_ads_screen.dart';
import 'package:geo_ad/admin/admin_categories_screen.dart';
import 'package:geo_ad/admin/admin_disputes_screen.dart';
import 'package:geo_ad/admin/admin_orders_screen.dart';
import 'package:geo_ad/admin/admin_reports_screen.dart';
import 'package:geo_ad/admin/admin_users_screen.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';

// The admin's own home: six tabs, opens on التقارير. One app bar with
// the tab's title and sign out. Every 10 seconds it counts the open
// disputes for the red badge (the admin gets no banner).
class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  static const reportsTab = 0;
  static const ordersTab = 1;
  static const disputesTab = 2;
  static const titles = [
    'التقارير',
    'الطلبات',
    'النزاعات',
    'المستخدمون',
    'الإعلانات',
    'التصنيفات',
  ];

  final _db = Supabase.instance.client;
  int _tab = reportsTab;
  int _openDisputes = 0; // the red badge on النزاعات
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    countDisputes();
    _timer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => countDisputes(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // One count query: how many disputes are still open.
  Future<void> countDisputes() async {
    try {
      final result = await _db
          .from('disputes')
          .select('id')
          .eq('status', 'open')
          .count(CountOption.exact);
      if (!mounted) return;
      setState(() => _openDisputes = result.count);
    } catch (_) {
      // No connection: the next check tries again.
    }
  }

  // Asks first, then signs out (the gate in main.dart shows sign in).
  Future<void> signOut() async {
    final yes = await confirmAction(
      context,
      title: 'تسجيل الخروج؟',
      yes: 'تسجيل الخروج',
    );
    if (!yes) return;
    await _db.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_tab]),
        actions: [
          IconButton(
            tooltip: 'تسجيل الخروج',
            icon: const Icon(Icons.logout),
            onPressed: signOut,
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          AdminReportsScreen(
            isOpen: _tab == reportsTab,
            onOpenDisputes: () => setState(() => _tab = disputesTab),
          ),
          AdminOrdersScreen(isOpen: _tab == ordersTab),
          AdminDisputesScreen(
            isOpen: _tab == disputesTab,
            onChanged: countDisputes,
          ),
          const AdminUsersScreen(),
          const AdminAdsScreen(),
          const AdminCategoriesScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.bar_chart),
            label: 'التقارير',
          ),
          const NavigationDestination(
            icon: Icon(Icons.receipt_long),
            label: 'الطلبات',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _openDisputes > 0,
              label: Text(arabicDigits('$_openDisputes')),
              child: const Icon(Icons.gavel),
            ),
            label: 'النزاعات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.people),
            label: 'المستخدمون',
          ),
          const NavigationDestination(
            icon: Icon(Icons.campaign),
            label: 'الإعلانات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.category),
            label: 'التصنيفات',
          ),
        ],
      ),
    );
  }
}
