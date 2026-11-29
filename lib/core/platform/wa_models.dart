/// The two WhatsApp apps we can drive.
enum WhatsAppApp {
  messenger('com.whatsapp', 'WhatsApp'),
  business('com.whatsapp.w4b', 'WhatsApp Business');

  const WhatsAppApp(this.packageName, this.label);

  final String packageName;
  final String label;
}

/// What is ready on this phone. Read from Android.
class WaSetupStatus {
  const WaSetupStatus({
    required this.accessibilityEnabled,
    required this.accessibilityConnected,
    required this.messengerInstalled,
    required this.businessInstalled,
    required this.ignoringBatteryOptimizations,
    required this.sdkInt,
  });

  /// Switched on in Android settings.
  final bool accessibilityEnabled;

  /// Running right now. Can be false for a moment after the app starts.
  final bool accessibilityConnected;
  final bool messengerInstalled;
  final bool businessInstalled;
  final bool ignoringBatteryOptimizations;
  final int sdkInt;

  bool get accessibilityReady => accessibilityEnabled && accessibilityConnected;

  bool isInstalled(WhatsAppApp app) => switch (app) {
        WhatsAppApp.messenger => messengerInstalled,
        WhatsAppApp.business => businessInstalled,
      };

  factory WaSetupStatus.fromMap(Map<Object?, Object?> m) => WaSetupStatus(
        accessibilityEnabled: m['accessibilityEnabled'] == true,
        accessibilityConnected: m['accessibilityConnected'] == true,
        messengerInstalled: m['messengerInstalled'] == true,
        businessInstalled: m['businessInstalled'] == true,
        ignoringBatteryOptimizations: m['ignoringBatteryOptimizations'] == true,
        sdkInt: (m['sdkInt'] as num?)?.toInt() ?? 0,
      );
}

/// One message for the native service.
class WaSendItem {
  const WaSendItem({
    required this.attemptId,
    required this.contactId,
    required this.phone,
    required this.message,
  });

  final int attemptId; // row in send_attempts
  final int contactId; // row in contacts
  final String phone; // digits only, with country code
  final String message; // final text, placeholders already replaced

  Map<String, Object?> toMap() => {
        'attemptId': attemptId,
        'contactId': contactId,
        'phone': phone,
        'message': message,
      };
}

class WaBatchOptions {
  const WaBatchOptions({
    required this.batchId,
    required this.app,
    this.minDelay = const Duration(seconds: 30),
    this.maxDelay = const Duration(seconds: 60),
    this.maxConsecutiveFailures = 3,
  });

  final int batchId;
  final WhatsAppApp app;
  final Duration minDelay;
  final Duration maxDelay;

  /// The batch stops after this many technical failures in a row. 0 = never.
  final int maxConsecutiveFailures;
}

class WaBatchStatus {
  const WaBatchStatus({
    required this.running,
    required this.paused,
    this.batchId,
    this.attemptId,
  });

  final bool running;
  final bool paused;
  final int? batchId;
  final int? attemptId;

  factory WaBatchStatus.fromMap(Map<Object?, Object?> m) => WaBatchStatus(
        running: m['running'] == true,
        paused: m['paused'] == true,
        batchId: (m['batchId'] as num?)?.toInt(),
        attemptId: (m['attemptId'] as num?)?.toInt(),
      );
}

enum WaEventType {
  started('started'),
  itemStarted('item_started'),
  sent('sent'),
  unconfirmed('unconfirmed'),
  failed('failed'),
  paused('paused'),
  resumed('resumed'),
  finished('finished'),
  stopped('stopped');

  const WaEventType(this.wire);

  final String wire;

  static WaEventType? fromWire(String? value) {
    for (final type in values) {
      if (type.wire == value) return type;
    }
    return null;
  }
}

/// An event coming from the native service.
class WaEvent {
  const WaEvent({
    required this.type,
    this.seq,
    this.batchId,
    this.index,
    this.total,
    this.attemptId,
    this.contactId,
    this.phone,
    this.reason,
    this.detail,
    this.time,
  });

  final WaEventType type;

  /// Set for "durable" events. After saving such an event in the database,
  /// acknowledge it with [WhatsAppPlatform.ackEvents].
  final int? seq;
  final int? batchId;
  final int? index; // 0-based position of the message in the batch
  final int? total;
  final int? attemptId;
  final int? contactId;
  final String? phone;
  final String? reason;
  final String? detail;
  final DateTime? time;

  bool get isDurable => seq != null;

  bool get isItemResult =>
      type == WaEventType.sent ||
      type == WaEventType.unconfirmed ||
      type == WaEventType.failed;

  /// Returns null for anything that is not a known event.
  static WaEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final type = WaEventType.fromWire(raw['status'] as String?);
    if (type == null) return null;
    int? number(String key) => (raw[key] as num?)?.toInt();
    final time = number('time');
    return WaEvent(
      type: type,
      seq: number('seq'),
      batchId: number('batchId'),
      index: number('index'),
      total: number('total'),
      attemptId: number('attemptId'),
      contactId: number('contactId'),
      phone: raw['phone'] as String?,
      reason: raw['reason'] as String?,
      detail: raw['detail'] as String?,
      time: time == null ? null : DateTime.fromMillisecondsSinceEpoch(time),
    );
  }
}

/// An error reported by the native side, with a message safe to show.
class WaPlatformException implements Exception {
  const WaPlatformException(this.code, [this.details]);

  final String code;
  final String? details;

  String get message => switch (code) {
        'accessibility_disabled' =>
          'The accessibility service is not running. Turn it on in Android '
              'settings first.',
        'app_not_installed' =>
          'The selected WhatsApp app is not installed on this phone.',
        'already_running' => 'A batch is already running.',
        'invalid_package' => 'Unsupported WhatsApp app.',
        'invalid_items' =>
          'Some messages or phone numbers are missing or invalid.',
        _ => 'Unexpected error ($code${details == null ? '' : ': $details'}).',
      };

  @override
  String toString() => message;
}