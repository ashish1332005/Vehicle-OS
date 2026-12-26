class CreditPartModel {
  final String id;
  final String date;
  final String? supplierId;
  final String? vehicleId;
  final String? vehicleName;
  final String? driverId;
  final String? driverName;
  final String shopName;
  final String? categoryKey;
  final String itemDescription;
  final String? quantity;
  final double? fuelLitres;
  final String? billPhotoUrl;
  final String status; // pending_bill, billed, cancelled
  final double? billedAmount;
  final String? billNo;
  final String? billedDate;
  final String? paymentMode;
  final String? notes;

  CreditPartModel({
    required this.id,
    required this.date,
    this.supplierId,
    this.vehicleId,
    this.vehicleName,
    this.driverId,
    this.driverName,
    required this.shopName,
    this.categoryKey,
    required this.itemDescription,
    this.quantity,
    this.fuelLitres,
    this.billPhotoUrl,
    required this.status,
    this.billedAmount,
    this.billNo,
    this.billedDate,
    this.paymentMode,
    this.notes,
  });

  bool get isPending => status == 'pending_bill';

  factory CreditPartModel.fromJson(Map<String, dynamic> json) {
    return CreditPartModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      date: json['date']?.toString() ?? '',
      supplierId: json['supplierId']?.toString(),
      vehicleId: json['vehicleId']?.toString(),
      vehicleName: json['vehicleName']?.toString(),
      driverId: json['driverId']?.toString(),
      driverName: json['driverName']?.toString(),
      shopName: json['shopName']?.toString() ?? '',
      categoryKey: json['categoryKey']?.toString(),
      itemDescription: json['itemDescription']?.toString() ?? '',
      quantity: json['quantity']?.toString(),
      fuelLitres: (json['fuelLitres'] as num?)?.toDouble(),
      billPhotoUrl: json['billPhotoUrl']?.toString(),
      status: json['status']?.toString() ?? 'pending_bill',
      billedAmount: (json['billedAmount'] as num?)?.toDouble(),
      billNo: json['billNo']?.toString(),
      billedDate: json['billedDate']?.toString(),
      paymentMode: json['paymentMode']?.toString(),
      notes: json['notes']?.toString(),
    );
  }
}
