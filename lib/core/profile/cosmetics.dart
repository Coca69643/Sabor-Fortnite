enum CosmeticKind { outfit, backpack, extractor, wrap, emote }

enum ItemRarity { common, rare, epic, legendary }

class CosmeticItem {
  const CosmeticItem(this.kind, this.variant, this.name, this.rarity);
  final CosmeticKind kind;
  final int variant;
  final String name;
  final ItemRarity rarity;
  String get id => '${kind.name}:$variant';

  /// Credit cost in Locker when unlocked directly (0 = starter or Pass-only).
  int get creditPrice => switch (kind) {
        CosmeticKind.outfit => variant >= 2 ? 150 : 0,
        CosmeticKind.extractor => variant == 0 ? 0 : 100 + variant * 40,
        CosmeticKind.emote => variant == 0 ? 0 : 90 + variant * 35,
        CosmeticKind.backpack => variant == 0 ? 0 : 100,
        CosmeticKind.wrap => variant == 0 ? 0 : 100,
      };
}

const cosmeticCatalog = <CosmeticItem>[
  CosmeticItem(CosmeticKind.outfit, 0, 'CAMPO', ItemRarity.common),
  CosmeticItem(CosmeticKind.outfit, 1, 'ARGILA', ItemRarity.rare),
  CosmeticItem(CosmeticKind.outfit, 2, 'SERRANO', ItemRarity.epic),
  CosmeticItem(CosmeticKind.outfit, 3, 'SOLAR', ItemRarity.legendary),
  CosmeticItem(CosmeticKind.backpack, 0, 'TÁTICA', ItemRarity.common),
  CosmeticItem(CosmeticKind.backpack, 1, 'TRILHA', ItemRarity.rare),
  CosmeticItem(CosmeticKind.backpack, 2, 'LONA', ItemRarity.epic),
  CosmeticItem(CosmeticKind.extractor, 0, 'AÇO DE CAMPO', ItemRarity.common),
  CosmeticItem(CosmeticKind.extractor, 1, 'MARTELO TRILHA', ItemRarity.rare),
  CosmeticItem(CosmeticKind.extractor, 2, 'PULSO ÍON', ItemRarity.epic),
  CosmeticItem(CosmeticKind.extractor, 3, 'SOLSTÍCIO', ItemRarity.legendary),
  CosmeticItem(CosmeticKind.wrap, 0, 'OURO', ItemRarity.common),
  CosmeticItem(CosmeticKind.wrap, 1, 'GELO', ItemRarity.rare),
  CosmeticItem(CosmeticKind.wrap, 2, 'ÍON', ItemRarity.epic),
  CosmeticItem(CosmeticKind.emote, 0, 'SAUDAÇÃO', ItemRarity.common),
  CosmeticItem(CosmeticKind.emote, 1, 'RÁDIO', ItemRarity.rare),
  CosmeticItem(CosmeticKind.emote, 2, 'ALONGAR', ItemRarity.epic),
  CosmeticItem(CosmeticKind.emote, 3, 'VITÓRIA', ItemRarity.legendary),
];

String kindLabel(CosmeticKind kind) => const [
      'Trajes',
      'Mochilas',
      'Extratores',
      'Envelopamentos',
      'Gestos'
    ][kind.index];

String rarityLabel(ItemRarity rarity) =>
    const ['Comum', 'Raro', 'Épico', 'Lendário'][rarity.index];

class FieldReward {
  const FieldReward(this.tier, this.elite, this.item, this.credits);
  final int tier, credits;
  final bool elite;
  final CosmeticItem? item;
  String get id => '${elite ? 'elite' : 'free'}:$tier';
  String get label => item?.name ?? '$credits CR';
  static FieldReward at(int tier, bool elite) {
    // Both lanes progress through all five categories. Credits are never sold.
    final index = (tier - 1 + (elite ? 8 : 0)) % cosmeticCatalog.length;
    return FieldReward(tier, elite,
        elite || tier.isEven ? cosmeticCatalog[index] : null, elite ? 40 : 25);
  }
}
