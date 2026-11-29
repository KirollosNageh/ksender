import 'dart:convert';

enum ContactStatus {
  notContacted('not_contacted'),
  contacted('contacted'),
  contactFailed('contact_failed');

  const ContactStatus(this.dbValue);
  final String dbValue;

  static ContactStatus fromDb(String value) =>
      values.firstWhere((s) => s.dbValue == value);
}

enum NoteCategory {
  green('green'), // Reached an agreement
  lightGreen('light_green'), // Intends to proceed later
  orange('orange'), // Replied, still a potential lead
  red('red'); // Did not reply

  const NoteCategory(this.dbValue);
  final String dbValue;

  static NoteCategory? fromDb(String? value) =>
      value == null ? null : values.firstWhere((c) => c.dbValue == value);
}

class Contact {
  const Contact({
    this.id,
    required this.storeName,
    required this.phoneRaw,
    required this.phoneNormalized,
    this.phoneCountry,
    this.businessUrl,
    this.contactPersonUrl,
    this.status = ContactStatus.notContacted,
    this.noteText,
    this.noteCategory,
    required this.importedAt,
    this.lastContactedAt,
    this.lastTemplateId,
    this.importId,
    this.metadata = const {},
  });

  final int? id;
  final String storeName;
  final String phoneRaw;
  final String phoneNormalized; // digits only, e.g. 201001234567
  final String? phoneCountry; // e.g. EG, SA
  final String? businessUrl;
  final String? contactPersonUrl;
  final ContactStatus status;
  final String? noteText;
  final NoteCategory? noteCategory;
  final DateTime importedAt;
  final DateTime? lastContactedAt;
  final int? lastTemplateId;
  final int? importId;
  final Map<String, String> metadata;

  factory Contact.fromMap(Map<String, Object?> m) {
    DateTime? date(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int);
    final meta = m['metadata'] as String?;
    return Contact(
      id: m['id'] as int,
      storeName: m['store_name'] as String,
      phoneRaw: m['phone_raw'] as String,
      phoneNormalized: m['phone_normalized'] as String,
      phoneCountry: m['phone_country'] as String?,
      businessUrl: m['business_url'] as String?,
      contactPersonUrl: m['contact_person_url'] as String?,
      status: ContactStatus.fromDb(m['status'] as String),
      noteText: m['note_text'] as String?,
      noteCategory: NoteCategory.fromDb(m['note_category'] as String?),
      importedAt: date(m['imported_at'])!,
      lastContactedAt: date(m['last_contacted_at']),
      lastTemplateId: m['last_template_id'] as int?,
      importId: m['import_id'] as int?,
      metadata: meta == null
          ? const {}
          : (jsonDecode(meta) as Map)
              .map((k, v) => MapEntry(k.toString(), v.toString())),
    );
  }

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'store_name': storeName,
        'phone_raw': phoneRaw,
        'phone_normalized': phoneNormalized,
        'phone_country': phoneCountry,
        'business_url': businessUrl,
        'contact_person_url': contactPersonUrl,
        'status': status.dbValue,
        'note_text': noteText,
        'note_category': noteCategory?.dbValue,
        'imported_at': importedAt.millisecondsSinceEpoch,
        'last_contacted_at': lastContactedAt?.millisecondsSinceEpoch,
        'last_template_id': lastTemplateId,
        'import_id': importId,
        'metadata': metadata.isEmpty ? null : jsonEncode(metadata),
      };
}