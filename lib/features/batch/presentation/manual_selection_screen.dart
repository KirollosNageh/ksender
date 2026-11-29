import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../contacts/domain/contact.dart';
import '../../contacts/presentation/contact_labels.dart';
import '../data/attempt_repository.dart';

class _Loaded {
  const _Loaded(this.contacts, this.blockers);

  final List<Contact> contacts;
  final Map<int, AttemptBlock> blockers;
}

/// Pick contacts by hand. Pops with the set of chosen contact ids.
class ManualSelectionScreen extends ConsumerStatefulWidget {
  const ManualSelectionScreen({super.key, required this.initial});

  final Set<int> initial;

  @override
  ConsumerState<ManualSelectionScreen> createState() =>
      _ManualSelectionScreenState();
}

class _ManualSelectionScreenState extends ConsumerState<ManualSelectionScreen> {
  static const _maxSelection = 500;

  late final Set<int> _selected = {...widget.initial};
  final _search = TextEditingController();
  ContactStatus? _status = ContactStatus.notContacted;
  late Future<_Loaded> _future;
  _Loaded? _current;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<_Loaded> _load() async {
    final contacts = await ref
        .read(contactRepositoryProvider)
        .query(status: _status, search: _search.text);
    final blockers = await ref
        .read(attemptRepositoryProvider)
        .blockers(contacts.map((c) => c.id!));
    final loaded = _Loaded(contacts, blockers);
    _current = loaded;
    return loaded;
  }

  void _reload() => setState(() => _future = _load());

  void _toggle(int id, bool selected) {
    if (selected && _selected.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can choose up to 500 contacts.')),
      );
      return;
    }
    setState(() => selected ? _selected.add(id) : _selected.remove(id));
  }

  void _selectAllShown() {
    final current = _current;
    if (current == null) return;
    setState(() {
      for (final c in current.contacts) {
        if (_selected.length >= _maxSelection) break;
        if (current.blockers[c.id!] == AttemptBlock.inProgress) continue;
        _selected.add(c.id!);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${_selected.length} chosen'),
        actions: [
          TextButton(
            onPressed: _selectAllShown,
            child: const Text('Select all shown'),
          ),
          TextButton(
            onPressed: _selected.isEmpty
                ? null
                : () => setState(() => _selected.clear()),
            child: const Text('Clear'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => _reload(),
              decoration: const InputDecoration(
                hintText: 'Search name, phone or note',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('All'),
                    selected: _status == null,
                    onSelected: (_) {
                      _status = null;
                      _reload();
                    },
                  ),
                ),
                for (final status in ContactStatus.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(statusLabel(status)),
                      selected: _status == status,
                      onSelected: (_) {
                        _status = status;
                        _reload();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 16),
          Expanded(
            child: FutureBuilder<_Loaded>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Could not load: ${snapshot.error}'));
                }
                final data = snapshot.data;
                if (data == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (data.contacts.isEmpty) {
                  return const Center(child: Text('No contacts found.'));
                }
                return ListView.separated(
                  itemCount: data.contacts.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final c = data.contacts[i];
                    final block = data.blockers[c.id!];
                    final blocked = block == AttemptBlock.inProgress;
                    final warning = switch (block) {
                      AttemptBlock.inProgress => 'A send is still in progress',
                      AttemptBlock.unconfirmed =>
                        'Earlier attempt not confirmed: it may have been sent',
                      null => null,
                    };
                    return CheckboxListTile(
                      value: _selected.contains(c.id!),
                      onChanged:
                          blocked ? null : (v) => _toggle(c.id!, v ?? false),
                      title: Text(c.storeName,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '+${c.phoneNormalized} · ${statusLabel(c.status)}'
                        '${warning == null ? '' : '\n$warning'}',
                      ),
                      isThreeLine: warning != null,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(_selected),
            child: Text('Done (${_selected.length})'),
          ),
        ),
      ),
    );
  }
}