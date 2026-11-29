class MessageTemplate {
  const MessageTemplate({
    this.id,
    required this.name,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String name;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory MessageTemplate.fromMap(Map<String, Object?> m) => MessageTemplate(
        id: m['id'] as int,
        name: m['name'] as String,
        body: m['body'] as String,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updated_at'] as int),
      );
}