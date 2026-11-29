import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/wa_models.dart';
import '../../../core/platform/whatsapp_platform.dart';
import '../../../core/providers.dart';
import '../../contacts/data/contact_repository.dart';
import '../../contacts/presentation/contact_providers.dart';
import '../../settings/application/send_settings.dart';
import '../data/attempt_repository.dart';
import '../domain/batch_plan.dart';
import '../domain/batch_state.dart';
import '../presentation/batch_providers.dart';

/// Runs a batch and keeps the database in step with the native service.
///
/// Rules:
///  * The plan (batch + one "pending" attempt per message) is saved BEFORE
///    WhatsApp is touched.
///  * A contact only becomes "Contacted" when the native "sent" event arrives.
///  * Events are applied one at a time, in order, and each one is safe to
///    apply twice. A durable event is acknowledged only after it was saved.
///  * After a restart, [recover] applies the events saved natively and closes
///    batches that were interrupted.
class BatchController extends Notifier<BatchRunState> {
  StreamSubscription<WaEvent>? _subscription;
  Timer? _watchdog;
  Future<void> _queue = Future.value();

  WhatsAppPlatform get _platform => ref.read(whatsAppPlatformProvider);
  AttemptRepository get _attempts => ref.read(attemptRepositoryProvider);
  ContactRepository get _contacts => ref.read(contactRepositoryProvider);

  @override
  BatchRunState build() {
    _subscription =
        _platform.events.listen((event) => _enqueue(() => _handle(event)));
    ref.onDispose(() {
      _subscription?.cancel();
      _watchdog?.cancel();
    });
    // Check what happened while the app was closed.
    Future.microtask(recover);
    return const BatchRunState();
  }

  // ---------------------------------------------------------- commands

  /// Saves the plan, then asks the native service to start.
  /// Throws [WaPlatformException] if it cannot start (nothing is sent then).
  Future<void> start(BatchPlan plan, SendSettings settings) async {
    if (state.phase != BatchPhase.idle) {
      throw StateError('A batch is already running');
    }
    if ((await _platform.getBatchStatus()).running) {
      throw const WaPlatformException('already_running');
    }

    final batchId = await _attempts.startBatch(templateId: plan.template.id);
    final attemptIds = await _attempts.createAttempts(
      batchId: batchId,
      templateId: plan.template.id,
      items: [
        for (final m in plan.messages)
          (contactId: m.contact.id!, message: m.text),
      ],
    );

    final items = <WaSendItem>[
      for (var i = 0; i < plan.messages.length; i++)
        WaSendItem(
          attemptId: attemptIds[i],
          contactId: plan.messages[i].contact.id!,
          phone: plan.messages[i].contact.phoneNormalized,
          message: plan.messages[i].text,
        ),
    ];

    // Set before the native call so the first events find the right state.
    state = BatchRunState(
      phase: BatchPhase.running,
      batchId: batchId,
      progress: BatchProgress(total: items.length),
    );

    try {
      await _platform.startBatch(
        items,
        WaBatchOptions(
          batchId: batchId,
          app: settings.app,
          minDelay: settings.minDelay,
          maxDelay: settings.maxDelay,
          maxConsecutiveFailures: settings.maxConsecutiveFailures,
        ),
      );
    } catch (_) {
      await _attempts.abandonBatch(batchId);
      state = const BatchRunState();
      rethrow;
    }
    _startWatchdog();
  }

  /// Takes effect between messages: the current one is finished first.
  Future<void> pause() async {
    if (state.phase != BatchPhase.running || state.pauseRequested) return;
    if (await _platform.pauseBatch()) {
      state = state.copyWith(pauseRequested: true);
    }
  }

  Future<void> resume() async {
    if (state.phase == BatchPhase.idle) return;
    if (await _platform.resumeBatch()) {
      state = state.copyWith(pauseRequested: false);
    }
  }

  Future<void> stop() async {
    if (state.phase == BatchPhase.idle || state.stopRequested) return;
    state = state.copyWith(stopRequested: true);
    try {
      await _platform.stopBatch();
    } catch (e) {
      state = state.copyWith(
        stopRequested: false,
        error: 'Could not stop the batch: $e',
      );
      return;
    }
    // Normally a "stopped" event arrives within a second. If the service was
    // turned off meanwhile, no event comes, so we check.
    Timer(const Duration(seconds: 6), () {
      if (state.phase != BatchPhase.idle) _checkNative();
    });
  }

  void dismissEnded() => state = state.copyWith(clearEnded: true);

  void dismissError() => state = state.copyWith(clearError: true);

  /// Applies what the native side kept while the app was closed, reconnects to
  /// a batch that is still running, and closes batches that were interrupted.
  Future<void> recover() => _enqueue(_recover);

  // ---------------------------------------------------------- recovery

  Future<void> _recover() async {
    try {
      // 1) Events saved natively while Flutter was not listening.
      for (final event in await _platform.getPendingEvents()) {
        await _handle(event);
      }

      // 2) A batch that is still running natively: reconnect to it.
      final native = await _platform.getBatchStatus();
      final nativeBatchId = native.batchId;
      if (native.running && nativeBatchId != null) {
        final counts = await _attempts.countsForBatch(nativeBatchId);
        state = BatchRunState(
          phase: native.paused ? BatchPhase.paused : BatchPhase.running,
          batchId: nativeBatchId,
          progress: _progressFrom(counts),
        );
        _startWatchdog();
        return;
      }

      // 3) Nothing runs natively. A batch the database still calls "running"
      //    was interrupted: whatever was in progress may or may not have been
      //    sent, so it is "unconfirmed", never re-sent automatically.
      final stale = await _attempts.runningBatchIds();
      if (stale.isEmpty) {
        _stopWatchdog();
        if (state.phase != BatchPhase.idle) {
          state = state.copyWith(
            phase: BatchPhase.idle,
            pauseRequested: false,
            stopRequested: false,
            clearCurrentName: true,
          );
        }
        return;
      }

      await _attempts.markInterruptedAsUnconfirmed();
      BatchEnd? last;
      for (final id in stale) {
        final counts = await _attempts.countsForBatch(id);
        await _attempts.discardPending(id);
        await _attempts.finishBatch(id, stopped: true);
        last = BatchEnd(
          batchId: id,
          stopped: true,
          reason: 'interrupted',
          progress: _progressFrom(counts),
          notSent: counts[AttemptStatus.pending] ?? 0,
        );
      }
      _stopWatchdog();
      state = BatchRunState(ended: last);
      _touchContacts();
    } catch (e) {
      state = state.copyWith(error: 'Could not check the last batch: $e');
    }
  }

  // ------------------------------------------------------------ events

  Future<void> _handle(WaEvent e) async {
    final batchId = e.batchId;
    // Events of the test on the setup screen (batch 0) are not ours.
    if (batchId == null || batchId == 0) {
      await _ack(e);
      return;
    }

    try {
      switch (e.type) {
        case WaEventType.started:
          break;

        case WaEventType.itemStarted:
          {
            final attemptId = e.attemptId;
            if (attemptId != null) await _attempts.markSending(attemptId);
            if (state.batchId == batchId) {
              final contactId = e.contactId;
              final contact =
                  contactId == null ? null : await _contacts.getById(contactId);
              state = state.copyWith(currentName: contact?.storeName ?? e.phone);
            }
          }

        case WaEventType.sent:
        case WaEventType.unconfirmed:
        case WaEventType.failed:
          {
            final attemptId = e.attemptId;
            if (attemptId != null) {
              await _attempts.recordResult(
                attemptId,
                _statusOf(e.type),
                reason: _reasonText(e),
              );
            }
            if (state.batchId == batchId) {
              final counts = await _attempts.countsForBatch(batchId);
              state = state.copyWith(
                progress: _progressFrom(counts),
                clearCurrentName: true,
              );
            }
            _touchContacts();
          }

        case WaEventType.paused:
          if (state.batchId == batchId) {
            state = state.copyWith(
                phase: BatchPhase.paused, pauseRequested: false);
          }

        case WaEventType.resumed:
          if (state.batchId == batchId) {
            state = state.copyWith(phase: BatchPhase.running);
          }

        case WaEventType.finished:
        case WaEventType.stopped:
          await _finalize(e);
      }
      await _ack(e);
    } on StateError {
      // The attempt no longer exists (its contact was deleted): nothing to
      // save, so the event can be acknowledged.
      await _ack(e);
    } catch (err) {
      // Not acknowledged: the event stays in the native outbox and is tried
      // again the next time the app starts.
      state = state.copyWith(
        error: 'Could not save a sending result ($err). It will be retried '
            'the next time the app starts.',
      );
    }
  }

  Future<void> _finalize(WaEvent e) async {
    final batchId = e.batchId!;
    final stopped = e.type == WaEventType.stopped;

    // A message that was in progress when the batch stopped: we cannot know
    // whether it left the phone.
    final inFlight = e.attemptId;
    if (stopped && inFlight != null) {
      await _attempts.recordResult(
        inFlight,
        AttemptStatus.unconfirmed,
        reason: 'stopped_in_flight',
      );
    }

    final counts = await _attempts.countsForBatch(batchId);
    final notSent = counts[AttemptStatus.pending] ?? 0;
    await _attempts.discardPending(batchId);
    await _attempts.finishBatch(batchId, stopped: stopped);
    _touchContacts();

    // An old batch closed while another one is on screen: database only.
    final other = state.batchId;
    if (other != null && other != batchId && state.phase != BatchPhase.idle) {
      return;
    }

    _stopWatchdog();
    state = BatchRunState(
      ended: BatchEnd(
        batchId: batchId,
        stopped: stopped,
        reason: e.reason,
        progress: _progressFrom(counts),
        notSent: notSent,
      ),
    );
  }

  // ----------------------------------------------------------- helpers

  AttemptStatus _statusOf(WaEventType type) => switch (type) {
        WaEventType.sent => AttemptStatus.sent,
        WaEventType.unconfirmed => AttemptStatus.unconfirmed,
        _ => AttemptStatus.failed,
      };

  /// The reason saved with the attempt. For WhatsApp dialogs and unexpected
  /// errors the native text is kept, to help find the cause later.
  String? _reasonText(WaEvent e) {
    final reason = e.reason;
    final detail = e.detail;
    if (reason == null) return null;
    final keepDetail =
        reason == 'whatsapp_dialog' || reason == 'exception';
    if (keepDetail && detail != null && detail.isNotEmpty) {
      final text = '$reason: $detail';
      return text.length > 200 ? text.substring(0, 200) : text;
    }
    return reason;
  }

  BatchProgress _progressFrom(Map<AttemptStatus, int> counts) => BatchProgress(
        total: counts.values.fold<int>(0, (a, b) => a + b),
        sent: counts[AttemptStatus.sent] ?? 0,
        unconfirmed: counts[AttemptStatus.unconfirmed] ?? 0,
        failed: counts[AttemptStatus.failed] ?? 0,
      );

  Future<void> _ack(WaEvent e) async {
    final seq = e.seq;
    if (seq == null) return;
    try {
      await _platform.ackEvents([seq]);
    } catch (_) {
      // Not acknowledged: it will simply be applied again (safe).
    }
  }

  /// Refresh the lists that show contact status.
  void _touchContacts() {
    ref.invalidate(contactListProvider);
    ref.invalidate(contactCountsProvider);
    ref.invalidate(contactProvider);
    ref.invalidate(eligibleCountProvider);
  }

  /// Runs jobs one after another, in order. A failing job never blocks the
  /// ones after it.
  Future<void> _enqueue(Future<void> Function() job) {
    final next = _queue.then((_) => job()).catchError((Object _) {});
    _queue = next;
    return next;
  }

  void _startWatchdog() {
    _watchdog ??=
        Timer.periodic(const Duration(seconds: 15), (_) => _checkNative());
  }

  void _stopWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  /// If the native service is no longer running while we think a batch is,
  /// look at what really happened.
  Future<void> _checkNative() async {
    if (state.phase == BatchPhase.idle) {
      _stopWatchdog();
      return;
    }
    try {
      final status = await _platform.getBatchStatus();
      if (!status.running) await recover();
    } catch (_) {
      // Try again at the next tick.
    }
  }
}

final batchControllerProvider =
    NotifierProvider<BatchController, BatchRunState>(BatchController.new);