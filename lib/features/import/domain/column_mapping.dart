import 'raw_table.dart';

/// The things we can fill in a contact from a column.
enum ImportField { storeName, phone, businessUrl, contactPersonUrl, contactName }

/// Which column (0-based) feeds which field, plus the columns we keep as
/// extra information ("metadata") on every contact.
class ColumnMapping {
  const ColumnMapping({required this.columns, this.metadataColumns = const {}});

  final Map<ImportField, int> columns;
  final Set<int> metadataColumns;

  int? operator [](ImportField field) => columns[field];
}

/// Guesses the mapping from the header names (English and Arabic).
class ColumnMapper {
  const ColumnMapper._();

  // Fields are matched in this order, and a column is used only once.
  static const _order = [
    ImportField.phone,
    ImportField.contactPersonUrl,
    ImportField.contactName,
    ImportField.businessUrl,
    ImportField.storeName,
  ];

  // Keyword -> weight. A higher weight means a more certain match.
  static const Map<ImportField, Map<String, int>> _keywords = {
    ImportField.phone: {
      'phone': 3, 'mobile': 3, 'whatsapp': 3,
      'هاتف': 3, 'جوال': 3, 'موبايل': 3, 'واتس': 3, 'رقم': 1,
    },
    ImportField.contactPersonUrl: {
      'contact person url': 4, 'contact url': 3, 'contact link': 3,
      'profile': 3, 'direct': 2, 'رابط الشخص': 3,
    },
    ImportField.contactName: {
      'decision': 3, 'contact person': 3, 'contact name': 3, 'owner': 3,
      'manager': 2, 'ceo': 2, 'صاحب': 3, 'مدير': 2, 'المسؤول': 2,
    },
    ImportField.businessUrl: {
      'website': 3, 'facebook': 3, 'page': 2, 'url': 2, 'site': 1,
      'social': 1, 'link': 1, 'موقع': 3, 'صفحة': 3, 'فيس': 3, 'رابط': 1,
    },
    ImportField.storeName: {
      'company': 3, 'store': 3, 'shop': 3, 'business name': 3, 'name': 1,
      'شركة': 3, 'متجر': 3, 'محل': 3, 'اسم': 2,
    },
  };

  // Columns that carry no useful information for a lead.
  static const _ignoredHeaders = {'no', 'no.', '#', 'id', 'م'};

  static final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  // static ColumnMapping suggest(List<String> headers) {
  //   final cleaned =
  //       headers.map((h) => RawTable.cleanHeader(h).toLowerCase()).toList();
  //   final used = <int>{};
  //   final columns = <ImportField, int>{};

  //   for (final field in _order) {
  //     int? best;
  //     var bestScore = 0;
  //     for (var i = 0; i < cleaned.length; i++) {
  //       if (used.contains(i)) continue;
  //       final score = _score(cleaned[i], _keywords[field]!);
  //       if (score > bestScore) {
  //         // ">" (not ">=") keeps the left-most column when scores tie.
  //         best = i;
  //         bestScore = score;
  //       }
  //     }
  //     if (best != null) {
  //       columns[field] = best;
  //       used.add(best);
  //     }
  //   }

  //   final metadata = <int>{
  //     for (var i = 0; i < cleaned.length; i++)
  //       if (!used.contains(i) &&
  //           cleaned[i].isNotEmpty &&
  //           !_ignoredHeaders.contains(cleaned[i]))
  //         i,
  //   };
  //   return ColumnMapping(columns: columns, metadataColumns: metadata);
  // }

    static ColumnMapping suggest(List<String> headers) {
    final cleaned =
        headers.map((h) => RawTable.cleanHeader(h).toLowerCase()).toList();
    final used = <int>{};
    final columns = <ImportField, int>{};

    for (final field in _order) {
      int? best;
      var bestScore = 0;
      for (var i = 0; i < cleaned.length; i++) {
        if (used.contains(i)) continue;
        final score = _score(cleaned[i], _keywords[field]!);
        if (score > bestScore) {
          // ">" (not ">=") keeps the left-most column when scores tie.
          best = i;
          bestScore = score;
        }
      }
      if (best != null) {
        columns[field] = best;
        used.add(best);
      }
    }
    return build(headers, columns);
  }

  /// Builds a mapping from the columns chosen by the user. Every other
  /// column that has a title is kept as extra information (metadata).
  static ColumnMapping build(
    List<String> headers,
    Map<ImportField, int> columns,
  ) {
    final used = columns.values.toSet();
    final metadata = <int>{
      for (var i = 0; i < headers.length; i++)
        if (!used.contains(i) &&
            RawTable.cleanHeader(headers[i]).isNotEmpty &&
            !_ignoredHeaders
                .contains(RawTable.cleanHeader(headers[i]).toLowerCase()))
          i,
    };
    return ColumnMapping(columns: Map.of(columns), metadataColumns: metadata);
  }

  static int _score(String header, Map<String, int> keywords) {
    if (header.isEmpty) return 0;
    final tokens = header.split(_separators).where((t) => t.isNotEmpty).toList();
    var best = 0;
    keywords.forEach((keyword, weight) {
      if (!header.contains(keyword)) return;
      var score = weight;
      // "Published business phone" ends with "phone": more likely a phone
      // column than "...mobile-team verification status".
      if (tokens.isNotEmpty && tokens.last == keyword) score += 1;
      if (header == keyword) score += 1;
      if (score > best) best = score;
    });
    return best;
  }
}