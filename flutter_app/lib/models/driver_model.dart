class DriverModel {
  final String id;
  final String name;
  final String? fatherName;
  final String? photoUrl;
  final String? mobile;
  final String salaryType; // fixed_monthly | daily_rate
  final double salaryAmount;
  final String? licenseNo;
  final String? licenseExpiry;
  final String? assignedVehicleId;
  final String? assignedVehicleName;
  final String? assignedVehicleRegNo;
  final bool isActive;
  final Map<String, dynamic>? licenseAlert;

  DriverModel({
    required this.id,
    required this.name,
    this.fatherName,
    this.photoUrl,
    this.mobile,
    required this.salaryType,
    required this.salaryAmount,
    this.licenseNo,
    this.licenseExpiry,
    this.assignedVehicleId,
    this.assignedVehicleName,
    this.assignedVehicleRegNo,
    this.isActive = true,
    this.licenseAlert,
  });

  factory DriverModel.fromJson(Map<String, dynamic> json) {
    return DriverModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: json['name']?.toString() ?? '',
      fatherName: json['fatherName']?.toString(),
      photoUrl: json['photoUrl']?.toString(),
      mobile: json['mobile']?.toString(),
      salaryType: json['salaryType']?.toString() ?? 'fixed_monthly',
      salaryAmount: (json['salaryAmount'] as num?)?.toDouble() ?? 0,
      licenseNo: json['licenseNo']?.toString(),
      licenseExpiry: json['licenseExpiry']?.toString(),
      assignedVehicleId: json['assignedVehicleId']?.toString(),
      assignedVehicleName: json['assignedVehicleName']?.toString(),
      assignedVehicleRegNo: json['assignedVehicleRegNo']?.toString(),
      isActive: json['isActive'] == 1 || json['isActive'] == true,
      licenseAlert: json['licenseAlert'] != null
          ? Map<String, dynamic>.from(json['licenseAlert'] as Map)
          : null,
    );
  }
}
