class User {
  static const String roleProductionStaff = 'production_staff';
  static const String roleCashier = 'cashier';
  static const String roleCustomer = 'customer';
  static const String statusApproved = 'approved';

  final int id;
  final String firstName;
  final String lastName;
  final String? businessName;
  final String email;
  final String role;
  final String status;
  final String? phone;
  final String? address;

  const User({
    required this.id,
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.role,
    required this.status,
    this.businessName,
    this.phone,
    this.address,
  });

  String get name {
    final fullName = '$firstName $lastName'.trim();
    if (fullName.isNotEmpty) {
      return fullName;
    }

    final business = businessName?.trim();
    if (business != null && business.isNotEmpty) {
      return business;
    }

    return email;
  }

  bool get isApproved => status == statusApproved;

  bool get isMobileRole =>
      role == roleProductionStaff ||
      role == roleCashier ||
      role == roleCustomer;

  factory User.fromJson(Map<String, dynamic> json) {
    final id = _readInt(json['id'], 'id');
    final role = _readRequiredString(json['role'], 'role');
    final email = _readRequiredString(json['email'], 'email');

    return User(
      id: id,
      firstName: json['first_name']?.toString() ?? '',
      lastName: json['last_name']?.toString() ?? '',
      businessName: json['business_name']?.toString(),
      email: email,
      role: role,
      status: json['status']?.toString() ?? '',
      phone: json['phone']?.toString(),
      address: json['address']?.toString(),
    );
  }

  static int _readInt(Object? value, String fieldName) {
    if (value is int) {
      return value;
    }

    final parsed = int.tryParse(value?.toString() ?? '');
    if (parsed == null) {
      throw FormatException('Invalid user field: $fieldName');
    }

    return parsed;
  }

  static String _readRequiredString(Object? value, String fieldName) {
    final parsed = value?.toString() ?? '';
    if (parsed.isEmpty) {
      throw FormatException('Invalid user field: $fieldName');
    }

    return parsed;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'first_name': firstName,
      'last_name': lastName,
      'business_name': businessName,
      'email': email,
      'role': role,
      'status': status,
      'phone': phone,
      'address': address,
    };
  }
}
