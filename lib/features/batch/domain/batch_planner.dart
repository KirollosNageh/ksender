import '../../contacts/data/contact_repository.dart';
import '../../contacts/domain/contact.dart';
import '../../templates/domain/message_template.dart';
import '../../templates/domain/template_renderer.dart';
import '../data/attempt_repository.dart';
import 'batch_plan.dart';

/// Chooses the contacts of a batch and writes their messages.
/// It never writes to the database.
class BatchPlanner {
  BatchPlanner({required this.contacts, required this.attempts});

  final ContactRepository contacts;
  final AttemptRepository attempts;

  /// Takes the first [count] contacts with [status] whose message can be fully
  /// written. A contact with missing data is skipped and the next one is used.
  Future<BatchPlan> planAutomatic({
    required MessageTemplate template,
    required ContactStatus status,
    required int count,
  }) async {
    final candidates =
        await contacts.eligibleForBatch(status: status, limit: 5000);
    final messages = <PlannedMessage>[];
    final skipped = <SkippedContact>[];

    for (final contact in candidates) {
      if (messages.length >= count) break;
      final rendered = TemplateRenderer.render(template.body, contact);
      if (!rendered.isSendable) {
        skipped.add(SkippedContact(contact, _reason(rendered)));
        continue;
      }
      messages.add(PlannedMessage(contact: contact, text: rendered.text));
    }

    return BatchPlan(
      template: template,
      messages: messages,
      skipped: skipped,
      requested: count,
    );
  }

  /// The contacts the user picked by hand, oldest first.
  Future<BatchPlan> planManual({
    required MessageTemplate template,
    required Set<int> contactIds,
  }) async {
    final selected = await contacts.getByIds(contactIds);
    final blockers = await attempts.blockers(selected.map((c) => c.id!));
    final messages = <PlannedMessage>[];
    final skipped = <SkippedContact>[];

    for (final contact in selected) {
      final block = blockers[contact.id!];
      if (block == AttemptBlock.inProgress) {
        skipped.add(SkippedContact(
            contact, 'A send for this contact is still in progress'));
        continue;
      }
      final rendered = TemplateRenderer.render(template.body, contact);
      if (!rendered.isSendable) {
        skipped.add(SkippedContact(contact, _reason(rendered)));
        continue;
      }
      messages.add(PlannedMessage(
        contact: contact,
        text: rendered.text,
        previousUnconfirmed: block == AttemptBlock.unconfirmed,
      ));
    }

    return BatchPlan(template: template, messages: messages, skipped: skipped);
  }

  String _reason(RenderedMessage rendered) => rendered.missing.isEmpty
      ? 'The message is empty'
      : 'No value for ${rendered.missing.map((k) => '{$k}').join(', ')}';
}