import 'package:flutter_test/flutter_test.dart';
import 'package:ksender/core/database/app_database.dart';
import 'package:ksender/features/batch/data/attempt_repository.dart';
import 'package:ksender/features/batch/data/reply_repository.dart';
import 'package:ksender/features/contacts/data/contact_repository.dart';
import 'package:ksender/features/contacts/domain/contact.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Contact _contact(String phone, {String name = 'Shop'}) => Contact(
      storeName: name,
      phoneRaw: phone,
      phoneNormalized: phone,
      importedAt: DateTime.now(),
    );

void main() {
  late AppDatabase appDb;
  late ContactRepository contacts;
  late AttemptRepository attempts;
  late ReplyRepository replies;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    appDb = await AppDatabase.open(path: inMemoryDatabasePath);
    contacts = ContactRepository(appDb.db);
    attempts = AttemptRepository(appDb.db);
    replies = ReplyRepository(appDb.db);
  });

  tearDown(() => appDb.close());

  test('same normalized phone cannot be stored twice', () async {
    await contacts.insert(_contact('201001234567'));
    expect(() => contacts.insert(_contact('201001234567')), throwsA(anything));
  });

  test('phone with symbols is rejected by the database', () async {
    expect(() => contacts.insert(_contact('+20 100 123')), throwsA(anything));
  });

  test('failed attempt never marks a contact as contacted', () async {
    final id = await contacts.insert(_contact('201001234567'));
    final batch = await attempts.startBatch();
    final ids = await attempts.createAttempts(
      batchId: batch,
      items: [(contactId: id, message: 'hi')],
    );
    await attempts.recordResult(ids.first, AttemptStatus.failed,
        reason: 'not_on_whatsapp');

    final c = await contacts.getById(id);
    expect(c!.status, ContactStatus.contactFailed);
    expect(c.lastContactedAt, isNull);
  });

  test('a late failure does not downgrade a contacted contact', () async {
    final id = await contacts.insert(_contact('201001234567'));
    final batch = await attempts.startBatch();
    final ids = await attempts.createAttempts(
      batchId: batch,
      items: [(contactId: id, message: 'hi')],
    );
    await attempts.recordResult(ids.first, AttemptStatus.sent);
    await attempts.recordResult(ids.first, AttemptStatus.failed); // ignored

    final c = await contacts.getById(id);
    expect(c!.status, ContactStatus.contacted);
  });

  test('unconfirmed does not change the contact', () async {
    final id = await contacts.insert(_contact('201001234567'));
    final batch = await attempts.startBatch();
    final ids = await attempts.createAttempts(
      batchId: batch,
      items: [(contactId: id, message: 'hi')],
    );
    await attempts.markSending(ids.first);
    await attempts.markInterruptedAsUnconfirmed();

    final c = await contacts.getById(id);
    expect(c!.status, ContactStatus.notContacted);
  });

  test('note history keeps previous notes', () async {
    final id = await contacts.insert(_contact('201001234567'));
    await contacts.saveNote(id, text: 'first', category: NoteCategory.orange);
    await contacts.saveNote(id, text: 'second', category: NoteCategory.green);
    await contacts.saveNote(id, text: 'second', category: NoteCategory.green);

    final history = await contacts.getNoteHistory(id);
    expect(history.length, 2); // the unchanged save was ignored
    expect((await contacts.getById(id))!.noteText, 'second');
  });

  test('duplicate replies are ignored', () async {
    final id = await contacts.insert(_contact('201001234567'));
    final r = IncomingReply(
        contactId: id, text: 'ok', receivedAt: DateTime(2026, 1, 1));
    await replies.saveAll([r, r]);
    await replies.saveAll([r]);
    expect((await replies.getForContact(id)).length, 1);
  });

  test('deleting a contact removes its replies', () async {
    final id = await contacts.insert(_contact('201001234567'));
    await replies.saveAll([
      IncomingReply(contactId: id, text: 'ok', receivedAt: DateTime(2026, 1, 1))
    ]);
    await contacts.delete(id);
    expect(await replies.getForContact(id), isEmpty);
  });
}