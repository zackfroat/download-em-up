import 'package:flutter/material.dart';
import '../../../core/constants/colors.dart';
import '../../projects/services/project_repository.dart';
import '../models/subcontractor.dart';

/// [money] gives the amount as text, such as "12.50", so no sen are lost.
/// [decimal] gives a measurement as text, with up to one decimal place.
/// [multiChoice] gives a list of the chosen options, which may be empty.
enum FieldType { text, multiline, number, money, decimal, date, choice, multiChoice }

final moneyPattern = RegExp(r'^\d{1,10}(\.\d{1,2})?$');
final _decimalPattern = RegExp(r'^\d{1,4}(\.\d)?$');

class FormFieldSpec {
  final String key;
  final String label;
  final FieldType type;
  final bool isRequired;
  final Object? initial;

  /// Values and their labels, for [FieldType.choice] and [FieldType.multiChoice].
  final Map<Object, String> options;

  /// Offered while typing in a [FieldType.text] field. Other text is allowed.
  final List<String> suggestions;

  /// The longest text allowed.
  final int? maxLength;

  const FormFieldSpec(
    this.key,
    this.label, {
    this.type = FieldType.text,
    this.isRequired = true,
    this.initial,
    this.options = const {},
    this.suggestions = const [],
    this.maxLength,
  });
}

/// Shows a form for one record. [onSubmit] gets the values by field key, with
/// empty fields as null and dates as yyyy-mm-dd. Returns true once saved.
Future<bool> showRecordForm(
  BuildContext context, {
  required String title,
  required List<FormFieldSpec> fields,
  required Future<void> Function(DbRow values) onSubmit,
  String? note,
  String submitLabel = 'Save',
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RecordForm(title: title, note: note, fields: fields, submitLabel: submitLabel, onSubmit: onSubmit),
    ) ??
    false;

class _RecordForm extends StatefulWidget {
  final String title;
  final String? note;
  final List<FormFieldSpec> fields;
  final String submitLabel;
  final Future<void> Function(DbRow values) onSubmit;

  const _RecordForm({
    required this.title,
    required this.note,
    required this.fields,
    required this.submitLabel,
    required this.onSubmit,
  });

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _formKey = GlobalKey<FormState>();
  late final DbRow _values = {for (final f in widget.fields) f.key: f.initial};
  bool _isSaving = false;
  String? _error;

  Future<void> _submit() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await widget.onSubmit({..._values});
      if (mounted) Navigator.pop(context, true);
    } on ProjectException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _error = e.message;
      });
    }
  }

  Widget _field(FormFieldSpec f) {
    String? required(Object? v) => f.isRequired && v == null ? '${f.label} required' : null;
    final decoration = InputDecoration(labelText: f.isRequired ? f.label : '${f.label} (optional)');

    switch (f.type) {
      case FieldType.choice:
        return DropdownButtonFormField<Object>(
          initialValue: f.initial,
          isExpanded: true,
          decoration: decoration,
          items: [
            for (final o in f.options.entries) DropdownMenuItem(value: o.key, child: Text(o.value)),
          ],
          validator: required,
          onChanged: (v) => _values[f.key] = v,
        );
      case FieldType.multiChoice:
        final chosen = {...?(_values[f.key] as List?)};
        return InputDecorator(
          decoration: decoration,
          child: Column(
            children: [
              for (final o in f.options.entries)
                CheckboxListTile(
                  value: chosen.contains(o.key),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(o.value),
                  onChanged: (on) => setState(() {
                    on! ? chosen.add(o.key) : chosen.remove(o.key);
                    _values[f.key] = chosen.toList();
                  }),
                ),
            ],
          ),
        );
      case FieldType.date:
        return FormField<String>(
          initialValue: f.initial as String?,
          validator: required,
          builder: (state) => InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: state.value == null ? DateTime.now() : DateTime.parse(state.value!),
                firstDate: DateTime(2000),
                lastDate: DateTime(2100),
              );
              if (picked == null) return;
              final value = isoDate(picked);
              _values[f.key] = value;
              state.didChange(value);
            },
            child: InputDecorator(
              isEmpty: state.value == null,
              decoration: decoration.copyWith(
                errorText: state.errorText,
                suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
              ),
              child: state.value == null ? null : Text(formatDate(state.value)),
            ),
          ),
        );
      case FieldType.text when f.suggestions.isNotEmpty:
        return LayoutBuilder(
          builder: (context, box) => Autocomplete<String>(
            initialValue: TextEditingValue(text: f.initial?.toString() ?? ''),
            optionsBuilder: (value) {
              final typed = value.text.trim().toLowerCase();
              return f.suggestions.where((s) => s.toLowerCase().contains(typed) && s.toLowerCase() != typed);
            },
            optionsViewBuilder: (context, onSelected, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                color: Colors.white,
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: 200, maxWidth: box.maxWidth),
                  child: ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      for (final o in options) ListTile(dense: true, title: Text(o), onTap: () => onSelected(o)),
                    ],
                  ),
                ),
              ),
            ),
            onSelected: (v) => _values[f.key] = v,
            fieldViewBuilder: (context, controller, focus, _) => _textField(f, decoration, controller: controller, focus: focus),
          ),
        );
      case FieldType.text || FieldType.multiline || FieldType.number || FieldType.money || FieldType.decimal:
        return _textField(f, decoration);
    }
  }

  Widget _textField(FormFieldSpec f, InputDecoration decoration, {TextEditingController? controller, FocusNode? focus}) {
    return TextFormField(
      controller: controller,
      focusNode: focus,
      initialValue: controller == null ? f.initial?.toString() : null,
      maxLength: f.maxLength,
      maxLines: f.type == FieldType.multiline ? 3 : 1,
      keyboardType: switch (f.type) {
        FieldType.number => TextInputType.number,
        FieldType.money || FieldType.decimal => const TextInputType.numberWithOptions(decimal: true),
        _ => null,
      },
      decoration: decoration.copyWith(counterText: ''),
      validator: (_) =>
          (f.isRequired && _values[f.key] == null ? '${f.label} required' : null) ??
          (f.type == FieldType.number && _values[f.key] is String ? 'Enter a whole number, 0 or more' : null) ??
          (f.type == FieldType.money && _values[f.key] != null && !moneyPattern.hasMatch('${_values[f.key]}')
              ? 'Enter an amount such as 1250.00'
              : null) ??
          (f.type == FieldType.decimal && _values[f.key] != null && !_decimalPattern.hasMatch('${_values[f.key]}')
              ? 'Enter a number such as 1.5'
              : null),
      onChanged: (text) {
        final trimmed = text.trim();
        final number = f.type == FieldType.number ? int.tryParse(trimmed) : null;
        _values[f.key] = trimmed.isEmpty ? null : (number != null && number >= 0 ? number : trimmed);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.note != null)
                  Text(widget.note!, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
                for (final f in widget.fields) Padding(padding: const EdgeInsets.only(top: 12), child: _field(f)),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, style: const TextStyle(color: AppColors.errorRed, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _isSaving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: _isSaving ? null : _submit, child: Text(_isSaving ? 'Saving...' : widget.submitLabel)),
      ],
    );
  }
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
