class TimerModel {
  final String id;
  final String vehicleId;
  final String vehicleName;
  final String? registrationNo;
  final String driverId;
  final String driverName;
  final String? partyId;
  final String? partyName;
  final String startTime;
  final String? endTime;
  final int? durationMinutes;
  final double? durationHours;
  final int tripsCount;
  final double? startReadingHours;
  final double? endReadingHours;
  final String billingMode;
  final double rate;
  final String status; // running, completed, billed, cancelled
  final String? location;
  final double? startLat;
  final double? startLng;
  final double? endLat;
  final double? endLng;
  final String? notes;

  TimerModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleName,
    this.registrationNo,
    required this.driverId,
    required this.driverName,
    this.partyId,
    this.partyName,
    required this.startTime,
    this.endTime,
    this.durationMinutes,
    this.durationHours,
    this.tripsCount = 1,
    this.startReadingHours,
    this.endReadingHours,
    required this.billingMode,
    required this.rate,
    required this.status,
    this.location,
    this.startLat,
    this.startLng,
    this.endLat,
    this.endLng,
    this.notes,
  });

  bool get isRunning => status == 'running';

  String get formattedDuration {
    final mins = durationMinutes ?? ((durationHours ?? 0) * 60).round();
    final h = mins ~/ 60;
    final m = mins % 60;
    return '$h घं $m मि';
  }

  factory TimerModel.fromJson(Map<String, dynamic> json) {
    return TimerModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      vehicleName: json['vehicleName']?.toString() ?? '-',
      registrationNo: json['registrationNo']?.toString(),
      driverId: (json['driverId'] ?? '').toString(),
      driverName: json['driverName']?.toString() ?? '-',
      partyId: json['partyId']?.toString(),
      partyName: json['partyName']?.toString(),
      startTime: json['startTime']?.toString() ?? '',
      endTime: json['endTime']?.toString(),
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      durationHours: (json['durationHours'] as num?)?.toDouble(),
      tripsCount: (json['tripsCount'] as num?)?.toInt() ?? 1,
      startReadingHours: (json['startReadingHours'] as num?)?.toDouble(),
      endReadingHours: (json['endReadingHours'] as num?)?.toDouble(),
      billingMode: json['billingMode']?.toString() ?? 'per_hour',
      rate: (json['rate'] as num?)?.toDouble() ?? 0,
      status: json['status']?.toString() ?? 'running',
      location: json['location']?.toString(),
      startLat: (json['startLat'] as num?)?.toDouble(),
      startLng: (json['startLng'] as num?)?.toDouble(),
      endLat: (json['endLat'] as num?)?.toDouble(),
      endLng: (json['endLng'] as num?)?.toDouble(),
      notes: json['notes']?.toString(),
    );
  }
}
