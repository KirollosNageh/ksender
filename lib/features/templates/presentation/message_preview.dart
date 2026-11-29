import 'package:flutter/material.dart';

import '../domain/template_renderer.dart';

/// Shows a message like a chat bubble. Placeholders without a value are
/// highlighted in red. Reused by the sending screen later.
class MessagePreview extends StatelessWidget {
  const MessagePreview({super.key, required this.message});

  final RenderedMessage message;

  List<InlineSpan> _spans(ColorScheme colors) {
    final text = message.text;
    final spans = <InlineSpan>[];
    var last = 0;

    for (final m in TemplateRenderer.placeholderPattern.allMatches(text)) {
      final key = m.group(1)!.toLowerCase();
      if (!message.missing.contains(key)) continue;
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      spans.add(TextSpan(
        text: m.group(0),
        style: TextStyle(
          color: colors.error,
          fontWeight: FontWeight.bold,
          backgroundColor: colors.error.withValues(alpha: 0.12),
        ),
      ));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText.rich(
            TextSpan(
              style: TextStyle(color: colors.onPrimaryContainer),
              children: _spans(colors),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (message.missing.isEmpty)
          Row(
            children: [
              const Icon(Icons.check_circle, size: 18, color: Colors.green),
              const SizedBox(width: 6),
              Text('Ready to send', style: theme.textTheme.bodySmall),
            ],
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber, size: 18, color: colors.error),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'This contact has no value for '
                  '${message.missing.map((k) => '{$k}').join(', ')}. '
                  'It will be skipped when sending.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colors.error),
                ),
              ),
            ],
          ),
      ],
    );
  }
}