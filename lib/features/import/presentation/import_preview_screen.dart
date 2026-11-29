import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../contacts/presentation/contact_providers.dart';
import '../domain/import_draft.dart';
import '../domain/import_preview.dart';
import 'import_result_screen.dart';
import 'import_row_list.dart';

class ImportPreviewScreen extends ConsumerStatefulWidget {
  const ImportPreviewScreen({
    super.key,
    required this.draft,
    required this.preview,
  });

  final ImportDraft draft;
  final ImportPreview preview;

  @override
  ConsumerState<ImportPreviewScreen> createState() =>
      _ImportPreviewScreenState();
}

class _ImportPreviewScreenState extends ConsumerState<ImportPreviewScreen> {
  RowOutcome? _filter; // null = show all rows
  bool _saving = false;
  String? _error;

  Future<void> _commit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(importRepositoryProvider)
          .commit(
            widget.preview,
            sourceName: widget.draft.sourceName,
            sourceType: widget.draft.sourceType,
          );
      ref.invalidate(contactCountsProvider);
      ref.invalidate(contactListProvider);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              ImportResultScreen(summary: saved, preview: widget.preview),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  Widget _chip(String label, int count, RowOutcome? outcome) {
    return FilterChip(
      label: Text('$label · $count'),
      selected: _filter == outcome,
      onSelected: (_) => setState(() {
        _filter = (outcome == null || _filter == outcome) ? null : outcome;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = widget.preview.summary;
    final rows = _filter == null
        ? widget.preview.rows
        : widget.preview.withOutcome(_filter!);

    return Scaffold(
      appBar: AppBar(title: const Text('Preview')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${summary.total} rows checked. Nothing is saved yet.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _chip('All', summary.total, null),
                _chip('Will import', summary.imported, RowOutcome.ready),
                _chip(
                  'Duplicate in file',
                  summary.duplicatesInFile,
                  RowOutcome.duplicateInFile,
                ),
                _chip(
                  'Already saved',
                  summary.duplicatesInDatabase,
                  RowOutcome.duplicateInDatabase,
                ),
                _chip(
                  'Invalid phone',
                  summary.invalid,
                  RowOutcome.invalidPhone,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: ImportRowList(rows: rows)),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Text(
                'Duplicates and invalid rows are skipped. '
                'Existing contacts are never changed.',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (summary.imported == 0 || _saving)
                      ? null
                      : _commit,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_done),
                  label: Text(
                    _saving
                        ? 'Saving...'
                        : 'Import ${summary.imported} contacts',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
