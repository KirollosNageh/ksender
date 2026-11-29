import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../batch/data/reply_repository.dart';
import '../domain/contact.dart';
import '../domain/note_entry.dart';

/// How many contacts have each status (shown on the filter chips).
final contactCountsProvider =
    FutureProvider.autoDispose<Map<ContactStatus, int>>(
  (ref) => ref.watch(contactRepositoryProvider).countByStatus(),
);

/// What the user selected in the filters. Null means "no filter".
class ContactFilter {
  const ContactFilter({this.status, this.category, this.search = ''});

  final ContactStatus? status;
  final NoteCategory? category;
  final String search;

  bool get isEmpty => status == null && category == null && search.isEmpty;
}

class ContactFilterNotifier extends Notifier<ContactFilter> {
  @override
  ContactFilter build() => const ContactFilter();

  void setStatus(ContactStatus? status) => state = ContactFilter(
      status: status, category: state.category, search: state.search);

  void setCategory(NoteCategory? category) => state = ContactFilter(
      status: state.status, category: category, search: state.search);

  void setSearch(String search) => state = ContactFilter(
      status: state.status, category: state.category, search: search.trim());
}

final contactFilterProvider =
    NotifierProvider<ContactFilterNotifier, ContactFilter>(
  ContactFilterNotifier.new,
);

/// The contacts that match the current filter.
final contactListProvider = FutureProvider.autoDispose<List<Contact>>((ref) {
  final filter = ref.watch(contactFilterProvider);
  return ref.watch(contactRepositoryProvider).query(
        status: filter.status,
        category: filter.category,
        search: filter.search,
      );
});

/// One contact, by id.
final contactProvider =
    FutureProvider.autoDispose.family<Contact?, int>((ref, id) {
  return ref.watch(contactRepositoryProvider).getById(id);
});

final noteHistoryProvider =
    FutureProvider.autoDispose.family<List<NoteEntry>, int>((ref, id) async {
  final rows = await ref.watch(contactRepositoryProvider).getNoteHistory(id);
  return rows.map(NoteEntry.fromMap).toList();
});

final repliesProvider = FutureProvider.autoDispose
    .family<List<IncomingReply>, int>((ref, id) {
  return ref.watch(replyRepositoryProvider).getForContact(id);
});