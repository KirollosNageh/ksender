import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/wa_models.dart';
import '../../contacts/domain/contact.dart';
import '../../contacts/presentation/contact_labels.dart';
import '../../settings/application/send_settings.dart';
import '../../templates/domain/message_template.dart';
import '../../templates/presentation/template_providers.dart';
import 'batch_confirm_screen.dart';
import 'batch_providers.dart';
import 'manual_selection_screen.dart';

/// Step 1: choose the template, the contacts and the pacing.
class BatchSetupView extends ConsumerStatefulWidget {
  const BatchSetupView({super.key});

  @override
  ConsumerState<BatchSetupView> createState() => _BatchSetupViewState();
}

class _BatchSetupViewState extends ConsumerState<BatchSetupView> {
  static const _maxBatchSize = 500;

  int? _templateId;
  ContactStatus _status = ContactStatus.notContacted;
  bool _manual = false;
  Set<int> _manualIds = {};
  WhatsAppApp _app = WhatsAppApp.messenger;

  final _count = TextEditingController(text: '5');
  final _minDelay = TextEditingController();
  final _maxDelay = TextEditingController();
  final _maxFailures = TextEditingController();

  bool _settingsLoaded = false;
  bool _planning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _count.dispose();
    _minDelay.dispose();
    _maxDelay.dispose();
    _maxFailures.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final s = await ref.read(sendSettingsProvider.future);
    if (!mounted) return;
    setState(() {
      _app = s.app;
      _minDelay.text = '${s.minDelaySeconds}';
      _maxDelay.text = '${s.maxDelaySeconds}';
      _maxFailures.text = '${s.maxConsecutiveFailures}';
      _settingsLoaded = true;
    });
  }

  SendSettings _readSettings() => SendSettings(
        app: _app,
        minDelaySeconds: int.tryParse(_minDelay.text.trim()) ?? 0,
        maxDelaySeconds: int.tryParse(_maxDelay.text.trim()) ?? 0,
        maxConsecutiveFailures: int.tryParse(_maxFailures.text.trim()) ?? -1,
      );

  Future<void> _chooseContacts() async {
    final result = await Navigator.of(context).push<Set<int>>(
      MaterialPageRoute(
        builder: (_) => ManualSelectionScreen(initial: _manualIds),
      ),
    );
    if (result != null && mounted) setState(() => _manualIds = result);
  }

  Future<void> _review(MessageTemplate? template) async {
    setState(() => _error = null);

    if (template == null) {
      setState(() => _error = 'Create a message template first.');
      return;
    }
    final settings = _readSettings();
    final problem = settings.validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    int? count;
    if (_manual) {
      if (_manualIds.isEmpty) {
        setState(() => _error = 'Choose at least one contact.');
        return;
      }
    } else {
      count = int.tryParse(_count.text.trim());
      if (count == null || count < 1 || count > _maxBatchSize) {
        setState(() =>
            _error = 'Enter a number of contacts between 1 and $_maxBatchSize.');
        return;
      }
    }

    setState(() => _planning = true);
    try {
      await ref.read(sendSettingsProvider.notifier).save(settings);
      final planner = ref.read(batchPlannerProvider);
      final plan = _manual
          ? await planner.planManual(template: template, contactIds: _manualIds)
          : await planner.planAutomatic(
              template: template, status: _status, count: count!);
      if (!mounted) return;
      setState(() => _planning = false);

      if (plan.isEmpty) {
        setState(() => _error = plan.skipped.isEmpty
            ? 'No contacts are available for this choice.'
            : 'None of the ${plan.skipped.length} contacts can be sent: '
                '${plan.skipped.first.reason}. Check the template.');
        return;
      }

      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => BatchConfirmScreen(plan: plan, settings: settings),
      ));
      ref.invalidate(eligibleCountProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _planning = false;
        _error = 'Could not prepare the batch: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final templates = ref.watch(templateListProvider);

    return templates.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load templates: $e')),
      data: (list) {
        MessageTemplate? selected;
        for (final t in list) {
          if (t.id == _templateId) selected = t;
        }
        selected ??= list.isEmpty ? null : list.first;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ---- Template
            _card(
              'Message template',
              list.isEmpty
                  ? const Text(
                      'You have no templates yet. Create one in the '
                      'Templates tab.')
                  : InputDecorator(
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: selected!.id,
                          isExpanded: true,
                          items: [
                            for (final t in list)
                              DropdownMenuItem(
                                value: t.id,
                                child: Text(t.name,
                                    overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (id) => setState(() => _templateId = id),
                        ),
                      ),
                    ),
            ),

            // ---- Contacts
            _card(
              'Contacts',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Automatic')),
                      ButtonSegment(value: true, label: Text('Choose manually')),
                    ],
                    selected: {_manual},
                    onSelectionChanged: (s) =>
                        setState(() => _manual = s.first),
                  ),
                  const SizedBox(height: 12),
                  if (_manual) ...[
                    Text(
                      _manualIds.isEmpty
                          ? 'No contacts chosen yet.'
                          : '${_manualIds.length} contacts chosen.',
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _chooseContacts,
                      icon: const Icon(Icons.checklist),
                      label: const Text('Choose contacts'),
                    ),
                  ] else ...[
                    Text('Take contacts that are:',
                        style: theme.textTheme.bodySmall),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final status in ContactStatus.values)
                          ChoiceChip(
                            label: Text(statusLabel(status)),
                            selected: _status == status,
                            onSelected: (_) => setState(() => _status = status),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      ref.watch(eligibleCountProvider(_status)).maybeWhen(
                            data: (n) => '$n contacts available',
                            orElse: () => '',
                          ),
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _count,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'How many contacts',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (_status == ContactStatus.contacted)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'These contacts were already messaged: they will '
                          'receive another message.',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error),
                        ),
                      ),
                  ],
                ],
              ),
            ),

            // ---- Sending settings
            _card(
              'Sending settings',
              !_settingsLoaded
                  ? const LinearProgressIndicator()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SegmentedButton<WhatsAppApp>(
                          segments: [
                            for (final app in WhatsAppApp.values)
                              ButtonSegment(value: app, label: Text(app.label)),
                          ],
                          selected: {_app},
                          onSelectionChanged: (s) =>
                              setState(() => _app = s.first),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _minDelay,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Pause from (s)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _maxDelay,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Pause to (s)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Messages are sent one at a time, with a random '
                          'pause between them.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _maxFailures,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Stop after this many failures in a row',
                            helperText: '0 = never stop automatically',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                    ),
            ),

            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),

            FilledButton.icon(
              onPressed: (_planning || !_settingsLoaded)
                  ? null
                  : () => _review(selected),
              icon: _planning
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.preview),
              label: Text(_planning ? 'Preparing...' : 'Review messages'),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }

  Widget _card(String title, Widget child) => Card(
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
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      );
}