enum AllergenStatus {
  safe,
  caution,
  avoid,

  /// No selected allergen matched, but nobody has checked the product
  /// (`Product.verified == false`), so it must not read as Safe (#640).
  unchecked,
}

class Allergen {
  final String id;
  final String nameHe;
  final String? nameEn;
  final String? iconUrl;
  final String? emoji;

  const Allergen({
    required this.id,
    required this.nameHe,
    this.nameEn,
    this.iconUrl,
    this.emoji,
  });

  factory Allergen.fromJson(Map<String, dynamic> json) {
    return Allergen(
      id: json['id'] as String,
      nameHe: json['name_he'] as String,
      nameEn: json['name_en'] as String?,
      iconUrl: json['icon_url'] as String?,
      emoji: json['emoji'] as String?,
    );
  }
}
