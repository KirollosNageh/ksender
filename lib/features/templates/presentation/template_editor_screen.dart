import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../contacts/domain/contact.dart';
import '../../contacts/presentation/contact_picker_sheet.dart';
import '../domain/message_template.dart';
import '../domain/template_renderer.dart';
import 'message_preview.dart';
import 'template_providers.dart';

class TemplateEditorScreen extends ConsumerStatefulWidget {
  /// Pass a template to edit it, or nothing to create a new one.
  const TemplateEditorScreen({super.key, this.template});

  final MessageTemplate? template;

  @override
  ConsumerState<TemplateEditorScreen> createState() =>
      _TemplateEditorScreenState();
}

class _TemplateEditorScreenState extends ConsumerState<TemplateEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _body;
  late final String _initialName;
  late final String _initialBody;

  Contact? _previewContact;
  bool _saving = false;
  bool _allowPop = false;
  String? _error;

  bool get _isNew => widget.template == null;
  bool get _dirty =>
      _name.text != _initialName || _body.text != _initialBody;

  @override
  void initState() {
    super.initState();
    _initialName = widget.template?.name ?? '';
    _initialBody = widget.template?.body ?? '';
    _name = TextEditingController(text: _initialName);
    _body = TextEditingController(text: _initialBody);
    _loadFirstContact();
  }

  @override
  void dispose() {
    _name.dispose();
    _body.dispose();
    super.dispose();
  }

  /// The preview starts with the newest imported contact.
  Future<void> _loadFirstContact() async {
    final list = await ref.read(contactRepositoryProvider).query(limit: 1);
    if (!mounted || list.isEmpty) return;
    setState(() => _previewContact = list.first);
  }

  Future<void> _pickPreviewContact() async {
    final picked = await showModalBottomSheet<Contact>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const ContactPickerSheet(),
    );
    if (picked != null) setState(() => _previewContact = picked);
  }

  /// Inserts {key} where the cursor is (or at the end).
  void _insert(String key) {
    final text = _body.text;
    final selection = _body.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final token = '{$key}';
    _body.value = TextEditingValue(
      text: text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    setState(() {});
  }

  /// Closes the screen without asking again.
  void _leave() {
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes to this template are not saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) _leave();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final body = _body.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the template a name.');
      return;
    }
    if (body.isEmpty) {
      setState(() => _error = 'The message cannot be empty.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(templateRepositoryProvider);
      if (_isNew) {
        await repo.create(name: name, body: body);
      } else {
        await repo.update(widget.template!.id!, name: name, body: body);
      }
      ref.invalidate(templateListProvider);
      if (!mounted) return;
      _leave();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final available = ref.watch(availablePlaceholdersProvider).maybeWhen(
          data: (d) => d,
          orElse: () => TemplateRenderer.builtInPlaceholders,
        );
    final unknown = TemplateRenderer.placeholdersIn(_body.text)
        .where((k) => !available.contains(k))
        .toList();
    final length = _body.text.length;

    return PopScope(
      canPop: _allowPop || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New template' : 'Edit template'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _name,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Template name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Text('Insert a placeholder', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Tap one to add it where your cursor is.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 0,
              children: [
                for (final key in available)
                  ActionChip(
                    label: Text('{$key}'),
                    onPressed: () => _insert(key),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _body,
              onChanged: (_) => setState(() {}),
              minLines: 8,
              maxLines: 16,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                labelText: 'Message',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                '$length characters · typing simulation takes about '
                '${(length * 0.13).round()} s per message',
                style: theme.textTheme.bodySmall,
              ),
            ),
            if (unknown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 18, color: Colors.orange),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'No imported file has a column for '
                        '${unknown.map((k) => '{$k}').join(', ')}. '
                        'Check the spelling, otherwise contacts will be '
                        'skipped when sending.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const Divider(height: 32),
            Row(
              children: [
                Expanded(
                  child: Text('Preview', style: theme.textTheme.titleMedium),
                ),
                TextButton.icon(
                  onPressed: _pickPreviewContact,
                  icon: const Icon(Icons.person_search),
                  label: const Text('Change contact'),
                ),
              ],
            ),
            if (_previewContact == null)
              const Text('Import some contacts to see a preview.')
            else ...[
              Text(
                'For: ${_previewContact!.storeName}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _body.text.trim().isEmpty
                  ? const Text('Write a message to see the preview.')
                  : MessagePreview(
                      message: TemplateRenderer.render(
                          _body.text.trim(), _previewContact!),
                    ),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}