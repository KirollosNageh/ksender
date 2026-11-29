import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../core/utils/phone_normalizer.dart';
import '../domain/contact.dart';
import 'contact_providers.dart';
import 'contact_widgets.dart';
import 'note_editor_sheet.dart';

class ContactDetailScreen extends ConsumerWidget {
  const ContactDetailScreen({super.key, required this.contactId});

  final int contactId;

  Future<void> _editNote(BuildContext context, Contact contact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => NoteEditorSheet(contact: contact),
    );
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, Contact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text(
          '"${contact.storeName}" will be deleted together with its notes, '
          'replies and send history. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(contactRepositoryProvider).delete(contact.id!);
    ref.invalidate(contactListProvider);
    ref.invalidate(contactCountsProvider);
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(contactProvider(contactId));
    final contact = async.maybeWhen(data: (c) => c, orElse: () => null);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contact'),
        actions: [
          if (contact != null)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'delete') _delete(context, ref, contact);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'delete', child: Text('Delete contact')),
              ],
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (c) => c == null
            ? const Center(child: Text('Contact not found.'))
            : _Body(
                contact: c,
                onEditNote: () => _editNote(context, c),
              ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.contact, required this.onEditNote});

  final Contact contact;
  final VoidCallback onEditNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = contact;
    final id = c.id!;
    final flag = PhoneNormalizer.flagEmoji(c.phoneCountry);
    final hasNote = (c.noteText ?? '').isNotEmpty;
    final links = <(String, String)>[
      if (c.businessUrl != null) ('Business page', c.businessUrl!),
      if (c.contactPersonUrl != null) ('Contact person', c.contactPersonUrl!),
    ];
    final metadataKeys = c.metadata.keys.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // ---- Name and phone
        _Section(
          title: 'Contact',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(c.storeName, style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$flag +${c.phoneNormalized}',
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy number',
                    icon: const Icon(Icons.copy),
                    onPressed: () {
                      Clipboard.setData(
                          ClipboardData(text: '+${c.phoneNormalized}'));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Number copied')),
                      );
                    },
                  ),
                ],
              ),
              Text(
                'As imported: ${c.phoneRaw}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),

        // ---- Status (automatic)
        _Section(
          title: 'Contact status',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StatusBadge(status: c.status),
              const SizedBox(height: 8),
              Text(
                c.lastContactedAt == null
                    ? 'Never contacted'
                    : 'Last contacted: ${formatDateTime(c.lastContactedAt!)}',
              ),
              const SizedBox(height: 4),
              Text(
                'Updated automatically when messages are sent.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),

        // ---- Lead note (manual)
        _Section(
          title: 'Lead note',
          trailing: TextButton.icon(
            onPressed: onEditNote,
            icon: Icon(hasNote || c.noteCategory != null
                ? Icons.edit
                : Icons.add),
            label: Text(
                hasNote || c.noteCategory != null ? 'Edit' : 'Add note'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (c.noteCategory != null) NoteCategoryTag(category: c.noteCategory!),
              if (c.noteCategory != null && hasNote) const SizedBox(height: 8),
              if (hasNote) SelectableText(c.noteText!),
              if (!hasNote && c.noteCategory == null)
                const Text('No note yet.'),
            ],
          ),
        ),

        // ---- Links
        if (links.isNotEmpty)
          _Section(
            title: 'Links',
            child: Column(
              children: [
                for (final (label, url) in links)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.link),
                    title: Text(label),
                    subtitle: Text(url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => openLink(context, url),
                  ),
              ],
            ),
          ),

        // ---- Extra information from the imported file
        if (metadataKeys.isNotEmpty)
          _Section(
            title: 'Details',
            child: Column(
              children: [
                for (final key in metadataKeys)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 120,
                          child: Text(_prettyKey(key),
                              style: theme.textTheme.bodySmall),
                        ),
                        Expanded(child: SelectableText(c.metadata[key]!)),
                      ],
                    ),
                  ),
              ],
            ),
          ),

        // ---- Replies
        _RepliesSection(contactId: id),

        // ---- Note history
        _NoteHistorySection(contactId: id),

        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Imported: ${formatDateTime(c.importedAt)}',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  /// "social_media" -> "Social media"
  static String _prettyKey(String key) {
    final text = key.replaceAll('_', ' ').trim();
    return text.isEmpty ? key : text[0].toUpperCase() + text.substring(1);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

class _RepliesSection extends ConsumerWidget {
  const _RepliesSection({required this.contactId});

  final int contactId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replies = ref.watch(repliesProvider(contactId));

    return _Section(
      title: 'Replies',
      child: replies.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Text('Could not load: $e'),
        data: (list) {
          if (list.isEmpty) return const Text('No replies captured yet.');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final reply in list)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatDateTime(reply.receivedAt),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      SelectableText(reply.text),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _NoteHistorySection extends ConsumerWidget {
  const _NoteHistorySection({required this.contactId});

  final int contactId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(noteHistoryProvider(contactId));
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          'Note history',
          style: theme.textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          history.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Could not load: $e'),
            data: (entries) {
              if (entries.isEmpty) return const Text('No changes yet.');
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(formatDateTime(entry.createdAt),
                              style: theme.textTheme.bodySmall),
                          if (entry.category != null)
                            NoteCategoryTag(category: entry.category!),
                          Text((entry.text ?? '').isEmpty
                              ? (entry.category == null ? '(note cleared)' : '(no text)')
                              : entry.text!),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}