import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/batch/data/attempt_repository.dart';
import '../features/batch/data/reply_repository.dart';
import '../features/contacts/data/contact_repository.dart';
import '../features/import/data/google_sheet_fetcher.dart';
import '../features/import/data/import_repository.dart';
import '../features/import/domain/import_preview.dart';
import '../features/templates/data/template_repository.dart';
import 'database/app_database.dart';
import 'platform/whatsapp_platform.dart';
import 'utils/phone_normalizer.dart';

/// Set in main() once the database is open.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider was not overridden'),
);

final contactRepositoryProvider = Provider(
    (ref) => ContactRepository(ref.watch(appDatabaseProvider).db));

final templateRepositoryProvider = Provider(
    (ref) => TemplateRepository(ref.watch(appDatabaseProvider).db));

final attemptRepositoryProvider = Provider(
    (ref) => AttemptRepository(ref.watch(appDatabaseProvider).db));

final replyRepositoryProvider =
    Provider((ref) => ReplyRepository(ref.watch(appDatabaseProvider).db));

final phoneNormalizerProvider = Provider((ref) => const PhoneNormalizer());

final importRepositoryProvider = Provider(
    (ref) => ImportRepository(ref.watch(appDatabaseProvider).db));

final googleSheetFetcherProvider = Provider((ref) => GoogleSheetFetcher());

final importPlannerProvider = Provider((ref) => ImportPlanner(
      normalizer: ref.watch(phoneNormalizerProvider),
      findExisting:
          ref.watch(contactRepositoryProvider).findByNormalizedPhones,
    ));

/// The bridge to the native WhatsApp service.
final whatsAppPlatformProvider =
    Provider<WhatsAppPlatform>((ref) => MethodChannelWhatsAppPlatform());