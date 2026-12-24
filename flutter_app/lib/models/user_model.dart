class UserModel {
  final String id;
  final String name;
  final String? mobile;
  final String? email;
  final String role; // owner, manager, operator, driver
  final String language; // hi, gu, en
  final String? driverId;
  final bool fingerprintEnabled;
  final bool isActive;

  UserModel({
    required this.id,
    required this.name,
    this.mobile,
    this.email,
    required this.role,
    this.language = 'hi',
    this.driverId,
    this.fingerprintEnabled = true,
    this.isActive = true,
  });

  bool get isDriver => role == 'driver';
  bool get isAdmin => role == 'owner' || role == 'manager' || role == 'operator';

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: json['name']?.toString() ?? '',
      mobile: json['mobile']?.toString(),
      email: json['email']?.toString(),
      role: json['role']?.toString() ?? 'operator',
      language: json['language']?.toString() ?? 'hi',
      driverId: json['driverId']?.toString(),
      fingerprintEnabled: json['fingerprintEnabled'] != false,
      isActive: json['isActive'] == 1 || json['isActive'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mobile': mobile,
        'email': email,
        'role': role,
        'language': language,
        'driverId': driverId,
        'fingerprintEnabled': fingerprintEnabled,
        'isActive': isActive,
      };
}
