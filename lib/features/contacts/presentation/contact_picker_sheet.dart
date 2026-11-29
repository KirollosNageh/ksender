import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../domain/contact.dart';

/// Bottom sheet that lets the user search and pick one contact.
/// Usage: final c = await showModalBottomSheet<Contact>(...);
class ContactPickerSheet extends ConsumerStatefulWidget {
  const ContactPickerSheet({super.key});

  @override
  ConsumerState<ContactPickerSheet> createState() => _ContactPickerSheetState();
}

class _ContactPickerSheetState extends ConsumerState<ContactPickerSheet> {
  final _search = TextEditingController();
  late Future<List<Contact>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load('');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<List<Contact>> _load(String text) =>
      ref.read(contactRepositoryProvider).query(search: text, limit: 30);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (v) => setState(() => _future = _load(v)),
                decoration: const InputDecoration(
                  hintText: 'Search name or phone',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Contact>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Could not load: ${snapshot.error}'));
                  }
                  final list = snapshot.data;
                  if (list == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (list.isEmpty) {
                    return const Center(child: Text('No contacts found.'));
                  }
                  return ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) => ListTile(
                      title: Text(list[i].storeName,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('+${list[i].phoneNormalized}',
                          textDirection: TextDirection.ltr),
                      onTap: () => Navigator.of(context).pop(list[i]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}