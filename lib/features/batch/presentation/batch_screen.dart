import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/batch_controller.dart';
import '../domain/batch_state.dart';
import 'batch_run_view.dart';
import 'batch_setup_view.dart';

class BatchScreen extends ConsumerWidget {
  const BatchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(batchControllerProvider);

    final Widget body;
    if (state.phase != BatchPhase.idle) {
      body = const BatchRunView();
    } else if (state.ended != null) {
      body = BatchResultView(end: state.ended!);
    } else {
      body = const BatchSetupView();
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Send messages')),
      body: Column(
        children: [
          if (state.error != null)
            MaterialBanner(
              content: Text(state.error!),
              leading: const Icon(Icons.error_outline),
              actions: [
                TextButton(
                  onPressed: () =>
                      ref.read(batchControllerProvider.notifier).dismissError(),
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(child: body),
        ],
      ),
    );
  }
}