import '../../contacts/domain/contact.dart';

/// The final text of one message for one contact.
class RenderedMessage {
  const RenderedMessage({required this.text, this.missing = const []});

  /// The message with every placeholder replaced. A placeholder that has no
  /// value is left as it is (e.g. "{city}") so it is easy to spot.
  final String text;

  /// Placeholders that have no value for this contact.
  final List<String> missing;

  /// False when the message must NOT be sent as it is.
  bool get isSendable => missing.isEmpty && text.trim().isNotEmpty;
}

class TemplateRenderer {
  TemplateRenderer._();

  static const builtInPlaceholders = [
    'store_name',
    'contact_name',
    'first_name',
    'phone',
    'business_url',
    'contact_person_url',
  ];

  /// Matches {store_name}, { city }, and also Arabic names like {المدينة}.
  static final placeholderPattern =
      RegExp(r'\{\s*([\p{L}\p{N}_]+)\s*\}', unicode: true);

  /// The placeholders used in [body], in order of appearance.
  static Set<String> placeholdersIn(String body) => {
        for (final m in placeholderPattern.allMatches(body))
          m.group(1)!.toLowerCase(),
      };

  /// All the values we know about one contact. Empty values are left out.
  static Map<String, String> valuesFor(Contact c) {
    final values = <String, String>{};

    // Extra columns from the imported file.
    c.metadata.forEach((key, value) {
      final text = value.trim();
      if (text.isNotEmpty) values[key.toLowerCase()] = text;
    });

    void put(String key, String? value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) {
        values.remove(key);
      } else {
        values[key] = text;
      }
    }

    // When the file had no name column, the name is just the phone number:
    // that is not a real name, so {store_name} counts as missing.
    final hasRealName = c.storeName.trim() != '+${c.phoneNormalized}';
    put('store_name', hasRealName ? c.storeName : null);
    put('phone', '+${c.phoneNormalized}');
    put('business_url', c.businessUrl);
    put('contact_person_url', c.contactPersonUrl);

    final contactName = c.metadata['contact_name'];
    put('contact_name', contactName);
    put('first_name', _firstName(contactName));
    return values;
  }

  /// "Abdulwahab Sultan (CEO)" -> "Abdulwahab"
  static String? _firstName(String? fullName) {
    if (fullName == null) return null;
    final cleaned = fullName.replaceAll(RegExp(r'\([^)]*\)'), ' ').trim();
    if (cleaned.isEmpty) return null;
    return cleaned.split(RegExp(r'\s+')).first;
  }

  static RenderedMessage render(String body, Contact contact) {
    final values = valuesFor(contact);
    final missing = <String>[];

    final text = body.replaceAllMapped(placeholderPattern, (match) {
      final key = match.group(1)!.toLowerCase();
      final value = values[key];
      if (value == null) {
        if (!missing.contains(key)) missing.add(key);
        return match.group(0)!; // keep "{city}" visible
      }
      return value;
    });

    return RenderedMessage(text: text, missing: missing);
  }
}