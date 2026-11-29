import 'package:flutter/material.dart';

import '../domain/import_preview.dart';
import 'import_row_list.dart';

class ImportResultScreen extends StatelessWidget {
  const ImportResultScreen({
    super.key,
    required this.summary,
    required this.preview,
  });

  final ImportSummary summary;
  final ImportPreview preview;

  void _done(BuildContext context) =>
      Navigator.of(context).popUntil((route) => route.isFirst);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skipped = summary.total - summary.imported;

    return PopScope(
      canPop: false, // the import is finished: going "back" means "done"
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _done(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Import finished'),
          automaticallyImplyLeading: false,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Icon(Icons.check_circle, size: 64, color: Colors.green),
            const SizedBox(height: 12),
            Text(
              '${summary.imported} contacts imported',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Card(
              child: Column(
                children: [
                  _line('Total rows', summary.total),
                  _line('Imported', summary.imported),
                  _line('Duplicates inside the file', summary.duplicatesInFile),
                  _line('Already in the database', summary.duplicatesInDatabase),
                  _line('Invalid or missing phone', summary.invalid),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (skipped > 0)
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _SkippedRowsScreen(preview: preview),
                  ),
                ),
                icon: const Icon(Icons.list_alt),
                label: Text('Review $skipped skipped rows'),
              ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: () => _done(context),
              child: const Text('Done'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(String label, int value) => ListTile(
        dense: true,
        title: Text(label),
        trailing: Text('$value',
            style: const TextStyle(fontWeight: FontWeight.bold)),
      );
}

class _SkippedRowsScreen extends StatelessWidget {
  const _SkippedRowsScreen({required this.preview});

  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    final skipped =
        preview.rows.where((r) => r.outcome != RowOutcome.ready).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Skipped rows')),
      body: ImportRowList(rows: skipped),
    );
  }
}