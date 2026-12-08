import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/admin/admin_widgets.dart';
import 'package:geo_ad/orders/order_status.dart';

// التصنيفات: the users' pending requests (approve or reject), and the
// product and service categories, where the admin adds a main category
// or a sub-category under one. The database functions check is_admin().
class AdminCategoriesScreen extends StatefulWidget {
  const AdminCategoriesScreen({super.key});

  @override
  State<AdminCategoriesScreen> createState() => _AdminCategoriesScreenState();
}

class _AdminCategoriesScreenState extends State<AdminCategoriesScreen> {
  static const tabs = [
    ['requests', 'الطلبات'],
    ['products', 'المنتجات'],
    ['services', 'الخدمات'],
  ];

  final _db = Supabase.instance.client;
  List _categories = [];
  List _requests = []; // pending only
  String _tab = 'requests';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final categories = await _db
          .from('categories')
          .select()
          .order('sort_order')
          .order('id');
      final requests = await _db
          .from('category_requests')
          .select()
          .eq('status', 'pending')
          .order('created_at');
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _requests = requests;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  // Runs one admin function, shows the result, then reloads the lists.
  Future<void> run(
    String function,
    Map<String, dynamic> params,
    String done,
  ) async {
    setState(() => _busy = true);
    final error = await callOrderFunction(function, params);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error ?? done)));
    load();
  }

  // Asks for a name, then adds a main category (parent null) or a
  // sub-category under [parent].
  Future<void> addCategory(Map? parent) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          parent == null ? 'قسم رئيسي جديد' : 'قسم فرعي تحت ${parent['name']}',
        ),
        content: TextField(
          controller: name,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'الاسم'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('تراجع'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('إضافة'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await run('add_category', {
      'p_name': name.text.trim(),
      'p_parent': parent?['id'],
      'p_is_service': _tab == 'services',
    }, 'أُضيف القسم');
  }

  // The name of a main category, for a request under it.
  String nameOf(int id) {
    for (final c in _categories) {
      if (c['id'] == id) return c['name'];
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        ChipsRow(
          options: [
            for (final tab in tabs)
              tab[0] == 'requests' && _requests.isNotEmpty
                  ? [tab[0], '${tab[1]} (${_requests.length})']
                  : tab,
          ],
          selected: _tab,
          onSelected: (key) => setState(() => _tab = key),
        ),
        if (_busy) const LinearProgressIndicator(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: load,
            child: _tab == 'requests' ? requestsList() : categoriesList(),
          ),
        ),
      ],
    );
  }

  Widget requestsList() {
    if (_requests.isEmpty) {
      return const EmptyList(icon: Icons.category, text: 'لا توجد طلبات');
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        for (final r in _requests)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r['parent_id'] == null
                        ? r['name']
                        : '${nameOf(r['parent_id'])} › ${r['name']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '${r['is_service'] ? 'خدمات' : 'منتجات'} · '
                    '${r['parent_id'] == null ? 'قسم رئيسي جديد' : 'قسم فرعي'}',
                  ),
                  if ((r['sub_names'] as List).isNotEmpty)
                    Text('الفروع: ${(r['sub_names'] as List).join('، ')}'),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => run('reject_category_request', {
                                'p_request': r['id'],
                              }, 'رُفض الطلب'),
                        child: const Text('رفض'),
                      ),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () => run('approve_category_request', {
                                'p_request': r['id'],
                              }, 'أُضيف التصنيف'),
                        child: const Text('قبول'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  // Each main category of the open type, opening to its sub-categories.
  Widget categoriesList() {
    final isService = _tab == 'services';
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('إضافة قسم رئيسي'),
          onTap: _busy ? null : () => addCategory(null),
        ),
        for (final main in _categories)
          if (main['parent_id'] == null && main['is_service'] == isService)
            ExpansionTile(
              title: Text(main['name']),
              children: [
                for (final sub in _categories)
                  if (sub['parent_id'] == main['id'])
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsetsDirectional.only(
                        start: 32,
                      ),
                      title: Text(sub['name']),
                    ),
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsetsDirectional.only(start: 32),
                  leading: const Icon(Icons.add),
                  title: const Text('إضافة قسم فرعي'),
                  onTap: _busy ? null : () => addCategory(main),
                ),
              ],
            ),
      ],
    );
  }
}
