import 'package:flutter/material.dart';

import '../domain/contact.dart';

String statusLabel(ContactStatus status) => switch (status) {
      ContactStatus.notContacted => 'Not yet contacted',
      ContactStatus.contacted => 'Contacted',
      ContactStatus.contactFailed => 'Contact failed',
    };

String noteCategoryLabel(NoteCategory category) => switch (category) {
      NoteCategory.green => 'Reached an agreement',
      NoteCategory.lightGreen => 'Intends to proceed later',
      NoteCategory.orange => 'Replied, still a potential lead',
      NoteCategory.red => 'Did not reply',
    };

Color noteCategoryColor(NoteCategory category) => switch (category) {
      NoteCategory.green => Colors.green.shade700,
      NoteCategory.lightGreen => Colors.lightGreen,
      NoteCategory.orange => Colors.orange,
      NoteCategory.red => Colors.red,
    };