import 'package:flutter/material.dart';

import '../../api/api_exception.dart';
import '../../app/feedtrack_ui.dart';
import '../../models/user.dart';

class CustomerProfileEditor extends StatefulWidget {
  const CustomerProfileEditor({
    required this.user,
    required this.save,
    super.key,
  });

  final User user;
  final Future<void> Function(Map<String, String>) save;

  @override
  State<CustomerProfileEditor> createState() => _CustomerProfileEditorState();
}

class _CustomerProfileEditorState extends State<CustomerProfileEditor> {
  final _form = GlobalKey<FormState>();
  final _values = <String, String>{};
  Map<String, List<String>> _errors = const {};
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    if (_saving || _form.currentState?.validate() != true) return;
    _form.currentState?.save();
    setState(() {
      _saving = true;
      _error = null;
      _errors = const {};
    });
    try {
      await widget.save(Map.of(_values));
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (error is ApiException) {
          _errors = error.validationErrors;
          _error = error.message;
        } else {
          _error = 'Unable to save the profile. Please try again.';
        }
      });
    }
  }

  Widget _field(
    String key,
    String label,
    String? initial,
    int max, {
    TextInputType input = TextInputType.text,
    bool required = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      initialValue: initial,
      enabled: !_saving,
      keyboardType: input,
      maxLines: key == 'address' ? 2 : 1,
      decoration: InputDecoration(
        labelText: label,
        errorText: _errors[key]?.firstOrNull,
        errorMaxLines: 3,
      ),
      onSaved: (value) => _values[key] = value?.trim() ?? '',
      onChanged: (_) {
        if (_errors.containsKey(key) || _error != null) {
          setState(() {
            _errors = Map.of(_errors)..remove(key);
            _error = null;
          });
        }
      },
      validator: (value) {
        final text = value?.trim() ?? '';
        if (required && text.isEmpty) return '$label is required.';
        if (text.length > max) return 'Use at most $max characters.';
        if (key == 'email' &&
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
          return 'Enter a valid email address.';
        }
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) => FeedTrackDetailDialog(
    title: const Text('Edit Profile'),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _field('first_name', 'First name', widget.user.firstName, 100),
          _field('last_name', 'Last name', widget.user.lastName, 100),
          _field(
            'business_name',
            'Business name (optional)',
            widget.user.businessName,
            255,
            required: false,
          ),
          _field(
            'email',
            'Email',
            widget.user.email,
            255,
            input: TextInputType.emailAddress,
          ),
          _field(
            'phone',
            'Phone',
            widget.user.phone,
            20,
            input: TextInputType.phone,
          ),
          _field(
            'address',
            'Address',
            widget.user.address,
            2000,
            input: TextInputType.streetAddress,
          ),
          if (_saving) const LinearProgressIndicator(),
          if (_error case final message?)
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: const Text('Save profile'),
      ),
    ],
  );
}
