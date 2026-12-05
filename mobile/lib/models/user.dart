class User {
  const User({
    required this.id,
    required this.fullName,
    required this.email,
    required this.mobile,
    required this.role,
    this.avatarUrl,
    this.homeLat,
    this.homeLng,
    this.createdAt,
  });

  final int id;
  final String fullName;
  final String email;
  final String mobile;
  final String role; // user | admin
  final String? avatarUrl;
  final double? homeLat;
  final double? homeLng;
  final String? createdAt;

  bool get isAdmin => role == 'admin';
  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    if (parts.isEmpty) return '?';
    String firstChar(String s) => s.isEmpty ? '' : s.substring(0, 1);
    if (parts.length == 1) return firstChar(parts.first).toUpperCase();
    final list = parts.toList();
    return (firstChar(list.first) + firstChar(list.last)).toUpperCase();
  }

  factory User.fromJson(Map<String, dynamic> j) => User(
        id: j['id'] as int,
        fullName: j['full_name'] as String? ?? '',
        email: j['email'] as String? ?? '',
        mobile: j['mobile'] as String? ?? '',
        role: j['role'] as String? ?? 'user',
        avatarUrl: j['avatar_url'] as String?,
        homeLat: (j['home_lat'] as num?)?.toDouble(),
        homeLng: (j['home_lng'] as num?)?.toDouble(),
        createdAt: j['created_at'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'email': email,
        'mobile': mobile,
        'role': role,
        'avatar_url': avatarUrl,
        'home_lat': homeLat,
        'home_lng': homeLng,
        'created_at': createdAt,
      };
}
