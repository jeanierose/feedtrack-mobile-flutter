class User {
  final int id;
  final String name;
  final String email;
  final String role;
  final String? status;

  const User({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.status,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] is int
          ? json['id']
          : int.tryParse(
                json['id']?.toString() ?? '',
              ) ??
              0,

      name: json['name']?.toString() ?? '',

      email: json['email']?.toString() ?? '',

      role: json['role']?.toString() ?? '',

      status: json['status']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'email': email,
      'role': role,
      'status': status,
    };
  }
}