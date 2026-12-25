class TimerModel {
  final String id;
  final int? serialNo;
  final String vehicleId;
  final String vehicleName;
  final String? registrationNo;
  final String driverId;
  final String driverName;
  final String? partyId;
  final String? partyName;
  final String? customerName;
  final String? workName;
  final String? customerVillage;
  final String startTime;
  final String? endTime;
  final List<Map<String, dynamic>> workSlots;
  final int? durationMinutes;
  final int totalWorkMinutes;
  final int totalBreakMinutes;
  final double? durationHours;
  final int tripsCount;
  final double? startReadingHours;
  final double? endReadingHours;
  final String billingMode;
  final double rate;
  final String status; // running, paused, completed, billed, cancelled
  final String? location;
  final double? startLat;
  final double? startLng;
  final double? endLat;
  final double? endLng;
  final String? notes;

  TimerModel({
    required this.id,
    this.serialNo,
    required this.vehicleId,
    required this.vehicleName,
    this.registrationNo,
    required this.driverId,
    required this.driverName,
    this.partyId,
    this.partyName,
    this.customerName,
    this.workName,
    this.customerVillage,
    required this.startTime,
    this.endTime,
    this.workSlots = const [],
    this.durationMinutes,
    this.totalWorkMinutes = 0,
    this.totalBreakMinutes = 0,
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
  bool get isPaused => status == 'paused';
  bool get isActive => status == 'running' || status == 'paused';

  /// Live worked duration: sums ONLY 'work' slots.
  /// Automatically FREEZES while status == 'paused' (during break)!
  Duration workedDurationNow(DateTime now) {
    if (workSlots.isEmpty) {
      if (isPaused) {
        return Duration(minutes: totalWorkMinutes);
      }
      final st = DateTime.tryParse(startTime);
      if (st == null) return Duration.zero;
      final end = isActive ? now : (DateTime.tryParse(endTime ?? '') ?? now);
      final diff = end.difference(st);
      return diff.isNegative ? Duration.zero : diff;
    }

    int totalSecs = 0;
    for (final slot in workSlots) {
      if (slot['type'] != 'work') continue;
      final st = DateTime.tryParse(slot['startTime']?.toString() ?? '');
      if (st == null) continue;
      final endRaw = slot['endTime']?.toString();
      if (endRaw != null && endRaw.isNotEmpty) {
        final en = DateTime.tryParse(endRaw);
        if (en != null && en.isAfter(st)) {
          totalSecs += en.difference(st).inSeconds;
        }
      } else if (isRunning) {
        final diff = now.difference(st).inSeconds;
        if (diff > 0) totalSecs += diff;
      }
    }
    return Duration(seconds: totalSecs);
  }

  /// Live current break duration: ticks ONLY while paused on an open 'break' slot!
  Duration currentBreakDurationNow(DateTime now) {
    if (!isPaused || workSlots.isEmpty) return Duration.zero;
    final last = workSlots.last;
    if (last['type'] != 'break') return Duration.zero;
    final st = DateTime.tryParse(last['startTime']?.toString() ?? '');
    if (st == null) return Duration.zero;
    final diff = now.difference(st);
    return diff.isNegative ? Duration.zero : diff;
  }

  /// Total break duration across all break slots (closed + current open break).
  Duration totalBreakDurationNow(DateTime now) {
    int totalSecs = 0;
    for (final slot in workSlots) {
      if (slot['type'] != 'break') continue;
      final st = DateTime.tryParse(slot['startTime']?.toString() ?? '');
      if (st == null) continue;
      final endRaw = slot['endTime']?.toString();
      if (endRaw != null && endRaw.isNotEmpty) {
        final en = DateTime.tryParse(endRaw);
        if (en != null && en.isAfter(st)) {
          totalSecs += en.difference(st).inSeconds;
        }
      } else if (isPaused) {
        final diff = now.difference(st).inSeconds;
        if (diff > 0) totalSecs += diff;
      }
    }
    return Duration(seconds: totalSecs);
  }

  String get formattedDuration {
    final mins = totalWorkMinutes > 0
        ? totalWorkMinutes
        : (durationMinutes ?? ((durationHours ?? 0) * 60).round());
    final h = mins ~/ 60;
    final m = mins % 60;
    return '$h घं $m मि';
  }

  factory TimerModel.fromJson(Map<String, dynamic> json) {
    final rawSlots = (json['workSlots'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return TimerModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      serialNo: (json['serialNo'] as num?)?.toInt(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      vehicleName: json['vehicleName']?.toString() ?? '-',
      registrationNo: json['registrationNo']?.toString(),
      driverId: (json['driverId'] ?? '').toString(),
      driverName: json['driverName']?.toString() ?? '-',
      partyId: json['partyId']?.toString(),
      partyName: json['partyName']?.toString(),
      customerName: json['customerName']?.toString(),
      workName: json['workName']?.toString(),
      customerVillage: json['customerVillage']?.toString(),
      startTime: json['startTime']?.toString() ?? '',
      endTime: json['endTime']?.toString(),
      workSlots: rawSlots,
      durationMinutes: (json['durationMinutes'] as num?)?.toInt(),
      totalWorkMinutes: (json['totalWorkMinutes'] as num?)?.toInt() ?? 0,
      totalBreakMinutes: (json['totalBreakMinutes'] as num?)?.toInt() ?? 0,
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
