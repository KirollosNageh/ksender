import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/contact.dart';
import 'contact_labels.dart';

// Status colors are deliberately NOT green/orange/red, because those colors
// belong to the note categories. This way the two can never be confused.
IconData statusIcon(ContactStatus status) => switch (status) {
      ContactStatus.notContacted => Icons.radio_button_unchecked,
      ContactStatus.contacted => Icons.check_circle,
      ContactStatus.contactFailed => Icons.report_gmailerrorred,
    };

Color statusColor(BuildContext context, ContactStatus status) =>
    switch (status) {
      ContactStatus.notContacted => Theme.of(context).colorScheme.outline,
      ContactStatus.contacted => Colors.blue.shade600,
      ContactStatus.contactFailed => Colors.deepPurple,
    };

String formatDateTime(DateTime date) => DateFormat('d MMM y · HH:mm').format(date);

/// Opens a link in the browser or the matching app. Shows a message if it fails.
Future<void> openLink(BuildContext context, String raw) async {
  var text = raw.trim();
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(text)) {
    text = 'https://$text';
  }
  final uri = Uri.tryParse(text);
  var opened = false;
  if (uri != null) {
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open: $raw')),
    );
  }
}

/// A colored dot. Used for note categories.
class CategoryDot extends StatelessWidget {
  const CategoryDot({super.key, required this.category, this.size = 12});

  final NoteCategory category;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: noteCategoryColor(category),
          shape: BoxShape.circle,
        ),
      );
}

/// Dot + category name, e.g. "● Replied, still a potential lead".
class NoteCategoryTag extends StatelessWidget {
  const NoteCategoryTag({super.key, required this.category});

  final NoteCategory category;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CategoryDot(category: category),
          const SizedBox(width: 6),
          Flexible(child: Text(noteCategoryLabel(category))),
        ],
      );
}

/// A rounded badge showing the contact status.
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});

  final ContactStatus status;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(statusIcon(status), size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            statusLabel(status),
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}