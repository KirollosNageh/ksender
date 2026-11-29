import 'package:flutter/material.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/wa_models.dart';
import '../../../core/providers.dart';
import '../../settings/application/send_settings.dart';
import '../../templates/domain/template_renderer.dart';
import '../../templates/presentation/message_preview.dart';
import '../application/batch_controller.dart';
import '../domain/batch_plan.dart';
import 'batch_providers.dart';

/// Step 2: review every message and confirm. Nothing is sent before the
/// button at the bottom is pressed.
class BatchConfirmScreen extends ConsumerStatefulWidget {
  const BatchConfirmScreen({
    super.key,
    required this.plan,
    required this.settings,
  });

  final BatchPlan plan;
  final SendSettings settings;

  @override
  ConsumerState<BatchConfirmScreen> createState() => _BatchConfirmScreenState();
}

class _BatchConfirmScreenState extends ConsumerState<BatchConfirmScreen>
    with WidgetsBindingObserver {
  bool _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from Android settings: check the setup again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(setupStatusProvider);
    }
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    if (minutes < 1) return 'less than a minute';
    if (minutes < 60) return 'about $minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? 'about $hours h' : 'about $hours h $rest min';
  }

  Duration _estimate() {
    final n = widget.plan.messages.length;
    final averagePause =
        (widget.settings.minDelaySeconds + widget.settings.maxDelaySeconds) / 2;
    // About 25 seconds of work per message plus the pauses between them.
    final seconds = n * 25 + (n - 1) * averagePause;
    return Duration(seconds: seconds.round());
  }

  Future<void> _start() async {
    final n = widget.plan.messages.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Start sending?'),
        content: Text(
          '${widget.settings.app.label} will open and send $n '
          '${n == 1 ? 'message' : 'messages'}, one by one.\n\n'
          'Keep the phone unlocked and plugged in, and do not use it while '
          'messages are being sent. You can stop at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Start'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await ref
          .read(batchControllerProvider.notifier)
          .start(widget.plan, widget.settings);
      if (!mounted) return;
      Navigator.of(context).pop(); // the Batch tab now shows the progress
    } on WaPlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Could not start: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = widget.plan;
    final settings = widget.settings;
    final status = ref.watch(setupStatusProvider);
    final setup = status.maybeWhen(data: (s) => s, orElse: () => null);

    final accessibilityOk = setup?.accessibilityReady ?? false;
    final appOk = setup?.isInstalled(settings.app) ?? false;
    final ready = accessibilityOk && appOk;

    final alreadyContacted = plan.messages.where((m) => m.alreadyContacted).length;
    final unconfirmed =
        plan.messages.where((m) => m.previousUnconfirmed).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Confirm')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---- Summary
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${plan.messages.length} '
                    '${plan.messages.length == 1 ? 'message' : 'messages'}',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text('Template: ${plan.template.name}'),
                  Text('App: ${settings.app.label}'),
                  Text('Pause between messages: '
                      '${settings.minDelaySeconds}–${settings.maxDelaySeconds} s'),
                  Text('Estimated time: ${_formatDuration(_estimate())}'),
                  if (plan.hasFewerThanRequested)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'You asked for ${plan.requested}, but only '
                        '${plan.messages.length} contacts can be sent.',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.error),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // ---- Readiness
          if (status.isLoading && setup == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            ),
          if (status.hasError)
            _notice(
              Icons.error_outline,
              'Could not check the phone setup: ${status.error}',
              error: true,
            ),
          if (setup != null && !accessibilityOk)
            _notice(
              Icons.settings_accessibility,
              'The accessibility service is not running. Turn it on, then '
              'come back here.',
              error: true,
              action: TextButton(
                onPressed: () => ref
                    .read(whatsAppPlatformProvider)
                    .openAccessibilitySettings(),
                child: const Text('Open settings'),
              ),
            ),
          if (setup != null && !appOk)
            _notice(
              Icons.app_blocking,
              '${settings.app.label} is not installed on this phone.',
              error: true,
            ),
          if (setup != null && !setup.ignoringBatteryOptimizations)
            _notice(
              Icons.battery_alert,
              'Battery optimization is on. For long batches, turn it off for '
              'this app in the Settings tab.',
            ),
          if (alreadyContacted > 0)
            _notice(
              Icons.info_outline,
              '$alreadyContacted of these contacts were already messaged. '
              'They will receive another message.',
            ),
          if (unconfirmed > 0)
            _notice(
              Icons.help_outline,
              '$unconfirmed contacts had an earlier attempt that could not be '
              'confirmed. The message may already have been sent.',
              error: true,
            ),

          // ---- Skipped
          if (plan.skipped.isNotEmpty)
            Card(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('Skipped (${plan.skipped.length})'),
                subtitle: const Text('These contacts will not be messaged'),
                children: [
                  for (final s in plan.skipped)
                    ListTile(
                      dense: true,
                      title: Text(s.contact.storeName),
                      subtitle: Text(s.reason),
                    ),
                ],
              ),
            ),

          // ---- Messages
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text('Messages', style: theme.textTheme.titleMedium),
          ),
          for (final m in plan.messages)
            Card(
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(m.contact.storeName,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '+${m.contact.phoneNormalized}'
                  '${m.alreadyContacted ? ' · already contacted' : ''}'
                  '${m.previousUnconfirmed ? ' · earlier attempt unconfirmed' : ''}',
                  textDirection: TextDirection.ltr,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  MessagePreview(message: RenderedMessage(text: m.text)),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (ready && !_starting) ? _start : null,
                  icon: _starting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text(_starting
                      ? 'Starting...'
                      : 'Start sending ${plan.messages.length}'),
                ),
              ),
              if (!ready && setup != null)
                TextButton(
                  onPressed: () => ref.invalidate(setupStatusProvider),
                  child: const Text('Check again'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notice(IconData icon, String text,
      {bool error = false, Widget? action}) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: error ? colors.errorContainer : colors.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon,
                color: error ? colors.onErrorContainer : colors.onSurface),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: error ? colors.onErrorContainer : colors.onSurface,
                ),
              ),
            ),
            if (action != null) action,
          ],
        ),
      ),
    );
  }
}