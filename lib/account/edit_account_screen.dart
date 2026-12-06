import 'package:flutter/material.dart';

import 'package:geo_ad/shared/ad_row.dart';
import 'package:geo_ad/shared/logo_field.dart';

const String _title = 'تعديل الحساب';
const String _nameLabel = 'الاسم';
const String _businessNameLabel = 'اسم النشاط';
const String _phoneLabel = 'رقم الجوال';
const String _phoneHint = 'رقم الجوال هو طريقة دخولك ولا يمكن تغييره';
const String _typeLabel = 'نوع الحساب';
const String _typeIndividual = 'فرد';
const String _typeStore = 'متجر';
const String _typeHint = 'لا يمكن تغيير نوع الحساب';
const String _saveButton = 'حفظ التغييرات';
const String _discardTitle = 'تجاهل التغييرات؟';
const String _discardBody = 'لم تحفظ تعديلاتك بعد، ستضيع إذا خرجت الآن.';
const String _discardYes = 'تجاهل';
const String _discardNo = 'متابعة التعديل';

const String _invalidNameError = 'الاسم يجب أن يكون من حرفان إلى 40 حرف';
const String _invalidBusinessNameError =
    'اسم النشاط يجب أن يكون من حرفين إلى 50 حرف';

// "تعديل الحساب": change my name and my photo (a store: its name and logo).
// The phone and the account type are shown locked. It gets the profile
// that "حسابي" already loaded, and closes with true after a save.
class EditAccountScreen extends StatefulWidget {
  const EditAccountScreen({super.key, required this.profile});

  // name, phone, is_business, business_name, business_logo
  final Map<String, dynamic> profile;

  @override
  State<EditAccountScreen> createState() => _EditAccountScreenState();
}

class _EditAccountScreenState extends State<EditAccountScreen> {
  late final String _initialName = widget.profile['name'] as String? ?? '';
  late final String _initialBusinessName =
      widget.profile['business_name'] as String? ?? '';
  late final String? _savedLogo = widget.profile['business_logo'] as String?;
  late final bool _isStore = widget.profile['is_business'] as bool? ?? false;

  late final TextEditingController _name = TextEditingController(
    text: _initialName,
  );
  late final TextEditingController _businessName = TextEditingController(
    text: _initialBusinessName,
  );

  PickedLogo? _logo; // a new logo, not saved yet
  bool _logoRemoved = false; // "إزالة الشعار" was pressed

  String? _nameError;
  String? _businessNameError;

  bool _preparingLogo = false;
  bool _saving = false;

  bool get _busy => _saving || _preparingLogo;

  // The saved logo, unless the person removed it in this screen.
  String? get _shownLogoUrl =>
      _logoRemoved || _savedLogo == null ? null : imageUrl(_savedLogo);

  // True when something differs from what is saved; only then can you save.
  bool get _changed =>
      _name.text.trim() != _initialName ||
      (_isStore && _businessName.text.trim() != _initialBusinessName) ||
      _logo != null ||
      (_logoRemoved && _savedLogo != null);

  @override
  void dispose() {
    _name.dispose();
    _businessName.dispose();
    super.dispose();
  }

  // Opens the gallery; a usable image replaces the logo in the preview.
  Future<void> _pickLogo() async {
    if (_busy) return;
    setState(() => _preparingLogo = true);
    final PickedLogo? picked = await pickLogo(_showError);
    if (!mounted) return;
    setState(() {
      _preparingLogo = false;
      if (picked != null) _logo = picked;
    });
  }

  // Clears both a newly picked logo and the saved one (saved on "حفظ").
  void _removeLogo() {
    setState(() {
      _logo = null;
      _logoRemoved = true;
    });
  }

  // Checks the fields, saves, and closes the screen with true.
  Future<void> _save() async {
    if (_busy || !_changed) return;
    FocusScope.of(context).unfocus();

    final String name = _name.text.trim();
    final String businessName = _businessName.text.trim();
    final int nameLength = name.runes.length;
    final int businessNameLength = businessName.runes.length;
    setState(() {
      _nameError =
          nameLength < 2 || nameLength > 40 ? _invalidNameError : null;
      _businessNameError =
          _isStore && (businessNameLength < 2 || businessNameLength > 50)
              ? _invalidBusinessNameError
              : null;
    });
    if (_nameError != null || _businessNameError != null) return;

    setState(() => _saving = true);
    try {
      await saveLogo(
        values: <String, dynamic>{
          'name': name,
          if (_isStore) 'business_name': businessName,
        },
        logo: _logo,
        remove: _logo == null && _logoRemoved,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      _showError(saveErrorMessage(error));
      if (mounted) setState(() => _saving = false);
    }
  }

  // Asks before leaving with unsaved changes; leaves if the person agrees.
  Future<void> _confirmLeave() async {
    final bool? discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(_discardTitle),
        content: const Text(_discardBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(_discardNo),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(_discardYes),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return PopScope(
      // Leaving freely only when nothing changed; never while saving.
      canPop: !_changed && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text(_title), centerTitle: true),
        body: GestureDetector(
          // A tap outside the fields closes the keyboard.
          onTap: () => FocusScope.of(context).unfocus(),
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: <Widget>[
                TextField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 40,
                  keyboardType: TextInputType.name,
                  textInputAction:
                      _isStore ? TextInputAction.next : TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: _nameLabel,
                    errorText: _nameError,
                  ),
                  onChanged: (_) => setState(() => _nameError = null),
                  onSubmitted: _isStore ? null : (_) => _save(),
                ),
                if (_isStore) ...<Widget>[
                  const SizedBox(height: 8),
                  TextField(
                    controller: _businessName,
                    enabled: !_busy,
                    maxLength: 50,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: _businessNameLabel,
                      errorText: _businessNameError,
                    ),
                    onChanged: (_) => setState(() => _businessNameError = null),
                    onSubmitted: (_) => _save(),
                  ),
                ],
                const SizedBox(height: 16),
                // A store's logo, or a personal account's photo (both are
                // kept in business_logo; the stores view shows stores only).
                LogoField(
                  logo: _logo,
                  url: _shownLogoUrl,
                  person: !_isStore,
                  preparing: _preparingLogo,
                  enabled: !_busy,
                  onPick: _pickLogo,
                  onRemove: _removeLogo,
                ),
                const SizedBox(height: 16),
                _LockedField(
                  label: _phoneLabel,
                  value: widget.profile['phone'] as String? ?? '',
                  hint: _phoneHint,
                ),
                const SizedBox(height: 16),
                _LockedField(
                  label: _typeLabel,
                  value: _isStore ? _typeStore : _typeIndividual,
                  hint: _typeHint,
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: _busy || !_changed ? null : _save,
                  child: _saving
                      ? SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(
                            color: theme.colorScheme.onPrimary,
                          ),
                        )
                      : const Text(_saveButton),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// A value you can see but not change: looks like a text field, with a
// lock icon and a line saying why it is locked.
class _LockedField extends StatelessWidget {
  const _LockedField({
    required this.label,
    required this.value,
    required this.hint,
  });

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        helperText: hint,
        suffixIcon: const Icon(Icons.lock_outline),
        enabled: false,
      ),
      child: Text(value),
    );
  }
}
