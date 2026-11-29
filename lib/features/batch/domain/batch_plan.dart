import '../../contacts/domain/contact.dart';
import '../../templates/domain/message_template.dart';

/// One message that is ready to be sent.
class PlannedMessage {
  const PlannedMessage({
    required this.contact,
    required this.text,
    this.previousUnconfirmed = false,
  });

  final Contact contact;

  /// The final text, placeholders already replaced.
  final String text;

  /// An earlier attempt for this contact could not be confirmed.
  final bool previousUnconfirmed;

  bool get alreadyContacted => contact.status == ContactStatus.contacted;
}

/// A contact that was left out, with the reason.
class SkippedContact {
  const SkippedContact(this.contact, this.reason);

  final Contact contact;
  final String reason;
}

class BatchPlan {
  const BatchPlan({
    required this.template,
    required this.messages,
    required this.skipped,
    this.requested,
  });

  final MessageTemplate template;
  final List<PlannedMessage> messages;
  final List<SkippedContact> skipped;

  /// How many messages the user asked for (automatic mode only).
  final int? requested;

  bool get isEmpty => messages.isEmpty;

  bool get hasFewerThanRequested =>
      requested != null && messages.length < requested!;
}