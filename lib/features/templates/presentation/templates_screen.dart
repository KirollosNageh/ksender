import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/message_template.dart';
import 'template_editor_screen.dart';
import 'template_providers.dart';

class TemplatesScreen extends ConsumerWidget {
  const TemplatesScreen({super.key});

  static const _exampleName = 'Introduction (example)';
  static const _exampleBody =
      'Hello {store_name},\n\n'
      'I came across your business and wanted to introduce myself.\n\n'
      'I develop Flutter applications and would be happy to discuss how I '
      'could help your business.\n\n'
      'Best regards.';

  Future<void> _open(BuildContext context, [MessageTemplate? template]) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TemplateEditorScreen(template: template),
      ),
    );
  }

  Future<void> _createExample(WidgetRef ref) async {
    await ref
        .read(templateRepositoryProvider)
        .create(name: _exampleName, body: _exampleBody);
    ref.invalidate(templateListProvider);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    MessageTemplate template,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text(
          '"${template.name}" will be deleted. Messages that were already '
          'sent keep their text.',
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
    await ref.read(templateRepositoryProvider).delete(template.id!);
    ref.invalidate(templateListProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final templates = ref.watch(templateListProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Message templates')),
      body: templates.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (list) {
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'No templates yet.\nCreate your first message template.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: () => _createExample(ref),
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Add an example template'),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final t = list[i];
              return ListTile(
                onTap: () => _open(context, t),
                isThreeLine: true,
                title: Text(
                  t.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  t.body,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') _open(context, t);
                    if (value == 'delete') _delete(context, ref, t);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'templates-new',
        onPressed: () => _open(context),
        icon: const Icon(Icons.add),
        label: const Text('New template'),
      ),
    );
  }
}
