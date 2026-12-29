class ExpenseModel {
  final String id;
  final String date;
  final String categoryKey;
  final String? categoryNameHi;
  final String? categoryNameEn;
  final String? vehicleId;
  final String? vehicleName;
  final String? driverId;
  final String? driverName;
  final double amount;
  final String paymentMode; // cash, bank, upi
  final double? fuelLitres;
  final double? meterReadingHours;
  final double? meterReadingKm;
  final String? vendorName;
  final String? description;
  final String? billNo;
  final String? billPhotoUrl;

  ExpenseModel({
    required this.id,
    required this.date,
    required this.categoryKey,
    this.categoryNameHi,
    this.categoryNameEn,
    this.vehicleId,
    this.vehicleName,
    this.driverId,
    this.driverName,
    required this.amount,
    required this.paymentMode,
    this.fuelLitres,
    this.meterReadingHours,
    this.meterReadingKm,
    this.vendorName,
    this.description,
    this.billNo,
    this.billPhotoUrl,
  });

  factory ExpenseModel.fromJson(Map<String, dynamic> json) {
    return ExpenseModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      date: json['date']?.toString() ?? '',
      categoryKey: json['categoryKey']?.toString() ?? 'other',
      categoryNameHi: json['categoryNameHi']?.toString(),
      categoryNameEn: json['categoryNameEn']?.toString(),
      vehicleId: json['vehicleId']?.toString(),
      vehicleName: json['vehicleName']?.toString(),
      driverId: json['driverId']?.toString(),
      driverName: json['driverName']?.toString(),
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      paymentMode: json['paymentMode']?.toString() ?? 'cash',
      fuelLitres: (json['fuelLitres'] as num?)?.toDouble(),
      meterReadingHours: (json['meterReadingHours'] as num?)?.toDouble(),
      meterReadingKm: (json['meterReadingKm'] as num?)?.toDouble(),
      vendorName: json['vendorName']?.toString(),
      description: json['description']?.toString(),
      billNo: json['billNo']?.toString(),
      billPhotoUrl: json['billPhotoUrl']?.toString(),
    );
  }
}
