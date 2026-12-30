import 'package:flutter/material.dart';
import 'package:bizentra/shared/presentation.dart';

class Field {
  final String label, initial;
  final List<String>? choices;
  final bool numeric, optional;
  const Field(
    this.label, {
    this.initial = '',
    this.choices,
    this.numeric = false,
    this.optional = false,
  });
}

class EntryForm extends StatefulWidget {
  final String title;
  final List<Field> fields;
  final Future<void> Function(List<String>) save;
  const EntryForm({
    super.key,
    required this.title,
    required this.fields,
    required this.save,
  });
  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  late final values =
      widget.fields
          .map(
            (f) => TextEditingController(text: f.choices?.first ?? f.initial),
          )
          .toList();
  bool saving = false;
  final key = GlobalKey<FormState>();
  @override
  void dispose() {
    for (final c in values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (saving || !key.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await widget.save(values.map((c) => c.text).toList());
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showError(context, e);
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: Form(
      key: key,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (var i = 0; i < widget.fields.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child:
                  widget.fields[i].choices != null
                      ? DropdownButtonFormField<String>(
                        initialValue: values[i].text,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: widget.fields[i].label,
                        ),
                        items:
                            widget.fields[i].choices!
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(
                                      s.split(' · ').first,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                        onChanged:
                            saving
                                ? null
                                : (s) {
                                  if (s != null) values[i].text = s;
                                },
                      )
                      : TextFormField(
                        controller: values[i],
                        enabled: !saving,
                        decoration: InputDecoration(
                          labelText: widget.fields[i].label,
                        ),
                        keyboardType:
                            widget.fields[i].numeric
                                ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                                : TextInputType.text,
                        validator:
                            (s) =>
                                !widget.fields[i].optional &&
                                        (s?.trim().isEmpty ?? true)
                                    ? 'Required'
                                    : null,
                      ),
            ),
          FilledButton(
            onPressed: saving ? null : submit,
            child: Text(saving ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    ),
  );
}
