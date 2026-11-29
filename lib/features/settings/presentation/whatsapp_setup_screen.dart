import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/wa_models.dart';
import '../../../core/providers.dart';

/// Temporary screen: shows what is ready for sending and lets you send ONE
/// test message. Becomes part of the Settings screen in Phase 8.
class WhatsAppSetupScreen extends ConsumerStatefulWidget {
  const WhatsAppSetupScreen({super.key});

  @override
  ConsumerState<WhatsAppSetupScreen> createState() =>
      _WhatsAppSetupScreenState();
}

class _WhatsAppSetupScreenState extends ConsumerState<WhatsAppSetupScreen>
    with WidgetsBindingObserver {
  final _phone = TextEditingController();
  final _message =
      TextEditingController(text: 'Test message from Leads Manager');
  final List<String> _log = [];

  WaSetupStatus? _status;
  String? _statusError;
  WhatsAppApp _app = WhatsAppApp.messenger;
  bool _running = false;
  StreamSubscription<WaEvent>? _subscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _subscription =
        ref.read(whatsAppPlatformProvider).events.listen(_onEvent);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    _phone.dispose();
    _message.dispose();
    super.dispose();
  }

  /// When the user comes back from Android settings, check again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final status = await ref.read(whatsAppPlatformProvider).getSetupStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _statusError = null;
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _statusError =
          'The native code is not loaded. Stop the app and run it again '
          '(hot reload does not include Kotlin changes).');
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusError = 'Could not read the status: $e');
    }
  }

  void _onEvent(WaEvent event) {
    if (!mounted) return;
    setState(() {
      _log.insert(0, _describe(event));
      if (_log.length > 40) _log.removeLast();
      if (event.type == WaEventType.finished ||
          event.type == WaEventType.stopped) {
        _running = false;
      }
    });
    // Test events are not saved anywhere, so acknowledge them right away.
    final seq = event.seq;
    if (seq != null) {
      ref.read(whatsAppPlatformProvider).ackEvents([seq]).catchError((_) {});
    }
  }

  String _describe(WaEvent e) {
    final parts = <String>[e.type.wire];
    if (e.index != null && e.total != null) {
      parts.add('${e.index! + 1}/${e.total}');
    }
    if (e.reason != null) parts.add('reason: ${e.reason}');
    if (e.detail != null) parts.add('detail: ${e.detail}');
    return parts.join(' · ');
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _sendTest() async {
    final platform = ref.read(whatsAppPlatformProvider);
    final phone = ref.read(phoneNormalizerProvider).parse(_phone.text);
    if (!phone.isValid) {
      _say(phone.error!.message);
      return;
    }
    final message = _message.text.trim();
    if (message.isEmpty) {
      _say('Write a test message first.');
      return;
    }
    final status = _status;
    if (status == null || !status.accessibilityReady) {
      _say('Turn on the accessibility service first.');
      return;
    }
    if (!status.isInstalled(_app)) {
      _say('${_app.label} is not installed on this phone.');
      return;
    }

    setState(() {
      _log.clear();
      _running = true;
    });
    try {
      await platform.startBatch(
        [
          WaSendItem(
            attemptId: 0,
            contactId: 0,
            phone: phone.normalized!,
            message: message,
          ),
        ],
        WaBatchOptions(batchId: 0, app: _app),
      );
    } on WaPlatformException catch (e) {
      if (!mounted) return;
      setState(() => _running = false);
      _say(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = _status;

    return Scaffold(
      appBar: AppBar(
        title: const Text('WhatsApp setup'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_statusError != null)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _statusError!,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer),
                ),
              ),
            ),

          // ---- Accessibility
          _section(
            'Accessibility service (required)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatusTile(
                  ok: status?.accessibilityReady ?? false,
                  title: status == null
                      ? 'Checking...'
                      : status.accessibilityReady
                          ? 'Enabled and running'
                          : status.accessibilityEnabled
                              ? 'Enabled, starting... (refresh in a moment)'
                              : 'Not enabled',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Android does not let an app press buttons inside another '
                  'app unless you allow it. This app uses that permission only '
                  'inside WhatsApp, to open a chat, put your approved message '
                  'in the box and press Send. You can switch it off at any '
                  'time.',
                ),
                const SizedBox(height: 12),
                Text('How to enable it', style: theme.textTheme.titleSmall),
                const SizedBox(height: 4),
                const Text(
                  '1. Tap the button below.\n'
                  '2. Open "Installed apps" (or "Downloaded apps").\n'
                  '3. Choose "Leads Manager WhatsApp Sender".\n'
                  '4. Turn it on and confirm.\n'
                  '5. If the switch is greyed out (Android 13+): open the '
                  'app info of this app, tap the ⋮ menu, choose "Allow '
                  'restricted settings", then repeat steps 1-4.\n'
                  '6. Come back here.',
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => ref
                      .read(whatsAppPlatformProvider)
                      .openAccessibilitySettings(),
                  icon: const Icon(Icons.settings_accessibility),
                  label: const Text('Open accessibility settings'),
                ),
              ],
            ),
          ),

          // ---- WhatsApp app choice
          _section(
            'WhatsApp app',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<WhatsAppApp>(
                  segments: [
                    for (final app in WhatsAppApp.values)
                      ButtonSegment(value: app, label: Text(app.label)),
                  ],
                  selected: {_app},
                  onSelectionChanged: (s) => setState(() => _app = s.first),
                ),
                const SizedBox(height: 8),
                _StatusTile(
                  ok: status?.messengerInstalled ?? false,
                  title: 'WhatsApp',
                  subtitle: (status?.messengerInstalled ?? false)
                      ? 'Installed'
                      : 'Not installed',
                ),
                _StatusTile(
                  ok: status?.businessInstalled ?? false,
                  title: 'WhatsApp Business',
                  subtitle: (status?.businessInstalled ?? false)
                      ? 'Installed'
                      : 'Not installed',
                ),
              ],
            ),
          ),

          // ---- Battery
          _section(
            'Battery and screen',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _StatusTile(
                  ok: status?.ignoringBatteryOptimizations ?? false,
                  title: (status?.ignoringBatteryOptimizations ?? false)
                      ? 'Battery optimization is off for this app'
                      : 'Battery optimization may stop long batches',
                ),
                const SizedBox(height: 8),
                const Text(
                  'During a batch keep the phone plugged in and UNLOCKED. The '
                  'app turns the screen on, but it cannot get past a lock '
                  'screen. Do not use the phone while messages are sent.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(whatsAppPlatformProvider).openBatterySettings(),
                  icon: const Icon(Icons.battery_saver),
                  label: const Text('Open battery settings'),
                ),
              ],
            ),
          ),

          // ---- Test
          _section(
            'Send a test message',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This sends a REAL message. Use your own number: WhatsApp '
                  'opens a chat with yourself.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'Phone with country code, e.g. +966...',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _message,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Message',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _running ? null : _sendTest,
                        icon: const Icon(Icons.send),
                        label: Text(_running ? 'Sending...' : 'Send test'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: _running
                          ? () => ref.read(whatsAppPlatformProvider).stopBatch()
                          : null,
                      child: const Text('Stop'),
                    ),
                  ],
                ),
                if (_log.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Events', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      _log.join('\n'),
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => Clipboard.setData(
                        ClipboardData(text: _log.reversed.join('\n'))),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Copy events'),
                  ),
                ],
              ],
            ),
          ),

          // ---- What the results mean
          _section(
            'What the results mean',
            const Text(
              'sent: the Send button was pressed and the message box was '
              'emptied. The contact becomes "Contacted". This does NOT prove '
              'the message was delivered (for example, if the phone is '
              'offline WhatsApp still empties the box).\n\n'
              'unconfirmed: the button was pressed but we could not confirm '
              'it. The contact is left unchanged: check it manually.\n\n'
              'failed: the message was not sent (for example, the number is '
              'not on WhatsApp).',
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, Widget child) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              child,
            ],
          ),
        ),
      );
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({required this.ok, required this.title, this.subtitle});

  final bool ok;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        ok ? Icons.check_circle : Icons.cancel,
        color: ok ? Colors.green : Theme.of(context).colorScheme.error,
      ),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
    );
  }
}