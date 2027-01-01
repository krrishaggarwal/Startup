import 'package:flutter/material.dart';

class FieldsDialog extends StatefulWidget {
  const FieldsDialog({
    super.key,
    required this.title,
    required this.fields,
    this.initial,
    this.selectType = false,
    this.initialType = 'Customer',
    this.obscureFields = const {},
    this.selectOptions = const {},
    this.validators = const {},
    this.validateValues,
  });

  final String title;
  final List<(String, String)> fields;
  final Map? initial;
  final bool selectType;
  final String initialType;
  final Set<String> obscureFields;
  final Map<String, List<String>> selectOptions;
  final Map<String, String? Function(String)> validators;
  final Map<String, String> Function(Map<String, String>)? validateValues;

  @override
  State<FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<FieldsDialog> {
  final _form = GlobalKey<FormState>();
  Map<String, String> _errors = {};
  late final Map<String, TextEditingController> _controllers = {
    for (final field in widget.fields)
      field.$1: TextEditingController(
        text: widget.initial?[field.$1]?.toString() ?? '',
      ),
  };
  late final Map<String, String> _selections = {
    for (final entry in widget.selectOptions.entries)
      if (entry.value.isNotEmpty)
        entry.key: entry.value.contains(widget.initial?[entry.key]?.toString())
            ? widget.initial![entry.key].toString()
            : entry.value.first,
  };
  late String _type = widget.initialType;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validate(String name, String? value) {
    final text = (value ?? '').trim();
    if (name == 'name' && text.isEmpty) return 'Enter a name.';
    final options = widget.selectOptions[name];
    if (options != null && !options.contains(text)) return 'Choose an option.';
    return widget.validators[name]?.call(text) ?? _errors[name];
  }

  void _save() {
    final values = <String, String>{
      for (final entry in _controllers.entries)
        entry.key: entry.value.text.trim(),
      ..._selections,
      if (widget.selectType) '_type': _type,
    };
    setState(() => _errors = widget.validateValues?.call(values) ?? {});
    if (!_form.currentState!.validate() || _errors.isNotEmpty) return;
    Navigator.pop(context, values);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 400,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.selectType)
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'Customer',
                      child: Text('Customer'),
                    ),
                    DropdownMenuItem(
                      value: 'Supplier',
                      child: Text('Supplier'),
                    ),
                  ],
                  onChanged: (value) => setState(() => _type = value ?? _type),
                ),
              for (final field in widget.fields)
                Padding(
                  padding: const EdgeInsets.only(top: 11),
                  child: widget.selectOptions.containsKey(field.$1)
                      ? DropdownButtonFormField<String>(
                          initialValue: _selections[field.$1],
                          decoration: InputDecoration(labelText: field.$2),
                          validator: (value) => _validate(field.$1, value),
                          items: [
                            for (final option
                                in widget.selectOptions[field.$1]!)
                              DropdownMenuItem(
                                value: option,
                                child: Text(option),
                              ),
                          ],
                          onChanged: (value) => setState(() {
                            if (value != null) _selections[field.$1] = value;
                          }),
                        )
                      : TextFormField(
                          controller: _controllers[field.$1],
                          autofocus: field == widget.fields.first,
                          obscureText: widget.obscureFields.contains(field.$1),
                          textInputAction: field == widget.fields.last
                              ? TextInputAction.done
                              : TextInputAction.next,
                          onFieldSubmitted: field == widget.fields.last
                              ? (_) => _save()
                              : null,
                          decoration: InputDecoration(labelText: field.$2),
                          validator: (value) => _validate(field.$1, value),
                        ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
