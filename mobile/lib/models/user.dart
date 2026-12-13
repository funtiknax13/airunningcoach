class AppUser {
  AppUser({
    required this.id,
    required this.email,
    required this.name,
    required this.isPremium,
    this.premiumUntil,
    this.profile = const {},
  });
  final int id;
  final String email, name;
  final bool isPremium;
  final DateTime? premiumUntil;
  final Map<String, dynamic> profile;
  bool get onboarded => profile['onboarding_completed'] == true;
  bool get premiumActive =>
      isPremium &&
      (premiumUntil == null || premiumUntil!.isAfter(DateTime.now()));
  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
    id: (json['id'] as num).toInt(),
    email: json['email'] as String,
    name: json['name'] as String? ?? '',
    isPremium: json['is_premium'] == true,
    premiumUntil: DateTime.tryParse(json['premium_until']?.toString() ?? ''),
    profile: json,
  );
}
