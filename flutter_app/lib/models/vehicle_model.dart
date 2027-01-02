class ServiceAlertInfo {
  final double hoursSinceLast;
  final double nextDueAtHours;
  final double hoursRemaining;
  final bool isDue;
  final bool isUpcoming;

  ServiceAlertInfo({
    required this.hoursSinceLast,
    required this.nextDueAtHours,
    required this.hoursRemaining,
    required this.isDue,
    required this.isUpcoming,
  });

  factory ServiceAlertInfo.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return ServiceAlertInfo(
        hoursSinceLast: 0,
        nextDueAtHours: 500,
        hoursRemaining: 500,
        isDue: false,
        isUpcoming: false,
      );
    }
    return ServiceAlertInfo(
      hoursSinceLast: (json['hoursSinceLast'] as num?)?.toDouble() ?? 0,
      nextDueAtHours: (json['nextDueAtHours'] as num?)?.toDouble() ?? 500,
      hoursRemaining: (json['hoursRemaining'] as num?)?.toDouble() ?? 500,
      isDue: json['isDue'] == true,
      isUpcoming: json['isUpcoming'] == true,
    );
  }
}

class VehicleModel {
  final String id;
  final String name;
  final String registrationNo;
  final String type;
  final String trackingMode;
  final double currentHours;
  final double currentKm;
  final double engineOilIntervalHours;
  final double transmissionIntervalHours;
  final double lastEngineOilServiceHours;
  final double lastTransmissionServiceHours;
  final double? expectedFuelPerHour;
  final double defaultHourlyRate;
  final double defaultBreakerRate;
  final double defaultTripRate;
  final String? insuranceExpiry;
  final String? fitnessExpiry;
  final String? permitExpiry;
  final String? pucExpiry;
  final String status;
  final String? notes;
  final ServiceAlertInfo engineOilStatus;
  final ServiceAlertInfo transmissionStatus;
  final List<Map<String, dynamic>> docAlerts;

  VehicleModel({
    required this.id,
    required this.name,
    required this.registrationNo,
    required this.type,
    required this.trackingMode,
    required this.currentHours,
    required this.currentKm,
    required this.engineOilIntervalHours,
    required this.transmissionIntervalHours,
    required this.lastEngineOilServiceHours,
    required this.lastTransmissionServiceHours,
    this.expectedFuelPerHour,
    required this.defaultHourlyRate,
    this.defaultBreakerRate = 0,
    required this.defaultTripRate,
    this.insuranceExpiry,
    this.fitnessExpiry,
    this.permitExpiry,
    this.pucExpiry,
    required this.status,
    this.notes,
    required this.engineOilStatus,
    required this.transmissionStatus,
    this.docAlerts = const [],
  });

  bool get hasServiceAlert =>
      engineOilStatus.isDue ||
      engineOilStatus.isUpcoming ||
      transmissionStatus.isDue ||
      transmissionStatus.isUpcoming;

  factory VehicleModel.fromJson(Map<String, dynamic> json) {
    final svc = json['serviceStatus'] as Map<String, dynamic>?;
    return VehicleModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: json['name']?.toString() ?? '',
      registrationNo: json['registrationNo']?.toString() ?? '',
      type: json['type']?.toString() ?? 'jcb',
      trackingMode: json['trackingMode']?.toString() ?? 'hours',
      currentHours: (json['currentHours'] as num?)?.toDouble() ?? 0,
      currentKm: (json['currentKm'] as num?)?.toDouble() ?? 0,
      engineOilIntervalHours: (json['engineOilIntervalHours'] as num?)?.toDouble() ?? 500,
      transmissionIntervalHours: (json['transmissionIntervalHours'] as num?)?.toDouble() ?? 1000,
      lastEngineOilServiceHours: (json['lastEngineOilServiceHours'] as num?)?.toDouble() ?? 0,
      lastTransmissionServiceHours: (json['lastTransmissionServiceHours'] as num?)?.toDouble() ?? 0,
      expectedFuelPerHour: (json['expectedFuelPerHour'] as num?)?.toDouble(),
      defaultHourlyRate: (json['defaultHourlyRate'] as num?)?.toDouble() ?? 0,
      defaultBreakerRate: (json['defaultBreakerRate'] as num?)?.toDouble() ?? 0,
      defaultTripRate: (json['defaultTripRate'] as num?)?.toDouble() ?? 0,
      insuranceExpiry: json['insuranceExpiry']?.toString(),
      fitnessExpiry: json['fitnessExpiry']?.toString(),
      permitExpiry: json['permitExpiry']?.toString(),
      pucExpiry: json['pucExpiry']?.toString(),
      status: json['status']?.toString() ?? 'active',
      notes: json['notes']?.toString(),
      engineOilStatus: ServiceAlertInfo.fromJson(svc?['engineOil'] as Map<String, dynamic>?),
      transmissionStatus: ServiceAlertInfo.fromJson(svc?['transmission'] as Map<String, dynamic>?),
      docAlerts: (json['docAlerts'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
}
