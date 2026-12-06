import 'package:flutter/material.dart';

import 'package:geo_ad/shared/logo_field.dart';

const String _nameTitle = 'إكمال التسجيل';
const String _nameHeading = 'ما اسمك؟';
const String _nameBody =
    'يظهر اسمك للمشترين في إعلاناتك، إلا في حساب المتجر فيظهر اسم النشاط التجاري.';
const String _nameLabel = 'الاسم';
const String _accountTypeLabel = 'نوع الحساب';
const String _accountTypeIndividual = 'فرد';
const String _accountTypeStore = 'متجر';
const String _accountTypeHint = 'لا يمكنك تغيير نوع الحساب لاحقا';
const String _saveButton = 'حفظ';
const String _businessNameLabel = 'اسم النشاط';

const String _invalidNameError = 'الاسم يجب أن يكون من حرفان إلى 40 حرف';
const String _invalidBusinessNameError = 'اسم النشاط يجب أن يكون من حرفين إلى 50 حرف';
const String _accountTypeRequiredError = 'اختر نوع الحساب';

enum _AccountType { individual, store }

class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key, required this.onSaved});

  final VoidCallback onSaved;

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _businessName = TextEditingController();

  _AccountType? _type;
  PickedLogo? _logo;

  String? _nameError;
  String? _typeError;
  String? _businessNameError;

  bool _preparingLogo = false;
  bool _saving = false;

  bool get _isStore => _type == _AccountType.store;
  bool get _busy => _saving || _preparingLogo;

  @override
  void dispose() {
    _name.dispose();
    _businessName.dispose();
    super.dispose();
  }

  // Opens the gallery; a usable image becomes the logo shown in the form.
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

  Future<void> _submit() async {
    if (_busy) return;

    final String trimmedName = _name.text.trim();
    final int nameLength = trimmedName.runes.length;
    final String? nameError = nameLength < 2 || nameLength > 40
        ? _invalidNameError
        : null;
    final String? typeError = _type == null ? _accountTypeRequiredError : null;

    final String trimmedBusinessName = _businessName.text.trim();
    final int businessNameLength = trimmedBusinessName.runes.length;
    final String? businessNameError = _isStore &&
            (businessNameLength < 2 || businessNameLength > 50)
        ? _invalidBusinessNameError
        : null;

    setState(() {
      _nameError = nameError;
      _typeError = typeError;
      _businessNameError = businessNameError;
    });
    if (nameError != null || typeError != null || businessNameError != null) {
      return;
    }

    setState(() => _saving = true);
    try {
      // The logo steps (upload, update, clean up) live in saveLogo.
      await saveLogo(
        values: <String, dynamic>{
          'name': trimmedName,
          'is_business': _isStore,
          if (_isStore) 'business_name': trimmedBusinessName,
        },
        logo: _isStore ? _logo : null,
      );
      if (!mounted) return;
      widget.onSaved();
    } catch (error) {
      _showError(saveErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    final TextTheme textTheme = theme.textTheme;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        title: const Text(_nameTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(_nameHeading, style: textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(_nameBody, style: textTheme.bodyMedium),
              const SizedBox(height: 24),
              TextField(
                controller: _name,
                autofocus: true,
                enabled: !_busy,
                keyboardType: TextInputType.name,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: _nameLabel,
                  errorText: _nameError,
                ),
                onChanged: (_) {
                  if (_nameError != null) {
                    setState(() => _nameError = null);
                  }
                },
              ),
              const SizedBox(height: 24),
              Text(_accountTypeLabel, style: textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<_AccountType>(
                segments: const <ButtonSegment<_AccountType>>[
                  ButtonSegment<_AccountType>(
                    value: _AccountType.individual,
                    icon: Icon(Icons.person_outline),
                    label: Text(_accountTypeIndividual),
                  ),
                  ButtonSegment<_AccountType>(
                    value: _AccountType.store,
                    icon: Icon(Icons.storefront_outlined),
                    label: Text(_accountTypeStore),
                  ),
                ],
                selected: _type == null
                    ? const <_AccountType>{}
                    : <_AccountType>{_type!},
                emptySelectionAllowed: true,
                onSelectionChanged: _busy
                    ? null
                    : (Set<_AccountType> selected) => setState(() {
                          _type = selected.isEmpty ? _type : selected.single;
                          _typeError = null;
                        }),
              ),
              const SizedBox(height: 8),
              Text(
                _typeError ?? _accountTypeHint,
                style: textTheme.bodySmall?.copyWith(
                  color: _typeError == null
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                ),
              ),
              if (_isStore) ...<Widget>[
                const SizedBox(height: 24),
                TextField(
                  controller: _businessName,
                  enabled: !_busy,
                  maxLength: 50,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: _businessNameLabel,
                    errorText: _businessNameError,
                  ),
                  onChanged: (_) {
                    if (_businessNameError != null) {
                      setState(() => _businessNameError = null);
                    }
                  },
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                LogoField(
                  logo: _logo,
                  preparing: _preparingLogo,
                  enabled: !_busy,
                  onPick: _pickLogo,
                  onRemove: () => setState(() => _logo = null),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _saving
                    ? Semantics(
                        label: _saveButton,
                        child: const SizedBox.square(
                          dimension: 24,
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : const Text(_saveButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
