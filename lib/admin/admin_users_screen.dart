import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/orders/order_status.dart';

// المستخدمون: every account, with a search and four chips. The admin
// blocks or unblocks an account here (set_user_blocked in the database).
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  // Each chip: key, label, and the line when nothing matches.
  static const filters = [
    ['all', 'الكل', 'لا يوجد مستخدمون'],
    ['stores', 'المتاجر', 'لا توجد متاجر'],
    ['customers', 'العملاء', 'لا يوجد عملاء'],
    ['blocked', 'الموقوفون', 'لا يوجد موقوفون'],
  ];

  final _db = Supabase.instance.client;
  final _search = TextEditingController();
  List _users = [];
  Set<String> _blocked = {}; // ids of blocked accounts
  String _filter = 'all';
  String? _busyId; // the account whose button is busy now
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    loadUsers();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // Loads every profile (newest first) and the ids of blocked accounts.
  Future<void> loadUsers() async {
    try {
      final users = await _db
          .from('profiles')
          .select('id, name, phone, is_business, business_name, business_logo')
          .order('created_at', ascending: false);
      final blocked = await _db.from('blocked_users').select('user_id');
      if (!mounted) return;
      setState(() {
        _users = users;
        _blocked = {for (final row in blocked) row['user_id'] as String};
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

  // The accounts that pass the chip and the search (name, phone or store
  // name; Arabic digits work too).
  List shownUsers() {
    final wanted = latinDigits(_search.text.trim()).toLowerCase();
    final result = [];
    for (final user in _users) {
      final isStore = user['is_business'] == true;
      final isMe = user['id'] == _db.auth.currentUser!.id; // the admin
      if (_filter == 'stores' && !isStore) continue;
      if (_filter == 'customers' && (isStore || isMe)) continue;
      if (_filter == 'blocked' && !_blocked.contains(user['id'])) continue;
      final text = '${user['name']} ${user['phone']} ${user['business_name']}';
      if (!text.toLowerCase().contains(wanted)) continue;
      result.add(user);
    }
    return result;
  }

  // The line for an empty list: no search match, or the open chip's line.
  String emptyText() {
    if (_search.text.trim().isNotEmpty) return 'لا توجد نتائج للبحث';
    for (final filter in filters) {
      if (filter[0] == _filter) return filter[2];
    }
    return '';
  }

  // Blocks (after a confirm) or unblocks one account, then updates its row.
  Future<void> setBlocked(Map user, bool block) async {
    if (block) {
      final yes = await confirmAction(
        context,
        title: 'إيقاف حساب ${nameOf(user)}؟',
        message: 'لن يستطيع استخدام التطبيق، وستُخفى إعلاناته',
        yes: 'إيقاف',
        danger: true,
      );
      if (!yes || !mounted) return;
    }
    setState(() => _busyId = user['id']);
    final error = await callOrderFunction('set_user_blocked', {
      'p_user': user['id'],
      'p_block': block,
    });
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (error == null && block) _blocked.add(user['id']);
      if (error == null && !block) _blocked.remove(user['id']);
    });
    final done = block ? 'تم إيقاف الحساب' : 'أُلغي إيقاف الحساب';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? done)));
  }

  // The account's name, or a stand-in if it has none yet.
  String nameOf(Map user) {
    final String? name = user['name'];
    if (name == null || name.trim().isEmpty) return 'بدون اسم';
    return name;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final users = shownUsers();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو رقم الجوال',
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
            onRefresh: loadUsers,
            child: _failed && _users.isEmpty
                ? const EmptyList(
                    icon: Icons.cloud_off,
                    text: 'تعذّر تحميل المستخدمين، اسحب للتحديث',
                  )
                : users.isEmpty
                ? EmptyList(icon: Icons.people, text: emptyText())
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: users.length,
                    itemBuilder: (context, i) => userRow(users[i]),
                  ),
          ),
        ),
      ],
    );
  }

  // One account: logo or first letter, name (+ "موقوف"), phone and store
  // name, and the block button (none on my own row).
  Widget userRow(Map user) {
    final name = nameOf(user);
    final String? logo = user['business_logo'];
    final isBlocked = _blocked.contains(user['id']);
    final isMe = user['id'] == _db.auth.currentUser!.id;
    final details = [
      arabicDigits('${user['phone'] ?? ''}'),
      if (user['business_name'] != null) user['business_name'],
    ].join(' · ');
    return ListTile(
      leading: CircleAvatar(
        backgroundImage: logo != null ? NetworkImage(imageUrl(logo)) : null,
        child: logo == null ? Text(name.characters.first) : null,
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (isBlocked) ...[const SizedBox(width: 8), const RedLabel('موقوف')],
        ],
      ),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: isMe ? null : blockButton(user, isBlocked),
    );
  }

  // "إيقاف" (red) or "إلغاء الإيقاف"; a spinner while busy, and every
  // button is off while one is busy (no double tap).
  Widget blockButton(Map user, bool isBlocked) {
    if (_busyId == user['id']) return const SmallSpinner();
    final free = _busyId == null;
    if (isBlocked) {
      return TextButton(
        onPressed: free ? () => setBlocked(user, false) : null,
        child: const Text('إلغاء الإيقاف'),
      );
    }
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      onPressed: free ? () => setBlocked(user, true) : null,
      child: const Text('إيقاف'),
    );
  }
}
