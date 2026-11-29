import 'raw_table.dart';

/// A file (or sheet) that was read but not imported yet.
class ImportDraft {
  const ImportDraft({
    required this.sourceName,
    required this.sourceType,
    required this.table,
  });

  final String sourceName;
  final ImportSourceType sourceType;
  final RawTable table;
}