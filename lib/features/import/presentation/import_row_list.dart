import 'package:flutter/material.dart';

import '../../../core/utils/phone_normalizer.dart';
import '../../contacts/presentation/contact_labels.dart';
import '../domain/import_preview.dart';

class ImportRowList extends StatelessWidget {
  const ImportRowList({super.key, required this.rows});

  final List<PreviewRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const Center(child: Text('No rows here.'));
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) => PreviewRowTile(row: rows[i]),
    );
  }
}

class PreviewRowTile extends StatelessWidget {
  const PreviewRowTile({super.key, required this.row});

  final PreviewRow row;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;

    final IconData icon;
    final Color color;
    final String detail;

    switch (row.outcome) {
      case RowOutcome.ready:
        final c = row.contact!;
        icon = Icons.check_circle;
        color = Colors.green;
        detail =
            '+${c.phoneNormalized}  ${PhoneNormalizer.flagEmoji(c.phoneCountry)}';
      case RowOutcome.invalidPhone:
        icon = Icons.error;
        color = errorColor;
        detail = '${row.phoneError?.message ?? 'Invalid phone'}\n'
            'Value: "${row.rawPhone}"';
      case RowOutcome.duplicateInFile:
        icon = Icons.copy;
        color = Colors.orange;
        detail = 'Same number as row ${row.firstRowNumber}\n'
            'Value: "${row.rawPhone}"';
      case RowOutcome.duplicateInDatabase:
        final old = row.existing!;
        icon = Icons.inventory_2_outlined;
        color = Colors.orange;
        final note = old.noteCategory == null
            ? ''
            : '\nNote (${noteCategoryLabel(old.noteCategory!)}): '
                '${old.noteText ?? '-'}';
        detail = 'Already saved as "${old.storeName}"\n'
            'Status: ${statusLabel(old.status)}$note';
    }

    final name = row.storeName.isEmpty ? '(no name)' : row.storeName;

    return ListTile(
      leading: Icon(icon, color: color),
      title: Text('Row ${row.rowNumber} · $name'),
      subtitle: Text(detail),
      isThreeLine: detail.contains('\n'),
    );
  }
}