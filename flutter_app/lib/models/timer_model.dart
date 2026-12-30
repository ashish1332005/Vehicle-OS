class TimerModel {
  final String id;
  final int? billYear;
  final int? serialNo;
  final String? billCode;
  final String vehicleId;
  final String vehicleName;
  final String? registrationNo;
  final String driverId;
  final String driverName;
  final String? partyId;
  final String? partyName;
  final String? customerName;
  final String? customerMobile;
  final String? partyMobile;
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
  final double? maxRate;
  final double? agreedRate;
  final double discountAmount;
  final String paymentStatus;
  final double paidAmount;
  final String? paidMode;
  final String? paidDate;
  final String status; // running, paused, completed, billed, cancelled
  final String? location;
  final double? startLat;
  final double? startLng;
  final double? endLat;
  final double? endLng;
  final String? lastPingAt;
  final String? notes;

  TimerModel({
    required this.id,
    this.billYear,
    this.serialNo,
    this.billCode,
    required this.vehicleId,
    required this.vehicleName,
    this.registrationNo,
    required this.driverId,
    required this.driverName,
    this.partyId,
    this.partyName,
    this.customerName,
    this.customerMobile,
    this.partyMobile,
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
    this.maxRate,
    this.agreedRate,
    this.discountAmount = 0,
    this.paymentStatus = 'unpaid',
    this.paidAmount = 0,
    this.paidMode,
    this.paidDate,
    required this.status,
    this.location,
    this.startLat,
    this.startLng,
    this.endLat,
    this.endLng,
    this.lastPingAt,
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
      billYear: (json['billYear'] as num?)?.toInt(),
      serialNo: (json['serialNo'] as num?)?.toInt(),
      billCode: json['billCode']?.toString(),
      vehicleId: (json['vehicleId'] ?? '').toString(),
      vehicleName: json['vehicleName']?.toString() ?? '-',
      registrationNo: json['registrationNo']?.toString(),
      driverId: (json['driverId'] ?? '').toString(),
      driverName: json['driverName']?.toString() ?? '-',
      partyId: json['partyId']?.toString(),
      partyName: json['partyName']?.toString(),
      customerName: json['customerName']?.toString(),
      customerMobile: json['customerMobile']?.toString(),
      partyMobile: json['partyMobile']?.toString(),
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
      maxRate: (json['maxRate'] as num?)?.toDouble(),
      agreedRate: (json['agreedRate'] as num?)?.toDouble(),
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      paymentStatus: json['paymentStatus']?.toString() ?? 'unpaid',
      paidAmount: (json['paidAmount'] as num?)?.toDouble() ?? 0,
      paidMode: json['paidMode']?.toString(),
      paidDate: json['paidDate']?.toString(),
      status: json['status']?.toString() ?? 'running',
      location: json['location']?.toString(),
      startLat: (json['startLat'] as num?)?.toDouble(),
      startLng: (json['startLng'] as num?)?.toDouble(),
      endLat: (json['endLat'] as num?)?.toDouble(),
      endLng: (json['endLng'] as num?)?.toDouble(),
      lastPingAt: json['lastPingAt']?.toString(),
      notes: json['notes']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'billYear': billYear,
      'serialNo': serialNo,
      'billCode': billCode,
      'vehicleId': vehicleId,
      'vehicleName': vehicleName,
      'registrationNo': registrationNo,
      'driverId': driverId,
      'driverName': driverName,
      'partyId': partyId,
      'partyName': partyName,
      'customerName': customerName,
      'customerMobile': customerMobile,
      'partyMobile': partyMobile,
      'workName': workName,
      'customerVillage': customerVillage,
      'startTime': startTime,
      'endTime': endTime,
      'workSlots': workSlots,
      'durationMinutes': durationMinutes,
      'totalWorkMinutes': totalWorkMinutes,
      'totalBreakMinutes': totalBreakMinutes,
      'durationHours': durationHours,
      'tripsCount': tripsCount,
      'startReadingHours': startReadingHours,
      'endReadingHours': endReadingHours,
      'billingMode': billingMode,
      'rate': rate,
      'maxRate': maxRate,
      'agreedRate': agreedRate,
      'discountAmount': discountAmount,
      'paymentStatus': paymentStatus,
      'paidAmount': paidAmount,
      'paidMode': paidMode,
      'status': status,
      'location': location,
      'startLat': startLat,
      'startLng': startLng,
      'endLat': endLat,
      'endLng': endLng,
      'lastPingAt': lastPingAt,
      'notes': notes,
    };
  }
}
