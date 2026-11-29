import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../data/import_file_reader.dart';
import '../domain/import_draft.dart';
import '../domain/raw_table.dart';
import 'column_mapping_screen.dart';

class ImportSourceScreen extends ConsumerStatefulWidget {
  const ImportSourceScreen({super.key});

  @override
  ConsumerState<ImportSourceScreen> createState() => _ImportSourceScreenState();
}

class _ImportSourceScreenState extends ConsumerState<ImportSourceScreen> {
  final _linkController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _linkController.dispose();
    super.dispose();
  }

  /// Runs [load], shows errors on screen, and opens the next screen.
  /// [load] returns null when the user cancels.
  Future<void> _run(Future<ImportDraft?> Function() load) async {
    setState(() {
      _busy = true;
      _error = null;
    });

    ImportDraft? draft;
    try {
      draft = await load();
    } on ImportFormatException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'Something went wrong: $e';
    }

    if (!mounted) return;
    setState(() => _busy = false);
    if (draft != null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ColumnMappingScreen(draft: draft!),
      ));
    }
  }

  Future<ImportDraft?> _loadFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv'],
    );
    if (files.isEmpty) return null; // the user cancelled

    final file = files.single;
    final bytes = await file.readAsBytes();
    final type = ImportFileReader.typeOf(file.name);
    final table = await ImportFileReader.read(file.name, bytes);
    return ImportDraft(sourceName: file.name, sourceType: type, table: table);
  }

  Future<ImportDraft?> _loadSheet() async {
    final url = _linkController.text.trim();
    if (url.isEmpty) {
      throw const ImportFormatException('Paste the Google Sheets link first.');
    }
    final table = await ref.read(googleSheetFetcherProvider).fetchTable(url);
    return ImportDraft(
      sourceName: url,
      sourceType: ImportSourceType.googleSheet,
      table: table,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import contacts')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Excel or CSV file', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text('Choose an .xlsx or .csv file from your phone.'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _run(_loadFile),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Choose file'),
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Google Sheets', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text(
                    'The sheet must be shared as "Anyone with the link" '
                    '(Viewer).',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _linkController,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Sheet link',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _run(_loadSheet),
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('Load sheet'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Phone numbers must include the country code, '
            'for example +966... or 00966...',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}