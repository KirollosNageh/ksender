import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/column_mapping.dart';
import '../domain/import_draft.dart';
import '../domain/raw_table.dart';
import 'import_preview_screen.dart';

/// 0 -> A, 1 -> B, ... 26 -> AA (like the column letters in Excel).
String _columnLetter(int index) {
  var n = index;
  var letters = '';
  do {
    letters = String.fromCharCode(65 + n % 26) + letters;
    n = n ~/ 26 - 1;
  } while (n >= 0);
  return letters;
}

class ColumnMappingScreen extends ConsumerStatefulWidget {
  const ColumnMappingScreen({super.key, required this.draft});

  final ImportDraft draft;

  @override
  ConsumerState<ColumnMappingScreen> createState() =>
      _ColumnMappingScreenState();
}

class _ColumnMappingScreenState extends ConsumerState<ColumnMappingScreen> {
  static const _fieldOrder = [
    ImportField.phone,
    ImportField.storeName,
    ImportField.businessUrl,
    ImportField.contactPersonUrl,
    ImportField.contactName,
  ];

  static const _labels = {
    ImportField.phone: 'Phone number (required)',
    ImportField.storeName: 'Store / business name',
    ImportField.businessUrl: 'Business page / website link',
    ImportField.contactPersonUrl: 'Contact person link',
    ImportField.contactName: 'Contact person name',
  };

  bool _hasHeader = true;
  late Map<ImportField, int> _selection;
  bool _busy = false;
  String? _error;

  RawTable get _table => widget.draft.table;

  @override
  void initState() {
    super.initState();
    _selection = Map.of(ColumnMapper.suggest(_table.headers()).columns);
  }

  List<String> get _headers => _hasHeader
      ? _table.headers()
      : [
          for (var i = 0; i < _table.columnCount; i++)
            'Column ${_columnLetter(i)}',
        ];

  /// The first non-empty value of a column, so you can see what it holds.
  String? _example(int column) {
    for (var i = _hasHeader ? 1 : 0; i < _table.rows.length; i++) {
      final value = _table.rows[i][column].trim();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  void _toggleHeader(bool value) {
    setState(() {
      _hasHeader = value;
      if (value) {
        _selection = Map.of(ColumnMapper.suggest(_table.headers()).columns);
      }
    });
  }

  void _select(ImportField field, int value) {
    setState(() {
      if (value == -1) {
        _selection.remove(field);
      } else {
        // One column can feed only one field.
        _selection.removeWhere((f, column) => column == value && f != field);
        _selection[field] = value;
      }
    });
  }

  Future<void> _preview() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final mapping = ColumnMapper.build(_headers, _selection);
      final preview = await ref
          .read(importPlannerProvider)
          .plan(_table, mapping, hasHeader: _hasHeader);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) =>
            ImportPreviewScreen(draft: widget.draft, preview: preview),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not check the file: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headers = _headers;
    final rowCount = _table.rows.length - (_hasHeader ? 1 : 0);
    final canContinue = _selection.containsKey(ImportField.phone) && !_busy;
    final extraCount =
        ColumnMapper.build(headers, _selection).metadataColumns.length;

    final items = <DropdownMenuItem<int>>[
      const DropdownMenuItem(value: -1, child: Text('— Not used —')),
      for (var i = 0; i < _table.columnCount; i++)
        DropdownMenuItem(
          value: i,
          child: Text(
            '${_columnLetter(i)} · ${headers[i].isEmpty ? '(no title)' : headers[i]}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Match the columns')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${widget.draft.sourceName}\n$rowCount rows found',
            style: theme.textTheme.bodyMedium,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('First row contains column titles'),
            value: _hasHeader,
            onChanged: _toggleHeader,
          ),
          const Divider(),
          const SizedBox(height: 8),
          for (final field in _fieldOrder) _picker(field, items),
          Text(
            '$extraCount other columns will be saved as extra information '
            '(you can use them in message templates).',
            style: theme.textTheme.bodySmall,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: canContinue ? _preview : null,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.fact_check_outlined),
            label: Text(_busy ? 'Checking...' : 'Check file'),
          ),
        ),
      ),
    );
  }

  Widget _picker(ImportField field, List<DropdownMenuItem<int>> items) {
    final selected = _selection[field];
    final example = selected == null ? null : _example(selected);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InputDecorator(
            decoration: InputDecoration(
              labelText: _labels[field],
              border: const OutlineInputBorder(),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: selected ?? -1,
                isExpanded: true,
                items: items,
                onChanged: (value) {
                  if (value != null) _select(field, value);
                },
              ),
            ),
          ),
          if (example != null)
            Padding(
              padding: const EdgeInsets.only(left: 12, top: 4),
              child: Text(
                'Example: $example',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}