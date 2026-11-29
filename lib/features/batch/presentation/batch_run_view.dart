import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/batch_controller.dart';
import '../domain/batch_state.dart';

// Same colors as the contact statuses in the contacts list.
final _sentColor = Colors.blue.shade600;
const _failedColor = Colors.deepPurple;
final _unconfirmedColor = Colors.blueGrey.shade600;

/// Live progress of the batch that is running.
class BatchRunView extends ConsumerWidget {
  const BatchRunView({super.key});

  Future<void> _confirmStop(BuildContext context, WidgetRef ref) async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop sending?'),
        content: const Text(
          'The message being sent right now may or may not go out. Messages '
          'that were not started will not be sent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep sending'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (stop == true) await ref.read(batchControllerProvider.notifier).stop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(batchControllerProvider);
    final controller = ref.read(batchControllerProvider.notifier);
    final p = state.progress;

    final title = state.stopRequested
        ? 'Stopping...'
        : state.phase == BatchPhase.paused
            ? 'Paused'
            : state.pauseRequested
                ? 'Pausing after the current message...'
                : 'Sending...';

    final paused =
        state.phase == BatchPhase.paused || state.pauseRequested;

    final String current;
    if (state.currentName != null) {
      current = 'Sending to ${state.currentName}';
    } else if (state.phase == BatchPhase.paused) {
      current = 'Waiting for you to resume';
    } else {
      current = 'Waiting before the next message';
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(title, style: theme.textTheme.headlineSmall),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: p.fraction, minHeight: 8),
        const SizedBox(height: 8),
        Text(
          '${p.processed} of ${p.total} processed',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(current, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        Row(
          children: [
            _Stat('Sent', p.sent, _sentColor),
            _Stat('Failed', p.failed, _failedColor),
            _Stat('Unconfirmed', p.unconfirmed, _unconfirmedColor),
            _Stat('Remaining', p.remaining, theme.colorScheme.outline),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: state.stopRequested
                    ? null
                    : (paused ? controller.resume : controller.pause),
                icon: Icon(paused ? Icons.play_arrow : Icons.pause),
                label: Text(paused ? 'Resume' : 'Pause'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: state.stopRequested
                    ? null
                    : () => _confirmStop(context, ref),
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              '"Sent" means the Send button was pressed and the message box '
              'was emptied. It does not prove the message was delivered.\n\n'
              'Pause takes effect after the message being sent is finished.\n\n'
              'Keep the phone unlocked and do not use it while sending.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            '$value',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(color: color, fontWeight: FontWeight.bold),
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Shown once after a batch ends.
class BatchResultView extends ConsumerWidget {
  const BatchResultView({super.key, required this.end});

  final BatchEnd end;

  String? _explanation() => switch (end.reason) {
        'user' => 'You stopped the batch.',
        'too_many_failures' =>
          'It stopped by itself because several messages failed in a row. '
              'Check that WhatsApp opens normally and that the accessibility '
              'service is on, then try again.',
        'service_disconnected' => 'The accessibility service was turned off.',
        'interrupted' =>
          'The app or the sending service was interrupted. Messages that were '
              'in progress are marked "unconfirmed".',
        'internal_error' => 'An unexpected error stopped the batch.',
        _ => null,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final p = end.progress;
    final explanation = _explanation();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Icon(
          end.stopped ? Icons.stop_circle_outlined : Icons.check_circle,
          size: 64,
          color: end.stopped ? theme.colorScheme.outline : Colors.green,
        ),
        const SizedBox(height: 12),
        Text(
          end.stopped ? 'Batch stopped' : 'Batch finished',
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        if (explanation != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(explanation, textAlign: TextAlign.center),
          ),
        const SizedBox(height: 24),
        Card(
          child: Column(
            children: [
              _line('Messages in the batch', p.total),
              _line('Sent (send action started)', p.sent),
              _line('Failed', p.failed),
              _line('Unconfirmed', p.unconfirmed),
              _line('Not started', end.notSent),
            ],
          ),
        ),
        if (p.unconfirmed > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Unconfirmed messages may or may not have been sent. Check those '
              'chats in WhatsApp. Those contacts were not changed.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: ref.read(batchControllerProvider.notifier).dismissEnded,
          child: const Text('Done'),
        ),
      ],
    );
  }

  Widget _line(String label, int value) => ListTile(
        dense: true,
        title: Text(label),
        trailing:
            Text('$value', style: const TextStyle(fontWeight: FontWeight.bold)),
      );
}