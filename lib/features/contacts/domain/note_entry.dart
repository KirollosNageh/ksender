import 'contact.dart';

/// One saved version of a contact's note (a row of note_history).
class NoteEntry {
  const NoteEntry({this.text, this.category, required this.createdAt});

  final String? text;
  final NoteCategory? category;
  final DateTime createdAt;

  factory NoteEntry.fromMap(Map<String, Object?> m) => NoteEntry(
        text: m['note_text'] as String?,
        category: NoteCategory.fromDb(m['note_category'] as String?),
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
      );
}