class RentModel {
  final String id;
  final String date;
  final String vehicleId;
  final String vehicleName;
  final String? registrationNo;
  final String partyId;
  final String partyName;
  final String? partyVillage;
  final String? driverId;
  final String? driverName;
  final String billingMode; // per_trip, per_hour, multi_item, etc.
  final List<Map<String, dynamic>> items;
  final double quantity;
  final double rate;
  final double discountAmount;
  final double totalAmount;
  final double? startReading;
  final double? endReading;
  final String? location;
  final String? notes;

  RentModel({
    required this.id,
    required this.date,
    required this.vehicleId,
    required this.vehicleName,
    this.registrationNo,
    required this.partyId,
    required this.partyName,
    this.partyVillage,
    this.driverId,
    this.driverName,
    required this.billingMode,
    this.items = const [],
    required this.quantity,
    required this.rate,
    this.discountAmount = 0,
    required this.totalAmount,
    this.startReading,
    this.endReading,
    this.location,
    this.notes,
  });

  String get formattedWorkSummary {
    if (billingMode == 'per_trip') {
      final trips = quantity == quantity.roundToDouble() ? quantity.round().toString() : quantity.toStringAsFixed(1);
      return '$trips फेरे @ ₹${rate.round()}';
    }
    if (billingMode.contains('minute') || quantity > 24) {
      final mins = quantity.round();
      final h = mins ~/ 60;
      final rem = mins % 60;
      final hrRate = (rate > 0 && rate < 100) ? (rate * 60).round() : rate.round();
      final durStr = h > 0 ? (rem > 0 ? '$h घं $rem मि' : '$h घं') : '$rem मि';
      return '$durStr @ ₹$hrRate/घंटा';
    }
    final hrs = quantity == quantity.roundToDouble() ? quantity.round().toString() : quantity.toStringAsFixed(1);
    return '$hrs घं @ ₹${rate.round()}/घंटा';
  }

  factory RentModel.fromJson(Map<String, dynamic> json) {
    return RentModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      date: json['date']?.toString() ?? '',
      vehicleId: (json['vehicleId'] ?? '').toString(),
      vehicleName: json['vehicleName']?.toString() ?? '-',
      registrationNo: json['registrationNo']?.toString(),
      partyId: (json['partyId'] ?? '').toString(),
      partyName: json['partyName']?.toString() ?? '-',
      partyVillage: json['partyVillage']?.toString(),
      driverId: json['driverId']?.toString(),
      driverName: json['driverName']?.toString(),
      billingMode: json['billingMode']?.toString() ?? 'per_hour',
      items: (json['items'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      rate: (json['rate'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discountAmount'] as num?)?.toDouble() ?? 0,
      totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
      startReading: (json['startReading'] as num?)?.toDouble(),
      endReading: (json['endReading'] as num?)?.toDouble(),
      location: json['location']?.toString(),
      notes: json['notes']?.toString(),
    );
  }
}
