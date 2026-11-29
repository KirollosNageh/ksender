import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/platform/wa_models.dart';

class SendSettings {
  const SendSettings({
    this.app = WhatsAppApp.messenger,
    this.minDelaySeconds = 60,
    this.maxDelaySeconds = 120,
    this.maxConsecutiveFailures = 3,
  });

  /// Pacing limits. The pause between two messages is random between
  /// [minDelaySeconds] and [maxDelaySeconds].
  static const minAllowedSeconds = 30;
  static const maxAllowedSeconds = 900;
  static const maxAllowedFailures = 10;

  final WhatsAppApp app;
  final int minDelaySeconds;
  final int maxDelaySeconds;

  /// The batch stops after this many technical failures in a row. 0 = never.
  final int maxConsecutiveFailures;

  Duration get minDelay => Duration(seconds: minDelaySeconds);
  Duration get maxDelay => Duration(seconds: maxDelaySeconds);

  SendSettings copyWith({
    WhatsAppApp? app,
    int? minDelaySeconds,
    int? maxDelaySeconds,
    int? maxConsecutiveFailures,
  }) =>
      SendSettings(
        app: app ?? this.app,
        minDelaySeconds: minDelaySeconds ?? this.minDelaySeconds,
        maxDelaySeconds: maxDelaySeconds ?? this.maxDelaySeconds,
        maxConsecutiveFailures:
            maxConsecutiveFailures ?? this.maxConsecutiveFailures,
      );

  /// Null when the settings are fine, otherwise a message for the user.
  String? validate() {
    if (minDelaySeconds < minAllowedSeconds) {
      return 'The shortest pause must be at least $minAllowedSeconds seconds.';
    }
    if (maxDelaySeconds < minDelaySeconds) {
      return 'The longest pause cannot be shorter than the shortest one.';
    }
    if (maxDelaySeconds > maxAllowedSeconds) {
      return 'The longest pause cannot be more than $maxAllowedSeconds seconds.';
    }
    if (maxConsecutiveFailures < 0 ||
        maxConsecutiveFailures > maxAllowedFailures) {
      return 'Failures in a row must be between 0 and $maxAllowedFailures.';
    }
    return null;
  }
}

class SendSettingsNotifier extends AsyncNotifier<SendSettings> {
  static const _kApp = 'send.app';
  static const _kMin = 'send.min_delay_s';
  static const _kMax = 'send.max_delay_s';
  static const _kFailures = 'send.max_failures';

  @override
  Future<SendSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    const defaults = SendSettings();
    final savedApp = prefs.getString(_kApp);
    return SendSettings(
      app: WhatsAppApp.values.firstWhere(
        (a) => a.packageName == savedApp,
        orElse: () => defaults.app,
      ),
      minDelaySeconds: prefs.getInt(_kMin) ?? defaults.minDelaySeconds,
      maxDelaySeconds: prefs.getInt(_kMax) ?? defaults.maxDelaySeconds,
      maxConsecutiveFailures:
          prefs.getInt(_kFailures) ?? defaults.maxConsecutiveFailures,
    );
  }

  Future<void> save(SendSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApp, settings.app.packageName);
    await prefs.setInt(_kMin, settings.minDelaySeconds);
    await prefs.setInt(_kMax, settings.maxDelaySeconds);
    await prefs.setInt(_kFailures, settings.maxConsecutiveFailures);
    state = AsyncData(settings);
  }
}

final sendSettingsProvider =
    AsyncNotifierProvider<SendSettingsNotifier, SendSettings>(
  SendSettingsNotifier.new,
);