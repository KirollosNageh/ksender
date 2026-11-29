import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/phone_normalizer.dart';
import '../../import/presentation/import_source_screen.dart';
import '../domain/contact.dart';
import 'contact_detail_screen.dart';
import 'contact_labels.dart';
import 'contact_providers.dart';
import 'contact_widgets.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {}); // shows or hides the clear button
    // Wait until the user stops typing, so we do not search on every letter.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(contactFilterProvider.notifier).setSearch(value);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {});
    ref.read(contactFilterProvider.notifier).setSearch('');
  }

  Widget _chipRow(List<Widget> chips) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            for (final chip in chips)
              Padding(padding: const EdgeInsets.only(right: 8), child: chip),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(contactFilterProvider);
    final notifier = ref.read(contactFilterProvider.notifier);
    final contacts = ref.watch(contactListProvider);
    final counts = ref
        .watch(contactCountsProvider)
        .maybeWhen(data: (d) => d, orElse: () => null);
    final total = counts?.values.fold<int>(0, (a, b) => a + b);

    String withCount(String label, int? count) =>
        count == null ? label : '$label · $count';

    return Scaffold(
      appBar: AppBar(title: const Text('Contacts')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              controller: _search,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search name, phone or note',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: _clearSearch,
                      ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          // Contact status filters
          _chipRow([
            ChoiceChip(
              label: Text(withCount('All', total)),
              selected: filter.status == null,
              onSelected: (_) => notifier.setStatus(null),
            ),
            for (final status in ContactStatus.values)
              ChoiceChip(
                avatar: Icon(statusIcon(status),
                    size: 18, color: statusColor(context, status)),
                label: Text(withCount(
                    statusLabel(status), counts == null ? null : counts[status] ?? 0)),
                selected: filter.status == status,
                onSelected: (_) => notifier.setStatus(status),
              ),
          ]),
          const SizedBox(height: 4),
          // Note category filters
          _chipRow([
            for (final category in NoteCategory.values)
              ChoiceChip(
                avatar: CategoryDot(category: category),
                label: Text(noteCategoryLabel(category)),
                selected: filter.category == category,
                // Tap again to remove the filter.
                onSelected: (_) => notifier.setCategory(
                    filter.category == category ? null : category),
              ),
          ]),
          const Divider(height: 16),
          Expanded(
            child: contacts.when(
              // Keep showing the old list while a new filter loads.
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Could not load: $e')),
              data: (list) {
                if (list.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        filter.isEmpty
                            ? 'No contacts yet.\nTap Import to add some.'
                            : 'No contacts match these filters.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${list.length} contacts',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.only(bottom: 88),
                        itemCount: list.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, i) => _ContactTile(
                          contact: list[i],
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ContactDetailScreen(contactId: list[i].id!),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'contacts-import',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const ImportSourceScreen()),
        ),
        icon: const Icon(Icons.upload_file),
        label: const Text('Import'),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({required this.contact, required this.onTap});

  final Contact contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = contact;
    final flag = PhoneNormalizer.flagEmoji(c.phoneCountry);
    final category = c.noteCategory;
    final hasNote = (c.noteText ?? '').isNotEmpty;
    final color = statusColor(context, c.status);

    return ListTile(
      onTap: onTap,
      isThreeLine: category != null || hasNote,
      // Left side: the contact STATUS (icon, never green/orange/red).
      leading: Icon(statusIcon(c.status), color: color),
      title: Text(c.storeName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$flag +${c.phoneNormalized}', textDirection: TextDirection.ltr),
          Text(
            statusLabel(c.status),
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
          // Below: the lead NOTE (colored dot).
          if (category != null || hasNote)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  if (category != null) ...[
                    CategoryDot(category: category, size: 10),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      hasNote ? c.noteText! : noteCategoryLabel(category!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}