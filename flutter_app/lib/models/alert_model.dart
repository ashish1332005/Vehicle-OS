class AlertModel {
  final String type;
  final String severity; // critical, warning, info
  final String entityType;
  final String entityId;
  final String title;
  final String message;

  AlertModel({
    required this.type,
    required this.severity,
    required this.entityType,
    required this.entityId,
    required this.title,
    required this.message,
  });

  factory AlertModel.fromJson(Map<String, dynamic> json) {
    return AlertModel(
      type: json['type']?.toString() ?? '',
      severity: json['severity']?.toString() ?? 'info',
      entityType: json['entityType']?.toString() ?? '',
      entityId: (json['entityId'] ?? '').toString(),
      title: json['title']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
    );
  }
}
