import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// "ما لقيت التصنيف؟": any user asks the admin to add a category.
// Either a sub-category under a main one, or a new main category with a
// few sub-categories. The admin approves or rejects it.
Future<void> showCategoryRequestSheet(
  BuildContext context, {
  required List categories, // all rows of the categories table
  required bool isService,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        _CategoryRequestSheet(categories: categories, isService: isService),
  );
}

class _CategoryRequestSheet extends StatefulWidget {
  const _CategoryRequestSheet({
    required this.categories,
    required this.isService,
  });

  final List categories;
  final bool isService;

  @override
  State<_CategoryRequestSheet> createState() => _CategoryRequestSheetState();
}

class _CategoryRequestSheetState extends State<_CategoryRequestSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _subs = TextEditingController(); // "فرع، فرع، فرع"
  late bool _isService = widget.isService;
  int? _parentId; // null = a new main category
  bool _sending = false;

  @override
  void dispose() {
    _name.dispose();
    _subs.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _sending = true);
    // "أ، ب, ج" → ['أ', 'ب', 'ج']
    final subNames = [
      for (final s in _subs.text.split(RegExp('[،,]')))
        if (s.trim().isNotEmpty) s.trim(),
    ];
    try {
      await Supabase.instance.client.from('category_requests').insert({
        'name': _name.text.trim(),
        'is_service': _isService,
        'parent_id': _parentId,
        // the table takes 10 at most
        'sub_names': _parentId == null ? subNames.take(10).toList() : [],
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('وصل طلبك، بنراجعه قريب')));
    } catch (_) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تعذر إرسال الطلب')));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return Padding(
      // stays above the keyboard
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            children: [
              Text(
                'اطلب إضافة تصنيف',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              gap,
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('منتجات')),
                  ButtonSegment(value: true, label: Text('خدمات')),
                ],
                selected: {_isService},
                // the main categories differ, so the choice starts again
                onSelectionChanged: (s) => setState(() {
                  _isService = s.first;
                  _parentId = null;
                }),
              ),
              gap,
              DropdownButtonFormField<int?>(
                key: ValueKey(_isService),
                initialValue: _parentId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'تحت أي قسم؟',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('قسم رئيسي جديد'),
                  ),
                  for (final c in widget.categories)
                    if (c['parent_id'] == null && c['is_service'] == _isService)
                      DropdownMenuItem(
                        value: c['id'] as int,
                        child: Text(c['name']),
                      ),
                ],
                onChanged: (id) => setState(() => _parentId = id),
              ),
              gap,
              TextFormField(
                controller: _name,
                maxLength: 40,
                decoration: InputDecoration(
                  labelText: _parentId == null
                      ? 'اسم القسم الرئيسي'
                      : 'اسم القسم الفرعي',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => v!.trim().isEmpty ? 'اكتب الاسم' : null,
              ),
              if (_parentId == null) ...[
                const SizedBox(height: 8),
                TextFormField(
                  controller: _subs,
                  decoration: const InputDecoration(
                    labelText: 'أقسام فرعية (اختياري)',
                    hintText: 'افصل بينها بفاصلة، مثل: سباكة، كهرباء',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              gap,
              FilledButton(
                onPressed: _sending ? null : _send,
                child: const Text('إرسال الطلب'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
