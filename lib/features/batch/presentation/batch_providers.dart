import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/wa_models.dart';
import '../../../core/providers.dart';
import '../../contacts/domain/contact.dart';
import '../domain/batch_planner.dart';

final batchPlannerProvider = Provider((ref) => BatchPlanner(
      contacts: ref.watch(contactRepositoryProvider),
      attempts: ref.watch(attemptRepositoryProvider),
    ));

/// What is ready on this phone (accessibility, WhatsApp apps, battery).
final setupStatusProvider = FutureProvider.autoDispose<WaSetupStatus>(
  (ref) => ref.watch(whatsAppPlatformProvider).getSetupStatus(),
);

/// How many contacts with this status can be picked automatically.
final eligibleCountProvider =
    FutureProvider.autoDispose.family<int, ContactStatus>(
  (ref, status) =>
      ref.watch(contactRepositoryProvider).countEligibleForBatch(status),
);