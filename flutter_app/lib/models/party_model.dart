class PartyModel {
  final String id;
  final String name;
  final String? fatherName;
  final String? caste;
  final String? village;
  final String? mobile;
  final String? address;
  final double openingBalance;
  final double totalWork;
  final double totalPaid;
  final double dueAmount;
  final bool isWalkIn;
  final String displayLabel;

  PartyModel({
    required this.id,
    required this.name,
    this.fatherName,
    this.caste,
    this.village,
    this.mobile,
    this.address,
    this.openingBalance = 0,
    this.totalWork = 0,
    this.totalPaid = 0,
    this.dueAmount = 0,
    this.isWalkIn = false,
    required this.displayLabel,
  });

  factory PartyModel.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString() ?? '';
    final father = json['fatherName']?.toString();
    final caste = json['caste']?.toString();
    final village = json['village']?.toString();
    return PartyModel(
      id: (json['id'] ?? json['_id'] ?? '').toString(),
      name: name,
      fatherName: father,
      caste: caste,
      village: village,
      mobile: json['mobile']?.toString(),
      address: json['address']?.toString(),
      openingBalance: (json['openingBalance'] as num?)?.toDouble() ?? 0,
      totalWork: (json['totalWork'] as num?)?.toDouble() ?? 0,
      totalPaid: (json['totalPaid'] as num?)?.toDouble() ?? 0,
      dueAmount: (json['dueAmount'] as num?)?.toDouble() ?? 0,
      isWalkIn: json['isWalkIn'] == true,
      displayLabel: json['displayLabel']?.toString() ??
          '$name${father != null && father.isNotEmpty ? ' S/O $father' : ''}${caste != null && caste.isNotEmpty ? ' [$caste]' : ''}${village != null && village.isNotEmpty ? ' ($village)' : ''}',
    );
  }
}
