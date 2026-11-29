import 'package:flutter/services.dart';

import 'wa_models.dart';

/// The only door between Flutter and the native WhatsApp service.
/// It is an interface so tests can use a fake (Phase 9).
abstract class WhatsAppPlatform {
  Future<WaSetupStatus> getSetupStatus();
  Future<void> openAccessibilitySettings();
  Future<void> openBatterySettings();

  /// Throws [WaPlatformException] if the batch cannot start.
  Future<void> startBatch(List<WaSendItem> items, WaBatchOptions options);

  /// Pause takes effect between messages: the current message is finished.
  Future<bool> pauseBatch();
  Future<bool> resumeBatch();
  Future<void> stopBatch();
  Future<WaBatchStatus> getBatchStatus();

  /// Events saved natively that Flutter has not acknowledged yet.
  Future<List<WaEvent>> getPendingEvents();
  Future<void> ackEvents(Iterable<int> seqs);

  /// Live events.
  Stream<WaEvent> get events;
}

class MethodChannelWhatsAppPlatform implements WhatsAppPlatform {
  static const _method = MethodChannel('com.example.ksender/wa');
  static const _eventChannel = EventChannel('com.example.ksender/wa_events');

  Stream<WaEvent>? _events;

  @override
  Stream<WaEvent> get events => _events ??= _eventChannel
      .receiveBroadcastStream()
      .map(WaEvent.fromMap)
      .where((e) => e != null)
      .map((e) => e!);

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _method.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw WaPlatformException(e.code, e.message);
    }
  }

  @override
  Future<WaSetupStatus> getSetupStatus() async {
    final map = await _invoke<Map<Object?, Object?>>('getSetupStatus');
    return WaSetupStatus.fromMap(map ?? const {});
  }

  @override
  Future<void> openAccessibilitySettings() =>
      _invoke<bool>('openAccessibilitySettings');

  @override
  Future<void> openBatterySettings() => _invoke<bool>('openBatterySettings');

  @override
  Future<void> startBatch(List<WaSendItem> items, WaBatchOptions options) =>
      _invoke<bool>('startBatch', {
        'batchId': options.batchId,
        'package': options.app.packageName,
        'minDelayMs': options.minDelay.inMilliseconds,
        'maxDelayMs': options.maxDelay.inMilliseconds,
        'maxConsecutiveFailures': options.maxConsecutiveFailures,
        'items': items.map((i) => i.toMap()).toList(),
      });

  @override
  Future<bool> pauseBatch() async => await _invoke<bool>('pauseBatch') ?? false;

  @override
  Future<bool> resumeBatch() async =>
      await _invoke<bool>('resumeBatch') ?? false;

  @override
  Future<void> stopBatch() => _invoke<bool>('stopBatch');

  @override
  Future<WaBatchStatus> getBatchStatus() async {
    final map = await _invoke<Map<Object?, Object?>>('getBatchStatus');
    return WaBatchStatus.fromMap(map ?? const {});
  }

  @override
  Future<List<WaEvent>> getPendingEvents() async {
    final list = await _invoke<List<Object?>>('getPendingEvents');
    return [
      for (final raw in list ?? const <Object?>[])
        if (WaEvent.fromMap(raw) case final event?) event,
    ];
  }

  @override
  Future<void> ackEvents(Iterable<int> seqs) {
    final list = seqs.toList();
    if (list.isEmpty) return Future.value();
    return _invoke<bool>('ackEvents', {'seqs': list});
  }
}