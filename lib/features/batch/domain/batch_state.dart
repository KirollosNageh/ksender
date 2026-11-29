enum BatchPhase { idle, running, paused }

class BatchProgress {
  const BatchProgress({
    this.total = 0,
    this.sent = 0,
    this.unconfirmed = 0,
    this.failed = 0,
  });

  final int total;

  /// The send action started (the message box was emptied).
  final int sent;
  final int unconfirmed;
  final int failed;

  int get processed => sent + unconfirmed + failed;
  int get remaining => total > processed ? total - processed : 0;
  double get fraction =>
      total == 0 ? 0 : (processed / total).clamp(0.0, 1.0).toDouble();
}

/// How a batch ended. Shown once, after it ends.
class BatchEnd {
  const BatchEnd({
    required this.batchId,
    required this.stopped,
    required this.progress,
    required this.notSent,
    this.reason,
  });

  final int batchId;

  /// False when the batch ran through every message.
  final bool stopped;

  /// user, too_many_failures, service_disconnected, interrupted, internal_error
  final String? reason;
  final BatchProgress progress;

  /// Messages that never started.
  final int notSent;
}

class BatchRunState {
  const BatchRunState({
    this.phase = BatchPhase.idle,
    this.batchId,
    this.progress = const BatchProgress(),
    this.currentName,
    this.pauseRequested = false,
    this.stopRequested = false,
    this.ended,
    this.error,
  });

  final BatchPhase phase;
  final int? batchId;
  final BatchProgress progress;

  /// The contact being sent to right now.
  final String? currentName;
  final bool pauseRequested;
  final bool stopRequested;
  final BatchEnd? ended;
  final String? error;

  BatchRunState copyWith({
    BatchPhase? phase,
    BatchProgress? progress,
    String? currentName,
    bool clearCurrentName = false,
    bool? pauseRequested,
    bool? stopRequested,
    BatchEnd? ended,
    bool clearEnded = false,
    String? error,
    bool clearError = false,
  }) =>
      BatchRunState(
        phase: phase ?? this.phase,
        batchId: batchId,
        progress: progress ?? this.progress,
        currentName: clearCurrentName ? null : (currentName ?? this.currentName),
        pauseRequested: pauseRequested ?? this.pauseRequested,
        stopRequested: stopRequested ?? this.stopRequested,
        ended: clearEnded ? null : (ended ?? this.ended),
        error: clearError ? null : (error ?? this.error),
      );
}