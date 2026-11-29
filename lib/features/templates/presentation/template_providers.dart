import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/message_template.dart';
import '../domain/template_renderer.dart';

final templateListProvider =
    FutureProvider.autoDispose<List<MessageTemplate>>(
  (ref) => ref.watch(templateRepositoryProvider).getAll(),
);

/// The built-in placeholders plus the extra columns found in imported files.
final availablePlaceholdersProvider =
    FutureProvider.autoDispose<List<String>>((ref) async {
  final keys = await ref.watch(contactRepositoryProvider).metadataKeys();
  final extra = keys
      .where((k) => !TemplateRenderer.builtInPlaceholders.contains(k))
      .toList()
    ..sort();
  return [...TemplateRenderer.builtInPlaceholders, ...extra];
});