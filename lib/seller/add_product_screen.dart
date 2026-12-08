import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geo_ad/seller/my_spot.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:geo_ad/shared/branch_status.dart';
import 'package:geo_ad/shared/category_request_sheet.dart';

// نفس الشاشة للإضافة والتعديل: إذا أرسلنا product تفتح للتعديل
class AddProductScreen extends StatefulWidget {
  const AddProductScreen({super.key, this.product});

  final Map<String, dynamic>? product; // null = إضافة منتج جديد

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _db = Supabase.instance.client;
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _price = TextEditingController();

  bool _isService = false;
  bool _saving = false;
  int? _mainId; // القسم الرئيسي المختار، مثل "إلكترونيات وأجهزة"
  int? _categoryId; // القسم الفرعي المختار، مثل "جوالات"
  Uint8List? _imageBytes; // الصورة الجديدة المختارة قبل رفعها
  String? _oldImagePath; // صورة المنتج الحالية (في التعديل فقط)
  List<Map<String, dynamic>> _categories = []; // كل الأقسام: الرئيسية والفرعية
  List<Map<String, dynamic>> _branches = []; // فروع البائع
  bool _isIndividual = false; // an individual seller: one spot, no branch names
  // الخدمة: متوفرة في كل الفروع أو في فروع مختارة
  bool _allBranches = true;
  final Set<int> _branchIds = {};
  // المنتج: عدد القطع في كل فرع (رقم الفرع ← حقل العدد)
  final Map<int, int> _oldQty = {}; // الأعداد المحفوظة قبل التعديل
  final Map<int, TextEditingController> _branchQty = {};
  bool _showBranchError = false;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _loadBranches();
    // في التعديل: نعبّي الحقول ببيانات المنتج
    final p = widget.product;
    if (p != null) {
      _name.text = p['name'];
      _price.text = '${p['price']}';
      _isService = p['is_service'];
      _categoryId = p['category_id'];
      _oldImagePath = p['image_path'];
      for (final row in p['product_locations']) {
        _branchIds.add(row['location_id']);
      }
      // stock تجهّزه شاشة منتجاتي، وفيه آخر الأعداد بعد ضغطات + و −
      _oldQty.addAll(p['stock']);
      _allBranches = _branchIds.isEmpty; // لا صفوف = كل الفروع
    }
  }

  // نحمّل كل الأقسام. في التعديل نختار القسم الرئيسي لقسم المنتج الفرعي.
  Future<void> _loadCategories() async {
    final rows = await _db
        .from('categories')
        .select()
        .order('sort_order')
        .order('id'); // "أخرى" last
    setState(() {
      _categories = rows;
      for (final c in rows) {
        if (c['id'] == _categoryId) _mainId = c['parent_id'];
      }
    });
  }

  // فروع البائع لاختيار أين يتوفر المنتج
  // An individual gets his two spots here (live and place). He has one
  // count for both, saved on the first spot (the database copies it).
  Future<void> _loadBranches() async {
    final myId = _db.auth.currentUser!.id;
    final profile = await _db
        .from('profiles')
        .select('is_business')
        .eq('id', myId)
        .single();
    if (profile['is_business'] != true) await getMySpot();
    final rows = await _db
        .from('locations')
        .select('id, name, driver_phone')
        .eq('owner', myId)
        .isFilter('deleted_at', null)
        .order('created_at');
    if (!mounted) return;
    setState(() {
      _branches = rows;
      _isIndividual = profile['is_business'] != true;
      for (final b in rows) {
        _branchQty[b['id']] = TextEditingController(
          text: '${_oldQty[b['id']] ?? 0}',
        );
      }
    });
  }

  Future<void> _pickImage() async {
    // نسأل: من الاستوديو أو من الكاميرا
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('اختيار من الاستوديو'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    // تصغير الصورة حتى يكون الرفع سريعاً
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1200,
      imageQuality: 75,
    );
    if (file != null) {
      final bytes = await file.readAsBytes();
      setState(() => _imageBytes = bytes);
    }
  }

  Future<void> _save() async {
    final fieldsOk = _formKey.currentState!.validate();
    setState(
      () =>
          _showBranchError = _isService && !_allBranches && _branchIds.isEmpty,
    );
    if (!fieldsOk || _showBranchError) return;
    setState(() => _saving = true);
    try {
      // 1) رفع الصورة الجديدة داخل مجلد باسم البائع
      String? imagePath = _oldImagePath;
      if (_imageBytes != null) {
        imagePath =
            '${_db.auth.currentUser!.id}/${DateTime.now().millisecondsSinceEpoch}.jpg';
        await _db.storage.from('images').uploadBinary(imagePath, _imageBytes!);
      }
      // 2) حفظ المنتج: إضافة جديد أو تعديل الموجود
      final data = {
        'name': _name.text.trim(),
        'price': num.parse(typedNumber(_price.text)),
        'category_id': _categoryId,
        'is_service': _isService,
        'quantity': null, // العدد صار لكل فرع في product_locations
        'image_path': imagePath,
      };
      int productId;
      if (widget.product == null) {
        final row = await _db
            .from('products')
            .insert(data)
            .select('id')
            .single();
        productId = row['id'];
      } else {
        productId = widget.product!['id'];
        await _db.from('products').update(data).eq('id', productId);
        // 3) إذا تغيّرت الصورة نحذف القديمة
        if (_imageBytes != null && _oldImagePath != null) {
          await _db.storage.from('images').remove([_oldImagePath!]);
        }
      }
      // 4) الفروع: نحذف القديم ونكتب الجديد
      await _db.from('product_locations').delete().eq('product_id', productId);
      final rows = [
        // المنتج: صف لكل فرع مع عدد القطع فيه
        // An individual: one count, on his first spot only; the database
        // copies it to his other spot.
        if (!_isService)
          for (final b in _isIndividual ? _branches.take(1) : _branches)
            {
              'product_id': productId,
              'location_id': b['id'],
              'quantity': int.parse(typedNumber(_branchQty[b['id']]!.text)),
            },
        // الخدمة: الفروع المختارة فقط (لا صفوف = كل الفروع)
        if (_isService && !_allBranches)
          for (final id in _branchIds)
            {'product_id': productId, 'location_id': id},
      ];
      if (rows.isNotEmpty) {
        await _db.from('product_locations').insert(rows);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _saving = false);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('تعذّر الحفظ: $e')));
      }
    }
  }

  // شكل الحقل: إطار حوله وعنوان
  InputDecoration _box(String label, {String? suffix}) => InputDecoration(
    labelText: label,
    suffixText: suffix,
    border: const OutlineInputBorder(),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 16);
    // الصورة المعروضة: الجديدة إن وجدت، وإلا صورة المنتج الحالية
    final ImageProvider? image = _imageBytes != null
        ? MemoryImage(_imageBytes!)
        : _oldImagePath != null
        ? NetworkImage(_db.storage.from('images').getPublicUrl(_oldImagePath!))
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.product == null ? 'إضافة منتج' : 'تعديل المنتج'),
        centerTitle: true,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // مكان الصورة: اضغط لاختيار صورة أو تغييرها
            InkWell(
              onTap: _saving ? null : _pickImage,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                height: 200,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                  image: image == null
                      ? null
                      : DecorationImage(image: image, fit: BoxFit.cover),
                ),
                child: image != null
                    ? Align(
                        alignment: AlignmentDirectional.bottomEnd,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: FilledButton.tonalIcon(
                            onPressed: _saving ? null : _pickImage,
                            icon: const Icon(Icons.edit),
                            label: const Text('تغيير'),
                          ),
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add_a_photo_outlined,
                            size: 48,
                            color: colors.primary,
                          ),
                          const SizedBox(height: 8),
                          const Text('أضف صورة'),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 20),
            // منتج أو خدمة
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('منتج'),
                  icon: Icon(Icons.inventory_2_outlined),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('خدمة'),
                  icon: Icon(Icons.handyman_outlined),
                ),
              ],
              selected: {_isService},
              // منتج وخدمة لكل واحد أقسامه، فنختار القسم من جديد
              onSelectionChanged: (s) => setState(() {
                _isService = s.first;
                _mainId = null;
                _categoryId = null;
              }),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _name,
              decoration: _box('الاسم'),
              textInputAction: TextInputAction.next,
              validator: (v) => v!.trim().isEmpty ? 'اكتب الاسم' : null,
            ),
            gap,
            TextFormField(
              controller: _price,
              decoration: _box('السعر', suffix: 'ر.س'),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) => (num.tryParse(typedNumber(v!)) ?? -1) < 0
                  ? 'اكتب سعراً صحيحاً'
                  : null,
            ),
            gap,
            // ١) القسم الرئيسي
            DropdownButtonFormField<int>(
              // يُبنى من جديد بعد تحميل الأقسام حتى يظهر قسم المنتج
              key: ValueKey('$_isService-${_categories.length}'),
              initialValue: _mainId,
              isExpanded: true,
              decoration: _box('القسم'),
              items: [
                for (final c in _categories)
                  if (c['parent_id'] == null && c['is_service'] == _isService)
                    DropdownMenuItem(
                      value: c['id'] as int,
                      child: Text(c['name'] as String),
                    ),
              ],
              // قسم رئيسي جديد = نختار القسم الفرعي من جديد
              onChanged: (v) => setState(() {
                _mainId = v;
                _categoryId = null;
              }),
              validator: (v) => v == null ? 'اختر القسم' : null,
            ),
            // ٢) القسم الفرعي: يظهر بعد اختيار القسم الرئيسي، وفيه أقسامه فقط
            if (_mainId != null) ...[
              gap,
              DropdownButtonFormField<int>(
                key: ValueKey('$_mainId-${_categories.length}'),
                initialValue: _categoryId,
                isExpanded: true,
                decoration: _box('القسم الفرعي'),
                items: [
                  for (final c in _categories)
                    if (c['parent_id'] == _mainId)
                      DropdownMenuItem(
                        value: c['id'] as int,
                        child: Text(c['name'] as String),
                      ),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
                validator: (v) => v == null ? 'اختر القسم الفرعي' : null,
              ),
            ],
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => showCategoryRequestSheet(
                  context,
                  categories: _categories,
                  isService: _isService,
                ),
                child: const Text('ما لقيت القسم؟ اطلب إضافته'),
              ),
            ),
            // المنتج: عدد القطع في كل فرع
            if (!_isService) ...[
              const SizedBox(height: 20),
              Text(
                _isIndividual ? 'عدد القطع' : 'عدد القطع في كل فرع',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (_branches.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('أضف فرعاً من حسابي لتحديد عدد القطع'),
                ),
              for (final b in _isIndividual ? _branches.take(1) : _branches)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(
                    children: [
                      // Individuals: one count for both spots.
                      Expanded(
                        child: Text(
                          _isIndividual ? 'معك في الموقعين' : b['name'] ?? '',
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextFormField(
                          controller: _branchQty[b['id']],
                          decoration: _box('العدد'),
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          validator: (v) =>
                              (int.tryParse(typedNumber(v!)) ?? -1) < 0
                              ? 'عدد غير صحيح'
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            // الخدمة: أين تتوفر (يظهر فقط إذا كان للبائع فروع)
            // An individual's service is at both his spots.
            if (_isService && _branches.isNotEmpty && !_isIndividual) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('متوفر في كل الفروع'),
                value: _allBranches,
                onChanged: (v) => setState(() {
                  _allBranches = v;
                  _showBranchError = false;
                }),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                child: _allBranches
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final b in _branches)
                                FilterChip(
                                  label: Text(b['name'] ?? ''),
                                  selected: _branchIds.contains(b['id']),
                                  onSelected: (on) => setState(() {
                                    if (on) {
                                      _branchIds.add(b['id']);
                                    } else {
                                      _branchIds.remove(b['id']);
                                    }
                                    _showBranchError = false;
                                  }),
                                ),
                            ],
                          ),
                          if (_showBranchError)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'اختر فرعاً واحداً على الأقل',
                                style: TextStyle(color: colors.error),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
            const SizedBox(height: 28),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: _saving
                  ? const SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }
}
