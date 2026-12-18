import 'dart:math' as math;

import '../entities/entities.dart';
import 'math3d.dart';
import 'terrain.dart';

enum BuildingType {
  casa,
  predioBaixo,
  celeiro,
  silo,
  galpao,
  torreVigia,
  torreSinal,
  ponte,
  cais,
  acampamento,
  ruina,
  estacaoMetal,
}

enum ModularPieceKind {
  wall,
  wallDoor,
  wallWindow,
  floor,
  roof,
  stairs,
  ramp,
  pillar,
  fence,
  foundation,
  prop,
}

class DoorwayOpening {
  const DoorwayOpening({
    required this.worldCenter,
    required this.outwardNormal,
    required this.width,
    required this.height,
    required this.sillY,
  });

  final Vec3 worldCenter;
  final Vec3 outwardNormal;
  final double width;
  final double height;
  final double sillY;
}

class BuildingPiece {
  const BuildingPiece({
    required this.modularKind,
    required this.obstacle,
    required this.story,
  });

  final ModularPieceKind modularKind;
  final Obstacle obstacle;
  final int story;
}

class SiteAssessment {
  const SiteAssessment({
    required this.accepted,
    required this.minTerrainY,
    required this.maxTerrainY,
    required this.baseY,
    this.rejectionReason,
  });

  final bool accepted;
  final double minTerrainY;
  final double maxTerrainY;
  final double baseY;
  final String? rejectionReason;

  double get slopeDrop => maxTerrainY - minTerrainY;
}

class PlacedBuilding {
  const PlacedBuilding({
    required this.poiId,
    required this.type,
    required this.center,
    required this.yaw,
    required this.width,
    required this.depth,
    required this.boundWidth,
    required this.boundDepth,
    required this.minTerrainY,
    required this.maxTerrainY,
    required this.baseY,
    required this.enclosed,
    required this.spansWater,
    required this.ceilingClearance,
    required this.entranceCount,
    required this.hasClimbAccess,
    required this.silhouetteHeight,
    required this.doorways,
    required this.pieces,
    required this.lootSpots,
    this.riftAnchor,
  });

  final String poiId;
  final BuildingType type;
  final Vec3 center;
  final double yaw;
  final double width;
  final double depth;
  final double boundWidth;
  final double boundDepth;
  final double minTerrainY;
  final double maxTerrainY;
  final double baseY;
  final bool enclosed;
  final bool spansWater;
  final double ceilingClearance;
  final int entranceCount;
  final bool hasClimbAccess;
  final double silhouetteHeight;
  final List<DoorwayOpening> doorways;
  final List<BuildingPiece> pieces;
  final List<Vec3> lootSpots;
  final Vec3? riftAnchor;
}

class PoiCluster {
  const PoiCluster({
    required this.id,
    required this.name,
    required this.center,
    required this.buildings,
  });

  final String id;
  final String name;
  final Vec3 center;
  final List<PlacedBuilding> buildings;
}

class LootSpec {
  const LootSpec(this.position, this.kind, {this.rarity = WeaponRarity.common});

  final Vec3 position;
  final LootKind kind;
  final WeaponRarity rarity;
}

class IslandLayout {
  const IslandLayout({
    required this.seed,
    required this.pois,
    required this.ruins,
    required this.twoStoryHouseCenters,
    required this.lootSpecs,
    required this.rejectedCandidates,
    this.signalRiftAnchor,
  });

  final int seed;
  final List<PoiCluster> pois;
  final List<PlacedBuilding> ruins;
  final List<Vec3> twoStoryHouseCenters;
  final List<LootSpec> lootSpecs;
  final int rejectedCandidates;
  final Vec3? signalRiftAnchor;

  List<PlacedBuilding> get allBuildings => <PlacedBuilding>[
        for (final poi in pois) ...poi.buildings,
        ...ruins,
      ];
}

class _SlotSpec {
  const _SlotSpec({
    required this.type,
    required this.x,
    required this.z,
    this.yaw = 0,
    this.allowJitter = true,
    this.allowRotate = true,
    this.styleVariant = 0,
    this.lootRarities = const <WeaponRarity>[],
  });

  final BuildingType type;
  final double x;
  final double z;
  final double yaw;
  final bool allowJitter;
  final bool allowRotate;
  final int styleVariant;
  final List<WeaponRarity> lootRarities;
}

/// Deterministic modular building & POI generator.
///
/// Outputs standard [Obstacle] pieces so collision, destructibility, rendering,
/// and bot navigation work unchanged without touching [Terrain].
abstract final class BuildingGenerator {
  static const double waterRejectLevel = 0.45;
  static const double defaultMaxSlopeDrop = 1.85;
  static const double minDoorwayHeight = 2.20;
  static const double targetCeilingClearance = 3.20;

  static (double, double) _footprintFor(BuildingType type) => switch (type) {
        BuildingType.casa => (6.0, 8.0),
        BuildingType.predioBaixo => (10.3, 12.3),
        BuildingType.celeiro => (9.6, 11.6),
        BuildingType.silo => (8.8, 4.6),
        BuildingType.galpao => (8.8, 10.8),
        BuildingType.torreVigia => (5.4, 5.4),
        BuildingType.torreSinal => (8.2, 8.2),
        BuildingType.ponte => (5.0, 42.0),
        BuildingType.cais => (10.6, 4.8),
        BuildingType.acampamento => (7.2, 7.2),
        BuildingType.ruina => (6.4, 6.4),
        BuildingType.estacaoMetal => (7.6, 7.6),
      };

  static (double, double) _boundsFor(BuildingType type) => switch (type) {
        BuildingType.casa => (6.6, 9.0),
        BuildingType.predioBaixo => (10.8, 13.0),
        BuildingType.celeiro => (10.2, 12.2),
        BuildingType.silo => (9.4, 8.8),
        BuildingType.galpao => (10.6, 11.4),
        BuildingType.torreVigia => (6.2, 8.6),
        BuildingType.torreSinal => (10.2, 9.6),
        BuildingType.ponte => (5.4, 44.0),
        BuildingType.cais => (11.0, 6.8),
        BuildingType.acampamento => (7.8, 7.8),
        BuildingType.ruina => (7.0, 9.2),
        BuildingType.estacaoMetal => (9.6, 8.4),
      };

  /// Evaluates terrain slope and water constraints across a candidate footprint.
  static SiteAssessment evaluateSite({
    required double x,
    required double z,
    required double width,
    required double depth,
    required double yaw,
    bool spansWater = false,
    bool shorePier = false,
    double maxSlopeDrop = defaultMaxSlopeDrop,
  }) {
    if (x.abs() > Terrain.extent - 18 || z.abs() > Terrain.extent - 18) {
      return const SiteAssessment(
        accepted: false,
        minTerrainY: -2,
        maxTerrainY: -2,
        baseY: 0,
        rejectionReason: 'out_of_bounds',
      );
    }
    var minH = double.infinity;
    var maxH = -double.infinity;
    const samples = <double>[-0.5, -0.25, 0.0, 0.25, 0.5];
    for (final sx in samples) {
      for (final sz in samples) {
        final p = Vec3(sx * width, 0, sz * depth).rotateY(yaw);
        final h = Terrain.height(x + p.x, z + p.z);
        if (h < minH) minH = h;
        if (h > maxH) maxH = h;
      }
    }
    if (shorePier) {
      final landEnd = Vec3(-width * 0.5, 0, 0).rotateY(yaw);
      final waterEnd = Vec3(width * 0.5, 0, 0).rotateY(yaw);
      final landH = Terrain.height(x + landEnd.x, z + landEnd.z);
      final waterH = Terrain.height(x + waterEnd.x, z + waterEnd.z);
      if (landH < 1.1 || waterH > 0.35) {
        return SiteAssessment(
          accepted: false,
          minTerrainY: minH,
          maxTerrainY: maxH,
          baseY: landH,
          rejectionReason: 'pier_requires_shore_to_water',
        );
      }
      return SiteAssessment(
        accepted: true,
        minTerrainY: minH,
        maxTerrainY: maxH,
        baseY: math.max(1.25, landH),
      );
    }
    if (spansWater) {
      final southBank = Vec3(0, 0, -depth * 0.5).rotateY(yaw);
      final northBank = Vec3(0, 0, depth * 0.5).rotateY(yaw);
      final bankA = Terrain.height(x + southBank.x, z + southBank.z);
      final bankB = Terrain.height(x + northBank.x, z + northBank.z);
      if (bankA < 0.45 && bankB < 0.45) {
        return SiteAssessment(
          accepted: false,
          minTerrainY: minH,
          maxTerrainY: maxH,
          baseY: maxH,
          rejectionReason: 'bridge_banks_submerged',
        );
      }
      return SiteAssessment(
        accepted: true,
        minTerrainY: minH,
        maxTerrainY: maxH,
        baseY: math.max(bankA, bankB),
      );
    }

    // Land buildings: reject water and steep terrain slopes.
    if (minH < waterRejectLevel) {
      return SiteAssessment(
        accepted: false,
        minTerrainY: minH,
        maxTerrainY: maxH,
        baseY: maxH,
        rejectionReason: 'in_water',
      );
    }
    for (final dz in <double>[-depth * 0.5 - 1.6, depth * 0.5 + 1.6]) {
      final apron = Vec3(0, 0, dz).rotateY(yaw);
      if (Terrain.height(x + apron.x, z + apron.z) < waterRejectLevel) {
        return SiteAssessment(
          accepted: false,
          minTerrainY: minH,
          maxTerrainY: maxH,
          baseY: maxH,
          rejectionReason: 'door_apron_in_water',
        );
      }
    }
    final normal = Terrain.normal(x, z);
    if (maxH - minH > maxSlopeDrop || normal.y < 0.80) {
      return SiteAssessment(
        accepted: false,
        minTerrainY: minH,
        maxTerrainY: maxH,
        baseY: maxH,
        rejectionReason: 'steep_slope',
      );
    }
    return SiteAssessment(
      accepted: true,
      minTerrainY: minH,
      maxTerrainY: maxH,
      baseY: maxH,
    );
  }

  static bool _footprintsClear(
    double ax,
    double az,
    double aw,
    double ad,
    double ayaw,
    PlacedBuilding b, {
    double margin = 2.2,
  }) {
    final haX = aw * 0.5 + margin * 0.5;
    final haZ = ad * 0.5 + margin * 0.5;
    final hbX = b.boundWidth * 0.5 + margin * 0.5;
    final hbZ = b.boundDepth * 0.5 + margin * 0.5;
    final ca = math.cos(ayaw), sa = math.sin(ayaw);
    final cb = math.cos(b.yaw), sb = math.sin(b.yaw);
    final dx = b.center.x - ax, dz = b.center.z - az;
    for (final axis in <(double, double)>[
      (ca, -sa),
      (sa, ca),
      (cb, -sb),
      (sb, cb),
    ]) {
      final ux = axis.$1, uz = axis.$2;
      final dist = (dx * ux + dz * uz).abs();
      final ra = haX * (ca * ux - sa * uz).abs() +
          haZ * (sa * ux + ca * uz).abs();
      final rb = hbX * (cb * ux - sb * uz).abs() +
          hbZ * (sb * ux + cb * uz).abs();
      if (dist >= ra + rb) return true;
    }
    return false;
  }

  static bool _obbClear2d(Obstacle a, Obstacle b, double gap) {
    final haX = a.size.x * 0.5 + gap * 0.5;
    final haZ = a.size.z * 0.5 + gap * 0.5;
    final hbX = b.size.x * 0.5 + gap * 0.5;
    final hbZ = b.size.z * 0.5 + gap * 0.5;
    final ca = math.cos(a.yaw), sa = math.sin(a.yaw);
    final cb = math.cos(b.yaw), sb = math.sin(b.yaw);
    final dx = b.position.x - a.position.x;
    final dz = b.position.z - a.position.z;
    for (final axis in <(double, double)>[
      (ca, -sa),
      (sa, ca),
      (cb, -sb),
      (sb, cb),
    ]) {
      final ux = axis.$1, uz = axis.$2;
      final dist = (dx * ux + dz * uz).abs();
      final ra = haX * (ca * ux - sa * uz).abs() +
          haZ * (sa * ux + ca * uz).abs();
      final rb = hbX * (cb * ux - sb * uz).abs() +
          hbZ * (sb * ux + cb * uz).abs();
      if (dist >= ra + rb) return true;
    }
    return false;
  }

  static bool _piecesClear(
    PlacedBuilding candidate,
    List<PlacedBuilding> placed, {
    double gap = 1.05,
  }) {
    for (final other in placed) {
      if (horizontalDistance(candidate.center, other.center) > 48) continue;
      for (final pa in candidate.pieces) {
        for (final pb in other.pieces) {
          if (!_obbClear2d(pa.obstacle, pb.obstacle, gap)) return false;
        }
      }
    }
    return true;
  }

  static IslandLayout generate({int seed = 42}) {
    final rng = math.Random(seed ^ 0x6A09E667);
    final canonical = seed == 42;
    final pois = <PoiCluster>[];
    final allPlaced = <PlacedBuilding>[];
    final lootSpecs = <LootSpec>[];
    final houseCenters = <Vec3>[];
    Vec3? signalRift;
    var rejected = 0;

    PlacedBuilding? placeSlot(
      String poiId,
      _SlotSpec slot, {
      bool centralWatchtower = false,
      bool lagoonBridge = false,
      bool riverBridge = false,
    }) {
      final fp = _footprintFor(slot.type);
      final bounds = _boundsFor(slot.type);
      final spansWater = slot.type == BuildingType.ponte;
      final shorePier = slot.type == BuildingType.cais;
      final yaws = <double>[
        slot.yaw,
        if (!canonical && slot.allowRotate) ...<double>[
          wrapAngle(slot.yaw + math.pi * 0.5),
          wrapAngle(slot.yaw + math.pi),
          wrapAngle(slot.yaw - math.pi * 0.5),
        ],
      ];

      final offsets = <(double, double)>[];
      if (!canonical && slot.allowJitter) {
        for (var k = 0; k < 5; k++) {
          offsets.add((
            (rng.nextDouble() - 0.5) * 2.4,
            (rng.nextDouble() - 0.5) * 2.4,
          ));
        }
      }
      offsets.add((0.0, 0.0));
      for (final r in const <double>[2.0, 4.0]) {
        for (final dir in const <(double, double)>[
          (1, 0),
          (-1, 0),
          (0, 1),
          (0, -1),
        ]) {
          offsets.add((dir.$1 * r, dir.$2 * r));
        }
      }

      final style = canonical
          ? slot.styleVariant
          : (slot.styleVariant + rng.nextInt(2)) & 1;

      for (final off in offsets) {
        final cx = slot.x + off.$1;
        final cz = slot.z + off.$2;
        final chosenYaw = yaws[
            (!canonical && slot.allowRotate && off != (0.0, 0.0))
                ? rng.nextInt(yaws.length)
                : 0];
        final site = evaluateSite(
          x: cx,
          z: cz,
          width: fp.$1,
          depth: fp.$2,
          yaw: chosenYaw,
          spansWater: spansWater,
          shorePier: shorePier,
          maxSlopeDrop: centralWatchtower ? 2.50 : defaultMaxSlopeDrop,
        );
        if (!site.accepted) {
          rejected++;
          continue;
        }
        final clear = allPlaced.every((other) => _footprintsClear(
              cx,
              cz,
              bounds.$1,
              bounds.$2,
              chosenYaw,
              other,
              margin: (spansWater || shorePier || other.spansWater) ? 1.2 : 2.2,
            ));
        if (!clear) {
          rejected++;
          continue;
        }
        final built = _buildRecipe(
          poiId: poiId,
          type: slot.type,
          x: cx,
          z: cz,
          yaw: chosenYaw,
          site: site,
          style: style,
          centralWatchtower: centralWatchtower,
          lagoonBridge: lagoonBridge,
          riverBridge: riverBridge,
        );
        if (!_piecesClear(
          built,
          allPlaced,
          gap: (spansWater || shorePier) ? 0.50 : 1.05,
        )) {
          rejected++;
          continue;
        }
        allPlaced.add(built);
        if (slot.type == BuildingType.predioBaixo) {
          houseCenters.add(Vec3(built.center.x, 0, built.center.z));
        }
        if (slot.type == BuildingType.torreSinal && built.riftAnchor != null) {
          signalRift = built.riftAnchor;
        }
        for (var i = 0;
            i < slot.lootRarities.length && i < built.lootSpots.length;
            i++) {
          lootSpecs.add(LootSpec(
            built.lootSpots[i],
            LootKind.chest,
            rarity: slot.lootRarities[i],
          ));
        }
        return built;
      }
      return null;
    }

    void buildPoi(
      String id,
      String name,
      Vec3 center,
      List<_SlotSpec> slots, {
      int? centralTowerIndex,
      int? lagoonBridgeIndex,
      int? riverBridgeIndex,
    }) {
      final builtList = <PlacedBuilding>[];
      for (var i = 0; i < slots.length; i++) {
        final b = placeSlot(
          id,
          slots[i],
          centralWatchtower: centralTowerIndex == i,
          lagoonBridge: lagoonBridgeIndex == i,
          riverBridge: riverBridgeIndex == i,
        );
        if (b != null) builtList.add(b);
      }
      pois.add(PoiCluster(
        id: id,
        name: name,
        center: center,
        buildings: builtList,
      ));
    }

    // 1. Vila Solar: cluster of houses + village watchtower + market camp.
    buildPoi(
      'vila_solar',
      'Vila Solar',
      const Vec3(-27, 0, 12),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.casa,
          x: -33,
          z: 12,
          allowJitter: false,
          allowRotate: false,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.casa,
          x: -20,
          z: 15,
          allowJitter: false,
          allowRotate: false,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.torreVigia,
          x: -45,
          z: 26,
          yaw: math.pi * 0.5,
          styleVariant: 1,
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: -22,
          z: 33,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
      ],
    );

    // 2. Bosque Antigo: camp and woodland cabins.
    buildPoi(
      'bosque',
      'Bosque',
      const Vec3(-30, 0, -29),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.acampamento,
          x: -48,
          z: -24,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.casa,
          x: -29,
          z: -29,
          allowRotate: false,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.casa,
          x: -42,
          z: -48,
          styleVariant: 0,
        ),
      ],
    );

    // 3. Torre do Vigia: central hillside watchtower + camp + stone ruin.
    buildPoi(
      'torre_vigia',
      'Torre do Vigia',
      const Vec3(0, 0, 22),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.torreVigia,
          x: 0,
          z: 22,
          allowJitter: false,
          allowRotate: false,
          lootRarities: <WeaponRarity>[
            WeaponRarity.epic,
            WeaponRarity.legendary,
          ],
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: -2,
          z: 42,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.ruina,
          x: -20,
          z: 52,
          styleVariant: 0,
        ),
      ],
      centralTowerIndex: 0,
    );

    // 4. Lagoa Cristalina: timber bridge, shore pier/boathouse, cabin & camp.
    buildPoi(
      'lagoa',
      'Lagoa',
      const Vec3(32, 0, -24),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.ponte,
          x: 32,
          z: -24,
          allowJitter: false,
          allowRotate: false,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.cais,
          x: 23.0,
          z: -24,
          allowJitter: false,
          allowRotate: false,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.casa,
          x: 54,
          z: -46,
          styleVariant: 1,
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: 54,
          z: -64,
          styleVariant: 0,
        ),
      ],
      lagoonBridgeIndex: 0,
    );

    // 5. Cidade Central: warehouses, two-story low buildings, station & plaza camp.
    buildPoi(
      'cidade_central',
      'Cidade Central',
      const Vec3(0, 0, -55),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.predioBaixo,
          x: -18,
          z: -72,
          allowRotate: false,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[
            WeaponRarity.epic,
            WeaponRarity.epic,
            WeaponRarity.epic,
          ],
        ),
        _SlotSpec(
          type: BuildingType.predioBaixo,
          x: 18,
          z: -72,
          allowRotate: false,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[
            WeaponRarity.epic,
            WeaponRarity.epic,
            WeaponRarity.epic,
          ],
        ),
        _SlotSpec(
          type: BuildingType.galpao,
          x: -19,
          z: -46,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.estacaoMetal,
          x: 0,
          z: -36,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: 0,
          z: -55,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
      ],
    );

    // 6. Fazenda: red barn, grain silo, rural shed & fenced corral.
    buildPoi(
      'fazenda',
      'Fazenda',
      const Vec3(85, 0, 35),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.celeiro,
          x: 85,
          z: 54,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.silo,
          x: 104,
          z: 48,
          allowRotate: false,
          styleVariant: 0,
        ),
        _SlotSpec(
          type: BuildingType.galpao,
          x: 103,
          z: 20,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: 85,
          z: 35,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
      ],
    );

    // 7. Torres da Fenda: signal tower (base + stairs + glider redeploy) + stations.
    buildPoi(
      'torres_fenda',
      'Torres da Fenda',
      const Vec3(65, 0, 100),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.torreSinal,
          x: 65,
          z: 106,
          allowJitter: false,
          allowRotate: false,
          styleVariant: 0,
        ),
        _SlotSpec(
          type: BuildingType.estacaoMetal,
          x: 84,
          z: 104,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.galpao,
          x: 46,
          z: 104,
          styleVariant: 0,
        ),
        _SlotSpec(
          type: BuildingType.ruina,
          x: 65,
          z: 86,
          allowRotate: false,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
      ],
    );

    // 8. Floresta do Rio: river crossing bridge, sawmill shed, cabin & camp.
    buildPoi(
      'floresta_rio',
      'Floresta do Rio',
      const Vec3(-85, 0, -65),
      const <_SlotSpec>[
        _SlotSpec(
          type: BuildingType.ponte,
          x: -85,
          z: -40,
          allowJitter: false,
          allowRotate: false,
        ),
        _SlotSpec(
          type: BuildingType.galpao,
          x: -106,
          z: -68,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
        _SlotSpec(
          type: BuildingType.casa,
          x: -106,
          z: -88,
          styleVariant: 1,
          lootRarities: <WeaponRarity>[WeaponRarity.rare],
        ),
        _SlotSpec(
          type: BuildingType.acampamento,
          x: -85,
          z: -72,
          styleVariant: 0,
          lootRarities: <WeaponRarity>[WeaponRarity.epic],
        ),
      ],
      riverBridgeIndex: 0,
    );

    // Countryside landmark stone ruins (replacing loose wall/ramp boxes).
    final ruins = <PlacedBuilding>[];
    for (final slot in const <_SlotSpec>[
      _SlotSpec(
        type: BuildingType.ruina,
        x: -58,
        z: -58,
        lootRarities: <WeaponRarity>[WeaponRarity.epic],
      ),
      _SlotSpec(
        type: BuildingType.ruina,
        x: 58,
        z: 52,
        lootRarities: <WeaponRarity>[WeaponRarity.epic],
      ),
    ]) {
      final b = placeSlot('ruinas', slot);
      if (b != null) ruins.add(b);
    }

    return IslandLayout(
      seed: seed,
      pois: pois,
      ruins: ruins,
      twoStoryHouseCenters: houseCenters,
      lootSpecs: lootSpecs,
      rejectedCandidates: rejected,
      signalRiftAnchor: signalRift,
    );
  }

  static PlacedBuilding _buildRecipe({
    required String poiId,
    required BuildingType type,
    required double x,
    required double z,
    required double yaw,
    required SiteAssessment site,
    required int style,
    required bool centralWatchtower,
    required bool lagoonBridge,
    required bool riverBridge,
  }) {
    final b = _LocalBuilder(
      poiId: poiId,
      type: type,
      cx: x,
      cz: z,
      yaw: yaw,
      site: site,
    );

    switch (type) {
      case BuildingType.casa:
        _recipeCasa(b, style, poiId);
      case BuildingType.predioBaixo:
        _recipePredioBaixo(b, style);
      case BuildingType.celeiro:
        _recipeCeleiro(b);
      case BuildingType.silo:
        _recipeSilo(b);
      case BuildingType.galpao:
        _recipeGalpao(b, style, poiId);
      case BuildingType.torreVigia:
        if (centralWatchtower) {
          _recipeCentralWatchtower(b);
        } else {
          _recipeTorreVigia(b, style);
        }
      case BuildingType.torreSinal:
        _recipeTorreSinal(b);
      case BuildingType.ponte:
        if (lagoonBridge) {
          _recipeLagoonBridge(b);
        } else {
          _recipeRiverBridge(b, riverBridge: riverBridge);
        }
      case BuildingType.cais:
        _recipeCais(b);
      case BuildingType.acampamento:
        _recipeAcampamento(b, style);
      case BuildingType.ruina:
        _recipeRuina(b, style);
      case BuildingType.estacaoMetal:
        _recipeEstacaoMetal(b, style);
    }

    final fp = _footprintFor(type);
    final bounds = _boundsFor(type);
    return b.finish(
      width: fp.$1,
      depth: fp.$2,
      boundWidth: bounds.$1,
      boundDepth: bounds.$2,
    );
  }

  static void _recipeCasa(_LocalBuilder b, int style, String poiId) {
    const w = 6.0, d = 8.0, t = 0.36, h = 3.20, doorW = 1.84, doorH = 2.40;
    final woodCabin =
        poiId == 'bosque' || poiId == 'lagoa' || poiId == 'floresta_rio';
    final wallVisual = woodCabin ? 4 : 1;
    final roofVisual = style == 0 ? 2 : 3;

    b.enclosed = true;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 4.65;

    b.addSlopedFoundation(w, d, t, doorWidthZ: doorW, doorWidthX: doorW);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: doorW,
      doorHeight: doorH,
      outwardSignZ: -1,
      visual: wallVisual,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: doorW,
      doorHeight: doorH,
      outwardSignZ: 1,
      visual: wallVisual,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: doorW,
        doorHeight: doorH,
        outwardSignX: side,
        visual: wallVisual,
      );
    }

    // Walkable roof slab + rear pitched tile crown.
    b.addFloor(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.20,
      sy: 0.20,
      sz: d + 0.20,
      visual: 4,
      story: 1,
      isRoof: true,
    );
    b.addRoofCrown(
      lx: 0,
      ly: h + 0.20,
      lz: 2.0,
      sx: w - 0.20,
      sy: 1.25,
      sz: 3.60,
      visual: roofVisual,
      story: 2,
    );

    // Exterior porch landing (supported by 2 timber posts) + stairs to roof.
    b.addFloor(
      lx: 2.20,
      ly: h,
      lz: -4.40,
      sx: 1.40,
      sy: 0.20,
      sz: 0.60,
      visual: 4,
      story: 1,
    );
    b.addPillar(
      lx: 2.72,
      lz: -4.45,
      yTop: h,
      width: 0.24,
      depth: 0.24,
      visual: 4,
    );
    b.addGroundedStairs(
      lx: 2.20,
      lz: -7.70,
      yTop: h + 0.20,
      sx: 1.40,
      sz: 6.00,
      localYaw: 0,
      visual: 9,
    );

    b.addLootSpot(0.0, 0, 0.0);
    b.addLootSpot(-1.0, h + 0.20, -1.6);
  }

  static void _recipePredioBaixo(_LocalBuilder b, int style) {
    const w = 10.30, d = 12.30, t = 0.30;
    const h1 = 3.20, slabH = 0.20, storyStep = 3.40;
    final roofVisual = style == 0 ? 2 : 3;

    b.enclosed = true;
    b.ceilingClearance = h1;
    b.entranceCount = 2;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 8.10;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.20);

    // Story 0 & Story 1 perimeter walls: 2 ground entrances (South & North) + upper/side windows.
    for (var story = 0; story < 2; story++) {
      final y0 = story * storyStep;
      if (story == 0) {
        b.addDoorwayWallZ(
          lz: -d * 0.5 + t * 0.5,
          span: w,
          thickness: t,
          y0: y0,
          height: h1,
          doorWidth: 2.20,
          doorHeight: 2.45,
          outwardSignZ: -1,
          visual: 1,
          story: story,
        );
        b.addDoorwayWallZ(
          lz: d * 0.5 - t * 0.5,
          span: w,
          thickness: t,
          y0: y0,
          height: h1,
          doorWidth: 2.20,
          doorHeight: 2.45,
          outwardSignZ: 1,
          visual: 1,
          story: story,
        );
      } else {
        b.addWindowWallZ(
          lz: -d * 0.5 + t * 0.5,
          span: w,
          thickness: t,
          y0: y0,
          height: h1,
          winWidth: 2.40,
          sillHeight: 1.05,
          winTop: 2.25,
          visual: 1,
          story: story,
        );
        b.addWindowWallZ(
          lz: d * 0.5 - t * 0.5,
          span: w,
          thickness: t,
          y0: y0,
          height: h1,
          winWidth: 2.40,
          sillHeight: 1.05,
          winTop: 2.25,
          visual: 1,
          story: story,
        );
      }
      for (final side in const <double>[-1, 1]) {
        b.addWindowWallX(
          lx: side * (w * 0.5 - t * 0.5),
          span: d - 2 * t,
          thickness: t,
          y0: y0,
          height: h1,
          winWidth: 2.60,
          sillHeight: 1.05,
          winTop: 2.25,
          visual: 1,
          story: story,
        );
      }
    }

    // Level 1 floor & Level 2 roof slabs partitioned cleanly around stairwells.
    for (final level in const <int>[1, 2]) {
      final ySlab = level * storyStep - slabH;
      final side = level == 1 ? 1.0 : -1.0;
      // Main hall slab: [-5.15 .. +2.75] for side=+1, [-2.75 .. +5.15] for side=-1.
      b.addFloor(
        lx: -side * 1.20,
        ly: ySlab,
        lz: 0,
        sx: 7.90,
        sy: slabH,
        sz: d,
        visual: 4,
        story: level,
        isRoof: level == 2,
      );
      // South stairwell landing: lz in [-6.15 .. -4.80].
      b.addFloor(
        lx: side * 3.95,
        ly: ySlab,
        lz: -5.475,
        sx: 2.40,
        sy: slabH,
        sz: 1.35,
        visual: 4,
        story: level,
        isRoof: level == 2,
      );
      // North stairwell landing: lz in [-0.40 .. +6.15].
      b.addFloor(
        lx: side * 3.95,
        ly: ySlab,
        lz: 2.875,
        sx: 2.40,
        sy: slabH,
        sz: 6.55,
        visual: 4,
        story: level,
        isRoof: level == 2,
      );
      // Outer rim beam along stairwell wall so upper wall rests flush: lx in [4.85 .. 5.15].
      b.addFloor(
        lx: side * 5.00,
        ly: ySlab,
        lz: -2.60,
        sx: 0.30,
        sy: slabH,
        sz: 4.40,
        visual: 4,
        story: level,
        isRoof: level == 2,
      );
      // Internal stairs (lx = side * 3.80, width = 2.10 -> [2.75 .. 4.85], lz in [-4.80 .. -0.40]).
      b.addUpperStairs(
        lx: side * 3.80,
        ly: (level - 1) * storyStep,
        lz: -2.60,
        rise: storyStep,
        sx: 2.10,
        sz: 4.40,
        localYaw: 0,
        visual: 9,
        story: level - 1,
      );
      // Inner stairwell balustrade partition + rooftop stairwell guardrail.
      if (level == 1) {
        b.addGroundedWall(
          lx: 2.62,
          lz: -2.40,
          sx: 4.00,
          sz: 0.18,
          yTop: ySlab - 0.02,
          localYaw: math.pi * 0.5,
          visual: 1,
        );
      } else {
        b.addUpperWall(
          lx: -2.62,
          ly: storyStep,
          lz: -2.30,
          sx: 3.80,
          sy: h1 - 0.02,
          sz: 0.18,
          localYaw: math.pi * 0.5,
          story: 1,
          visual: 1,
        );
        b.addUpperFence(
          lx: -2.62,
          ly: 6.80,
          lz: -2.60,
          span: 4.40,
          height: 0.95,
          localYaw: math.pi * 0.5,
          story: 2,
        );
      }
    }

    // Rear rooftop gable penthouse accent clear of stair exit & rooftop chest.
    b.addRoofCrown(
      lx: 1.40,
      ly: 6.80,
      lz: 3.80,
      sx: 4.60,
      sy: 1.30,
      sz: 3.60,
      visual: roofVisual,
      story: 2,
    );

    b.addLootSpot(-1.5, 0, 1.0);
    b.addLootSpot(1.5, 3.40, 3.0);
    b.addLootSpot(0.0, 6.80, -2.0);
  }

  static void _recipeCeleiro(_LocalBuilder b) {
    const w = 9.60, d = 11.60, t = 0.38, h = 4.20;
    b.enclosed = true;
    b.ceilingClearance = 3.05;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 5.95;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.80, doorWidthX: 2.00);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.80,
      doorHeight: 2.85,
      outwardSignZ: -1,
      visual: 4,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.80,
      doorHeight: 2.85,
      outwardSignZ: 1,
      visual: 4,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: 2.00,
        doorHeight: 2.55,
        outwardSignX: side,
        visual: 4,
      );
    }

    // North-East hayloft mezzanine (clear height 3.05 m below) + stair clear of all 4 portals.
    b.addFloor(
      lx: 3.00,
      ly: 3.05,
      lz: 4.65,
      sx: 2.80,
      sy: 0.22,
      sz: 1.50,
      visual: 4,
      story: 1,
    );
    b.addUpperPillar(
      lx: 1.75,
      ly: 0,
      lz: 4.05,
      height: 3.05,
      width: 0.28,
      depth: 0.28,
      visual: 4,
      story: 0,
    );
    b.addUpperStairs(
      lx: 2.95,
      ly: 0,
      lz: 2.40,
      rise: 3.27,
      sx: 1.60,
      sz: 3.00,
      localYaw: 0,
      visual: 9,
      story: 0,
    );

    // Hay bales stacked neatly in South-West corner alcove.
    b.addProp(lx: -3.20, ly: 0, lz: -3.40, sx: 1.5, sy: 1.2, sz: 1.5, visual: 7);
    b.addProp(lx: -3.20, ly: 0, lz: 2.40, sx: 1.4, sy: 1.1, sz: 1.4, visual: 7);

    // Full symmetric red barn gable roof resting flush on walls at y = 4.20.
    b.addRoofCrown(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.40,
      sy: 1.75,
      sz: d + 0.40,
      visual: 2,
      story: 1,
      asFloor: true,
    );

    b.addLootSpot(0.0, 0, 0.0);
  }

  static void _recipeSilo(_LocalBuilder b) {
    b.enclosed = false;
    b.ceilingClearance = 3.20;
    b.entranceCount = 2;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 9.60;

    // Tall metallic grain silo tower (visual: 6).
    b.addGroundedWall(
      lx: -2.0,
      lz: 0,
      sx: 4.20,
      sz: 4.20,
      yTop: 9.60,
      localYaw: 0,
      visual: 6,
      modKind: ModularPieceKind.pillar,
    );

    // Adjacent timber loading deck + 4 support pillars + 2 approach ramps.
    const deckH = 2.00, deckThick = 0.24;
    for (final px in const <double>[0.55, 3.85]) {
      for (final pz in const <double>[-1.75, 1.75]) {
        b.addPillar(
          lx: px,
          lz: pz,
          yTop: deckH,
          width: 0.30,
          depth: 0.30,
          visual: 4,
        );
      }
    }
    b.addFloor(
      lx: 2.20,
      ly: deckH,
      lz: 0,
      sx: 3.80,
      sy: deckThick,
      sz: 4.00,
      visual: 4,
      story: 1,
      isRoof: true,
    );
    b.addGroundedRamp(
      lx: 2.20,
      lz: -4.10,
      yTop: deckH + deckThick,
      sx: 1.80,
      sz: 4.20,
      localYaw: 0,
      visual: 9,
    );
    b.addGroundedRamp(
      lx: 2.20,
      lz: 4.10,
      yTop: deckH + deckThick,
      sx: 1.80,
      sz: 4.20,
      localYaw: math.pi,
      visual: 9,
    );

    b.addLootSpot(2.20, deckH + deckThick, 0);
  }

  static void _recipeGalpao(_LocalBuilder b, int style, String poiId) {
    const w = 8.80, d = 10.80, t = 0.36, h = 3.50;
    final metalShed = poiId == 'torres_fenda' || (poiId == 'cidade_central' && style == 1);
    final wallVisual = metalShed ? 5 : 4;
    final roofVisual = metalShed ? 5 : (style == 0 ? 3 : 2);

    b.enclosed = true;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 4.65;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.60, doorWidthX: 2.00);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.60,
      doorHeight: 2.65,
      outwardSignZ: -1,
      visual: wallVisual,
      metal: metalShed,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.60,
      doorHeight: 2.65,
      outwardSignZ: 1,
      visual: wallVisual,
      metal: metalShed,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: 2.00,
        doorHeight: 2.50,
        outwardSignX: side,
        visual: wallVisual,
        metal: metalShed,
      );
    }

    // Walkable warehouse roof deck + exterior North-East stair clear of East doorway.
    b.addFloor(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.20,
      sy: 0.24,
      sz: d + 0.20,
      visual: metalShed ? 5 : 4,
      metal: metalShed,
      story: 1,
      isRoof: true,
    );
    b.addRoofCrown(
      lx: -1.40,
      ly: h + 0.24,
      lz: 0,
      sx: 4.80,
      sy: 0.90,
      sz: d - 0.80,
      visual: roofVisual,
      metal: metalShed,
      story: 2,
    );
    b.addGroundedStairs(
      lx: w * 0.5 + 0.85,
      lz: 4.70,
      yTop: h + 0.24,
      sx: 1.50,
      sz: 5.40,
      localYaw: math.pi,
      visual: 9,
      metal: metalShed,
    );
    b.addFloor(
      lx: w * 0.5 + 0.85,
      ly: h,
      lz: 1.55,
      sx: 1.50,
      sy: 0.24,
      sz: 0.90,
      visual: metalShed ? 5 : 4,
      metal: metalShed,
      story: 1,
    );
    b.addPillar(
      lx: w * 0.5 + 1.25,
      lz: 1.40,
      yTop: h,
      width: 0.28,
      depth: 0.28,
      visual: metalShed ? 5 : 4,
      metal: metalShed,
    );

    // Interior cargo crates clear of all 4 bay lanes.
    b.addProp(
      lx: 2.55,
      ly: 0,
      lz: 3.30,
      sx: 1.35,
      sy: 1.30,
      sz: 1.35,
      visual: metalShed ? 5 : 4,
      metal: metalShed,
    );

    b.addLootSpot(0.0, 0, 0.0);
  }

  static void _recipeCentralWatchtower(_LocalBuilder b) {
    // Preserves exact ramp/deck continuity at (0, 22) + Rift redeploy while
    // grounding an enclosed stone/timber guardhouse base underneath.
    final t0 = Terrain.height(b.cx, b.cz);
    final baseFloorY = b.baseY;
    final roomClear = (t0 + 6.50) - baseFloorY;

    b.enclosed = true;
    b.ceilingClearance = math.max(3.0, roomClear);
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = (t0 + 8.90) - baseFloorY + 1.40;
    b.riftAnchor = Vec3(b.cx, t0 + 8.90, b.cz);

    const w = 5.00, d = 4.80, t = 0.36;
    final wallH = (t0 + 6.50) - baseFloorY;
    b.addSlopedFoundation(
      w,
      d,
      t,
      doorWidthZ: 1.90,
      doorWidthX: 1.80,
      padOffsetX: 0.02,
    );
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: wallH,
      doorWidth: 1.90,
      doorHeight: 2.45,
      outwardSignZ: -1,
      visual: 4,
      stone: true,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: wallH,
      doorWidth: 1.90,
      doorHeight: 2.45,
      outwardSignZ: 1,
      visual: 4,
      stone: true,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: wallH,
        doorWidth: 1.80,
        doorHeight: 2.40,
        outwardSignX: side,
        visual: 4,
        stone: true,
      );
    }

    // Outer deck outrigger columns at x = ±3.8 supporting the 8.4m deck.
    for (final sx in const <double>[-3.80, 3.80]) {
      for (final sz in const <double>[-2.00, 2.00]) {
        b.addPillar(
          lx: sx,
          lz: sz,
          yTop: wallH,
          width: 0.45,
          depth: 0.45,
          visual: 4,
        );
      }
    }

    // Lower watchtower deck (exact world y = t0 + 6.50, size.x = 8.4 < 8.5).
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.floor,
      story: 1,
      obstacle: Obstacle(
        position: Vec3(b.cx, t0 + 6.50, b.cz),
        size: const Vec3(8.40, 0.25, 4.80),
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));

    // Approach ramp at (4, 0, 10) meeting lowerFloor top (t0 + 6.75) flush at z = 19.6.
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: const Vec3(4.0, 0.0, 10.0),
        size: Vec3(2.40, t0 + 6.75, 19.20),
        kind: ObstacleKind.ramp,
        visual: 9,
      ),
    ));

    // Upper ramp at (3, t0 + 6.75, 22) rising to t0 + 8.90 (wedge clear beneath upperFloor).
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.stairs,
      story: 1,
      obstacle: Obstacle(
        position: Vec3(3.0, t0 + 6.75, b.cz),
        size: const Vec3(1.80, 2.15, 5.00),
        kind: ObstacleKind.ramp,
        visual: 9,
      ),
    ));

    // Upper Rift deck at (0, t0 + 8.70, 22) with size.x = 8.60 > 8.5 plus north transfer strip.
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.roof,
      story: 2,
      obstacle: Obstacle(
        position: Vec3(b.cx, t0 + 8.70, b.cz),
        size: const Vec3(8.60, 0.20, 3.80),
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.floor,
      story: 2,
      obstacle: Obstacle(
        position: Vec3(b.cx - 1.15, t0 + 8.70, b.cz + 2.20),
        size: const Vec3(6.30, 0.20, 0.60),
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));
    for (final sx in const <double>[-4.10, 4.10]) {
      b.pieces.add(BuildingPiece(
        modularKind: ModularPieceKind.pillar,
        story: 1,
        obstacle: Obstacle(
          position: Vec3(b.cx + sx, t0 + 6.75, b.cz - 1.60),
          size: const Vec3(0.36, 1.95, 0.36),
          kind: ObstacleKind.wall,
          visual: 4,
        ),
      ));
      b.pieces.add(BuildingPiece(
        modularKind: ModularPieceKind.pillar,
        story: 1,
        obstacle: Obstacle(
          position: Vec3(b.cx + sx, t0 + 6.75, b.cz + 1.60),
          size: const Vec3(0.36, 1.95, 0.36),
          kind: ObstacleKind.wall,
          visual: 4,
        ),
      ));
    }

    b.addLootSpot(0.0, 0, -0.80);
    b.addLootSpot(0.0, 0, 0.80);
  }

  static void _recipeTorreVigia(_LocalBuilder b, int style) {
    const w = 5.40, d = 5.40, t = 0.36, h = 3.15;
    final roofVisual = style == 0 ? 2 : 3;

    b.enclosed = true;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 7.75;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 1.84, doorWidthX: 1.80);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 1.84,
      doorHeight: 2.35,
      outwardSignZ: -1,
      visual: 4,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 1.84,
      doorHeight: 2.35,
      outwardSignZ: 1,
      visual: 4,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: 1.80,
        doorHeight: 2.35,
        outwardSignX: side,
        visual: 4,
      );
    }

    // Observation deck + exterior staircase + 4 corner canopy posts + high pitched roof.
    b.addFloor(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.40,
      sy: 0.25,
      sz: d + 0.40,
      visual: 4,
      story: 1,
    );
    b.addGroundedStairs(
      lx: 1.80,
      lz: -5.60,
      yTop: h + 0.25,
      sx: 1.50,
      sz: 5.40,
      localYaw: 0,
      visual: 9,
    );
    for (final px in const <double>[-2.45, 2.45]) {
      for (final pz in const <double>[-2.45, 2.45]) {
        b.addUpperPillar(
          lx: px,
          ly: h + 0.25,
          lz: pz,
          height: 3.00,
          width: 0.30,
          depth: 0.30,
          visual: 4,
          story: 1,
        );
      }
    }
    b.addUpperFence(
      lx: 0,
      ly: h + 0.25,
      lz: 2.55,
      span: 4.40,
      height: 0.90,
      localYaw: 0,
      story: 1,
    );
    b.addRoofCrown(
      lx: 0,
      ly: h + 3.25,
      lz: 0,
      sx: w + 0.70,
      sy: 1.35,
      sz: d + 0.70,
      visual: roofVisual,
      story: 2,
      asFloor: true,
    );

    b.addLootSpot(0, 0, 0);
  }

  static void _recipeTorreSinal(_LocalBuilder b) {
    // Torres da Fenda: grounded steel base room + switchback stairs + Rift crown + spire.
    const w = 8.20, d = 8.20, t = 0.38, h = 3.20;
    b.enclosed = true;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 14.80;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.20, doorWidthX: 2.00);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.20,
      doorHeight: 2.45,
      outwardSignZ: -1,
      visual: 5,
      metal: true,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.20,
      doorHeight: 2.45,
      outwardSignZ: 1,
      visual: 5,
      metal: true,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: 2.00,
        doorHeight: 2.45,
        outwardSignX: side,
        visual: 5,
        metal: true,
      );
    }

    // Deck 1 at y = 3.20..3.45 + exterior steel stair 1 on North-East flank clear of East door.
    b.addFloor(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.20,
      sy: 0.25,
      sz: d + 0.20,
      visual: 5,
      metal: true,
      story: 1,
    );
    b.addGroundedStairs(
      lx: w * 0.5 + 0.90,
      lz: 4.80,
      yTop: h + 0.25,
      sx: 1.60,
      sz: 5.60,
      localYaw: math.pi,
      visual: 9,
      metal: true,
    );
    b.addFloor(
      lx: w * 0.5 + 0.90,
      ly: h,
      lz: 1.55,
      sx: 1.60,
      sy: 0.25,
      sz: 0.90,
      visual: 5,
      metal: true,
      story: 1,
    );
    b.addPillar(
      lx: w * 0.5 + 1.35,
      lz: 1.40,
      yTop: h,
      width: 0.34,
      depth: 0.34,
      visual: 5,
      metal: true,
    );

    // Steel lattice legs from Deck 1 (3.45) to Rift Crown Deck 2 (6.65..6.90).
    for (final px in const <double>[-2.20, 2.20]) {
      for (final pz in const <double>[-2.20, 2.20]) {
        b.addUpperPillar(
          lx: px,
          ly: h + 0.25,
          lz: pz,
          height: 3.20,
          width: 0.44,
          depth: 0.44,
          visual: 5,
          metal: true,
          story: 1,
        );
      }
    }
    b.addFloor(
      lx: 0,
      ly: 6.65,
      lz: 0,
      sx: 5.00,
      sy: 0.25,
      sz: 5.00,
      visual: 5,
      metal: true,
      story: 2,
      isRoof: true,
    );
    // Stair 2 on West side of Deck 1 climbing South (-Z) up to Deck 2 transfer landing.
    b.addUpperStairs(
      lx: -3.35,
      ly: h + 0.25,
      lz: 0.30,
      rise: 3.45,
      sx: 1.50,
      sz: 5.60,
      localYaw: math.pi,
      visual: 9,
      metal: true,
      story: 1,
    );
    b.addFloor(
      lx: -1.80,
      ly: 6.65,
      lz: -2.90,
      sx: 4.60,
      sy: 0.25,
      sz: 0.80,
      visual: 5,
      metal: true,
      story: 2,
    );
    b.addUpperPillar(
      lx: -3.75,
      ly: h + 0.25,
      lz: -3.05,
      height: 3.20,
      width: 0.36,
      depth: 0.36,
      visual: 5,
      metal: true,
      story: 1,
    );

    // Upper signal gantry & tall antenna mast (silhouette 14.8 m).
    for (final px in const <double>[-1.95, 1.95]) {
      for (final pz in const <double>[-1.95, 1.95]) {
        b.addUpperPillar(
          lx: px,
          ly: 6.90,
          lz: pz,
          height: 3.10,
          width: 0.32,
          depth: 0.32,
          visual: 5,
          metal: true,
          story: 2,
        );
      }
    }
    b.addFloor(
      lx: 0,
      ly: 10.00,
      lz: 0,
      sx: 4.30,
      sy: 0.22,
      sz: 4.30,
      visual: 5,
      metal: true,
      story: 2,
      isRoof: true,
    );
    b.addUpperPillar(
      lx: 0,
      ly: 10.22,
      lz: 0,
      height: 4.58,
      width: 0.36,
      depth: 0.36,
      visual: 5,
      metal: true,
      story: 2,
    );

    b.riftAnchor = b.worldPoint(0, 6.90, 0);
    b.addLootSpot(0.0, 0, 0.0);
  }

  static void _recipeLagoonBridge(_LocalBuilder b) {
    // Spans lagoon water at x = 32 from dry South bank (z = -46.5) to dry North bank (z = -4.6)
    // with deck top at y = 0.95 and seamless ramp at z = -40.5..-36.5.
    b.enclosed = false;
    b.spansWater = true;
    b.ceilingClearance = 3.20;
    b.entranceCount = 2;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 2.05;

    const deckBottom = 0.75, deckThick = 0.20, deckTop = 0.95;
    // Main deck z in [-36.5 .. -4.1] (center z = -20.3, length = 32.4) meeting dry North shore above y = 0.95.
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.floor,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, deckBottom, b.cz + 3.70),
        size: const Vec3(3.40, deckThick, 32.40),
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));
    // Grounded pilings sunk into the lagoon bed underneath the deck.
    for (final pz in const <double>[-9.0, -3.0, 3.0, 9.0, 15.0]) {
      for (final px in const <double>[-1.35, 1.35]) {
        final bedY = Terrain.height(b.cx + px, b.cz + pz) - 0.35;
        if (deckBottom - bedY <= 0.10) continue;
        b.pieces.add(BuildingPiece(
          modularKind: ModularPieceKind.pillar,
          story: -1,
          obstacle: Obstacle(
            position: Vec3(b.cx + px, bedY, b.cz + pz),
            size: Vec3(0.34, deckBottom - bedY, 0.34),
            kind: ObstacleKind.wall,
            visual: 4,
          ),
        ));
      }
    }
    // Low side timber rails resting flush on deck edges.
    for (final side in const <double>[-1, 1]) {
      b.pieces.add(BuildingPiece(
        modularKind: ModularPieceKind.fence,
        story: 1,
        obstacle: Obstacle(
          position: Vec3(b.cx + side * 1.58, deckTop, b.cz + 2.50),
          size: const Vec3(26.0, 0.85, 0.18),
          yaw: math.pi * 0.5,
          kind: ObstacleKind.wall,
          visual: 8,
        ),
      ));
    }
    // South bridge ramp z in [-40.5 .. -36.5] (y = 0.0 -> 0.95) + South bank causeway z in [-46.5 .. -40.5] (0.95 -> 0.0).
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, 0.0, b.cz - 14.50),
        size: const Vec3(3.40, deckTop, 4.00),
        kind: ObstacleKind.ramp,
        visual: 4,
      ),
    ));
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, 0.0, b.cz - 19.50),
        size: const Vec3(3.40, deckTop, 6.00),
        yaw: math.pi,
        kind: ObstacleKind.ramp,
        visual: 4,
      ),
    ));
    // Support piling under the z = -40.5 causeway trough where lagoon bed is -1.60.
    final troughBed = Terrain.height(b.cx, b.cz - 16.50) - 0.35;
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.pillar,
      story: -1,
      obstacle: Obstacle(
        position: Vec3(b.cx, troughBed, b.cz - 16.50),
        size: Vec3(3.20, 0.0 - troughBed, 0.60),
        kind: ObstacleKind.wall,
        visual: 4,
      ),
    ));

    b.lootSpots.add(Vec3(b.cx, deckTop, b.cz));
  }

  static void _recipeRiverBridge(_LocalBuilder b, {required bool riverBridge}) {
    // Spans forest river channel at (-85, -40) with deck top at y = 4.20.
    b.enclosed = false;
    b.spansWater = true;
    b.ceilingClearance = 3.20;
    b.entranceCount = 2;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 2.40;

    final deckTop = riverBridge ? 4.20 : b.baseY + 1.20;
    final deckBottom = deckTop - 0.20;
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.floor,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, deckBottom, b.cz),
        size: const Vec3(5.00, 0.20, 24.00),
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));
    for (final pz in const <double>[-8.0, 0.0, 8.0]) {
      for (final px in const <double>[-2.10, 2.10]) {
        final bedY = Terrain.height(b.cx + px, b.cz + pz) - 0.35;
        b.pieces.add(BuildingPiece(
          modularKind: ModularPieceKind.pillar,
          story: -1,
          obstacle: Obstacle(
            position: Vec3(b.cx + px, bedY, b.cz + pz),
            size: Vec3(0.44, deckBottom - bedY, 0.44),
            kind: ObstacleKind.wall,
            stone: true,
            visual: 1,
          ),
        ));
      }
    }
    for (final side in const <double>[-1, 1]) {
      b.pieces.add(BuildingPiece(
        modularKind: ModularPieceKind.fence,
        story: 1,
        obstacle: Obstacle(
          position: Vec3(b.cx + side * 2.35, deckTop, b.cz),
          size: const Vec3(23.0, 0.95, 0.20),
          yaw: math.pi * 0.5,
          kind: ObstacleKind.wall,
          visual: 8,
        ),
      ));
    }
    // South bank ramp (z in [-56 .. -52]: 3.00 -> 4.20) & continuous North bank ramp (z in [-28 .. -20]: 1.75 -> 4.20).
    final southGround = math.min(3.0, Terrain.height(b.cx, b.cz - 16.0));
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, southGround, b.cz - 14.0),
        size: Vec3(5.00, deckTop - southGround, 4.00),
        kind: ObstacleKind.ramp,
        visual: 4,
      ),
    ));
    final northGround = math.min(1.80, Terrain.height(b.cx, b.cz + 20.0));
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(b.cx, northGround, b.cz + 16.0),
        size: Vec3(5.00, deckTop - northGround, 8.00),
        yaw: math.pi,
        kind: ObstacleKind.ramp,
        visual: 4,
      ),
    ));

    b.lootSpots.add(Vec3(b.cx, deckTop, b.cz));
  }

  static void _recipeCais(_LocalBuilder b) {
    // Waterfront pier & open boathouse canopy extending flush from the 3.22m West bluff
    // (x = 17.8) out over the deep Lagoon water to x = 28.2.
    b.enclosed = false;
    b.spansWater = true;
    b.ceilingClearance = 3.10;
    b.entranceCount = 3;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 4.45;

    final shoreEnd = b.worldPoint(-5.20, 0, 0);
    final shoreY = Terrain.height(shoreEnd.x, shoreEnd.z);
    final deckTop = shoreY + 0.04;
    final deckBottom = deckTop - 0.22;

    // Main timber pier deck spanning lx in [-5.20 .. +5.20] (flush with dry West shore!).
    final deckPos = b.worldPoint(0, 0, 0);
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.floor,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(deckPos.x, deckBottom, deckPos.z),
        size: const Vec3(10.40, 0.22, 4.40),
        yaw: b.yaw,
        kind: ObstacleKind.floor,
        visual: 4,
      ),
    ));
    // Timber pilings anchored into sandy slope and submerged lakebed.
    for (final lx in const <double>[-3.2, -0.4, 2.2, 4.6]) {
      for (final lz in const <double>[-1.85, 1.85]) {
        final wp = b.worldPoint(lx, 0, lz);
        final bedY = Terrain.height(wp.x, wp.z) - 0.35;
        if (deckBottom - bedY <= 0.12) continue;
        b.pieces.add(BuildingPiece(
          modularKind: ModularPieceKind.pillar,
          story: -1,
          obstacle: Obstacle(
            position: Vec3(wp.x, bedY, wp.z),
            size: Vec3(0.32, deckBottom - bedY, 0.32),
            yaw: b.yaw,
            kind: ObstacleKind.wall,
            visual: 4,
          ),
        ));
      }
    }
    // Side beach ramp on North side of landward pier end (lz in [+2.20 .. +5.80], rising South -Z).
    final rampPos = b.worldPoint(-3.80, 0, 4.00);
    final rampFoot = b.worldPoint(-3.80, 0, 5.80);
    final rampBaseY = math.min(deckBottom, Terrain.height(rampFoot.x, rampFoot.z)) - 0.12;
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(rampPos.x, rampBaseY, rampPos.z),
        size: Vec3(2.20, deckTop - rampBaseY, 3.60),
        yaw: wrapAngle(b.yaw + math.pi),
        kind: ObstacleKind.ramp,
        visual: 9,
      ),
    ));

    // Open-sided boathouse canopy over the water end (4 posts + RoofBlue gable).
    for (final lx in const <double>[1.20, 4.70]) {
      for (final lz in const <double>[-1.85, 1.85]) {
        final wp = b.worldPoint(lx, 0, lz);
        b.pieces.add(BuildingPiece(
          modularKind: ModularPieceKind.pillar,
          story: 1,
          obstacle: Obstacle(
            position: Vec3(wp.x, deckTop, wp.z),
            size: const Vec3(0.28, 3.10, 0.28),
            yaw: b.yaw,
            kind: ObstacleKind.wall,
            visual: 4,
          ),
        ));
      }
    }
    final canopyPos = b.worldPoint(2.95, 0, 0);
    b.pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.roof,
      story: 2,
      obstacle: Obstacle(
        position: Vec3(canopyPos.x, deckTop + 3.10, canopyPos.z),
        size: const Vec3(4.20, 1.15, 4.60),
        yaw: b.yaw,
        kind: ObstacleKind.floor,
        visual: 3,
      ),
    ));

    final lootPos = b.worldPoint(2.60, 0, 0);
    b.lootSpots.add(Vec3(lootPos.x, deckTop, lootPos.z));
  }

  static void _recipeAcampamento(_LocalBuilder b, int style) {
    const w = 7.20, d = 7.20;
    final roofVisual = style == 0 ? 2 : 3;

    b.enclosed = false;
    b.ceilingClearance = 3.05;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 4.10;

    b.addSlopedFoundation(
      w,
      d,
      0.28,
      doorWidthZ: 2.20,
      doorWidthX: 2.20,
      fullPad: true,
    );

    // Timber fence perimeter outside the inner foundation pad, with 3 wide gates.
    for (final side in const <double>[-1, 1]) {
      b.addGroundedFence(
        lx: side * 2.40,
        lz: -3.50,
        span: 2.00,
        height: 1.15,
        localYaw: 0,
      );
      b.addGroundedFence(
        lx: side * 2.40,
        lz: 3.50,
        span: 2.00,
        height: 1.15,
        localYaw: 0,
      );
    }
    b.addGroundedFence(
      lx: -3.50,
      lz: -2.25,
      span: 2.00,
      height: 1.15,
      localYaw: math.pi * 0.5,
    );
    b.addGroundedFence(
      lx: -3.50,
      lz: 2.25,
      span: 2.00,
      height: 1.15,
      localYaw: math.pi * 0.5,
    );

    // Open-sided camp shelter pavilion on East side (4 posts + pitched roof).
    for (final px in const <double>[1.20, 3.05]) {
      for (final pz in const <double>[-2.75, 2.75]) {
        b.addUpperPillar(
          lx: px,
          ly: 0,
          lz: pz,
          height: 3.05,
          width: 0.26,
          depth: 0.26,
          visual: 4,
          story: 0,
        );
      }
    }
    b.addRoofCrown(
      lx: 2.10,
      ly: 3.05,
      lz: 0,
      sx: 2.50,
      sy: 1.05,
      sz: 6.00,
      visual: roofVisual,
      story: 1,
      asFloor: true,
    );

    // Low wooden lookout platform + stairs in North-West quadrant, clear of all 4 gate lanes.
    b.addFloor(
      lx: -2.15,
      ly: 1.20,
      lz: 2.30,
      sx: 1.80,
      sy: 0.20,
      sz: 1.70,
      visual: 4,
      story: 1,
    );
    for (final px in const <double>[-2.85, -1.45]) {
      for (final pz in const <double>[1.60, 3.00]) {
        b.addUpperPillar(
          lx: px,
          ly: 0,
          lz: pz,
          height: 1.20,
          width: 0.22,
          depth: 0.22,
          visual: 4,
          story: 0,
        );
      }
    }
    b.addUpperStairs(
      lx: -0.15,
      ly: 0,
      lz: 2.30,
      rise: 1.40,
      sx: 1.40,
      sz: 2.20,
      localYaw: -math.pi * 0.5,
      visual: 9,
      story: 0,
    );

    b.addLootSpot(0.0, 0, -0.40);
  }

  static void _recipeRuina(_LocalBuilder b, int style) {
    const w = 6.40, d = 6.40, t = 0.42, h = 3.15;
    b.enclosed = false;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 4.25;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.00, doorWidthX: 1.84);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.00,
      doorHeight: 2.40,
      outwardSignZ: -1,
      visual: 1,
      stone: true,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.00,
      doorHeight: 2.40,
      outwardSignZ: 1,
      visual: 1,
      stone: true,
      story: 0,
    );
    b.addSideDoorWindowWallX(
      lx: w * 0.5 - t * 0.5,
      span: d - 2 * t,
      thickness: t,
      height: h,
      doorWidth: 1.84,
      doorHeight: 2.40,
      outwardSignX: 1,
      visual: 1,
      stone: true,
    );
    // Broken West remnant wall on North wing leaving wide South/center breach + corner pillar.
    b.addGroundedWall(
      lx: -w * 0.5 + t * 0.5,
      lz: 1.95,
      sx: 1.66,
      sz: t,
      yTop: 1.55,
      localYaw: math.pi * 0.5,
      visual: 1,
      stone: true,
    );
    b.addUpperPillar(
      lx: -0.20,
      ly: 0,
      lz: 2.10,
      height: h,
      width: 0.42,
      depth: 0.42,
      visual: 1,
      stone: true,
      story: 0,
    );

    // Partial stone vault roof over East half (supported by N, S, E walls & stone pillar).
    b.addFloor(
      lx: 1.50,
      ly: h,
      lz: 0,
      sx: 3.40,
      sy: 0.25,
      sz: d,
      visual: 1,
      stone: true,
      story: 1,
      isRoof: true,
    );
    if (style == 1) {
      b.addUpperPillar(
        lx: 2.75,
        ly: h + 0.25,
        lz: 2.75,
        height: 0.85,
        width: 0.50,
        depth: 0.50,
        visual: 1,
        stone: true,
        story: 2,
      );
    }
    // Weathered stone ramp climbing outside the South-East corner up onto the stone vault.
    b.addGroundedRamp(
      lx: 2.10,
      lz: -5.80,
      yTop: h + 0.25,
      sx: 1.50,
      sz: 5.20,
      localYaw: 0,
      visual: 9,
      stone: true,
    );

    b.addLootSpot(-1.45, 0, -0.30);
  }

  static void _recipeEstacaoMetal(_LocalBuilder b, int style) {
    const w = 7.60, d = 7.60, t = 0.36, h = 3.20;
    b.enclosed = true;
    b.ceilingClearance = h;
    b.entranceCount = 4;
    b.hasClimbAccess = true;
    b.silhouetteHeight = 6.95;

    b.addSlopedFoundation(w, d, t, doorWidthZ: 2.00, doorWidthX: 1.88);
    b.addDoorwayWallZ(
      lz: -d * 0.5 + t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.00,
      doorHeight: 2.40,
      outwardSignZ: -1,
      visual: 5,
      metal: true,
      story: 0,
    );
    b.addDoorwayWallZ(
      lz: d * 0.5 - t * 0.5,
      span: w,
      thickness: t,
      y0: 0,
      height: h,
      doorWidth: 2.00,
      doorHeight: 2.40,
      outwardSignZ: 1,
      visual: 5,
      metal: true,
      story: 0,
    );
    for (final side in const <double>[-1, 1]) {
      b.addSideDoorWindowWallX(
        lx: side * (w * 0.5 - t * 0.5),
        span: d - 2 * t,
        thickness: t,
        height: h,
        doorWidth: 1.88,
        doorHeight: 2.40,
        outwardSignX: side,
        visual: 5,
        metal: true,
      );
    }

    b.addFloor(
      lx: 0,
      ly: h,
      lz: 0,
      sx: w + 0.20,
      sy: 0.24,
      sz: d + 0.20,
      visual: 5,
      metal: true,
      story: 1,
      isRoof: true,
    );
    // Exterior steel stair on North-East flank clear of East doorway + rooftop comms mast.
    b.addGroundedStairs(
      lx: w * 0.5 + 0.80,
      lz: 4.55,
      yTop: h + 0.24,
      sx: 1.40,
      sz: 5.30,
      localYaw: math.pi,
      visual: 9,
      metal: true,
    );
    b.addFloor(
      lx: w * 0.5 + 0.80,
      ly: h,
      lz: 1.45,
      sx: 1.40,
      sy: 0.24,
      sz: 0.90,
      visual: 5,
      metal: true,
      story: 1,
    );
    b.addPillar(
      lx: w * 0.5 + 1.20,
      lz: 1.30,
      yTop: h,
      width: 0.30,
      depth: 0.30,
      visual: 5,
      metal: true,
    );
    b.addUpperPillar(
      lx: style == 0 ? -2.80 : 2.80,
      ly: h + 0.24,
      lz: 2.80,
      height: 3.50,
      width: 0.34,
      depth: 0.34,
      visual: 5,
      metal: true,
      story: 2,
    );
    b.addUpperFence(
      lx: 0,
      ly: h + 0.24,
      lz: -3.55,
      span: 5.60,
      height: 0.85,
      localYaw: 0,
      story: 2,
    );

    b.addLootSpot(0.0, 0, 0.0);
  }
}

class _LocalBuilder {
  _LocalBuilder({
    required this.poiId,
    required this.type,
    required this.cx,
    required this.cz,
    required this.yaw,
    required this.site,
  });

  final String poiId;
  final BuildingType type;
  final double cx;
  final double cz;
  final double yaw;
  final SiteAssessment site;

  double get baseY => site.baseY;
  bool enclosed = true;
  bool spansWater = false;
  double ceilingClearance = 3.20;
  int entranceCount = 2;
  bool hasClimbAccess = true;
  double silhouetteHeight = 4.0;
  Vec3? riftAnchor;

  final List<BuildingPiece> pieces = <BuildingPiece>[];
  final List<DoorwayOpening> doorways = <DoorwayOpening>[];
  final List<Vec3> lootSpots = <Vec3>[];

  Vec3 worldPoint(double lx, double ly, double lz) {
    final r = Vec3(lx, 0, lz).rotateY(yaw);
    return Vec3(cx + r.x, baseY + ly, cz + r.z);
  }

  double _groundFootY(Vec3 worldPos, double sx, double sz, double pieceYaw) {
    var low = math.min(baseY, Terrain.height(worldPos.x, worldPos.z));
    for (final dx in <double>[-sx * 0.5, 0.0, sx * 0.5]) {
      for (final dz in <double>[-sz * 0.5, 0.0, sz * 0.5]) {
        final c = Vec3(dx, 0, dz).rotateY(pieceYaw) + worldPos;
        low = math.min(low, Terrain.height(c.x, c.z));
      }
    }
    return low - 0.18;
  }

  void addSlopedFoundation(
    double w,
    double d,
    double t, {
    double? doorWidthZ,
    double? doorWidthX,
    bool fullPad = false,
    double padOffsetX = 0.0,
  }) {
    if (site.slopeDrop <= 0.06) return;
    final bottom = site.minTerrainY - 0.16;
    final padW = (fullPad ? w - 0.80 : w - 2 * t) - padOffsetX.abs() * 2;
    final padD = fullPad ? d - 0.80 : d - 2 * t;
    final pos = worldPoint(padOffsetX, 0, 0);
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.foundation,
      story: -1,
      obstacle: Obstacle(
        position: Vec3(pos.x, bottom, pos.z),
        size: Vec3(padW, baseY - bottom, padD),
        yaw: yaw,
        kind: ObstacleKind.floor,
        stone: true,
        visual: 1,
      ),
    ));
    if (doorWidthZ != null) {
      for (final sign in const <double>[-1, 1]) {
        if (!fullPad) {
          final lz = sign * (d * 0.5 - t * 0.5);
          final tp = worldPoint(0, 0, lz);
          pieces.add(BuildingPiece(
            modularKind: ModularPieceKind.foundation,
            story: -1,
            obstacle: Obstacle(
              position: Vec3(tp.x, bottom, tp.z),
              size: Vec3(doorWidthZ, baseY - bottom, t),
              yaw: yaw,
              kind: ObstacleKind.floor,
              stone: true,
              visual: 1,
            ),
          ));
        }
        final edgeDist = fullPad ? (padD * 0.5) : (d * 0.5);
        final probeMid = worldPoint(0, 0, sign * (edgeDist + 1.25));
        final probeFar = worldPoint(0, 0, sign * (edgeDist + 2.50));
        final outGround = math.min(
          Terrain.height(probeMid.x, probeMid.z),
          Terrain.height(probeFar.x, probeFar.z),
        );
        if (baseY - outGround > 0.06) {
          var rampLen = 2.50;
          var rBottom = outGround - 0.18;
          for (var iter = 0; iter < 5; iter++) {
            final mid = worldPoint(0, 0, sign * (edgeDist + rampLen * 0.5));
            final foot = worldPoint(0, 0, sign * (edgeDist + rampLen));
            rBottom = math.min(
                  outGround,
                  math.min(
                    Terrain.height(mid.x, mid.z),
                    Terrain.height(foot.x, foot.z),
                  ),
                ) -
                0.18;
            rampLen = math.max(2.50, (baseY - rBottom) / 0.78);
          }
          final outside = worldPoint(0, 0, sign * (edgeDist + rampLen * 0.5));
          pieces.add(BuildingPiece(
            modularKind: ModularPieceKind.ramp,
            story: -1,
            obstacle: Obstacle(
              position: Vec3(outside.x, rBottom, outside.z),
              size: Vec3(doorWidthZ, baseY - rBottom, rampLen),
              yaw: wrapAngle(yaw + (sign < 0 ? 0.0 : math.pi)),
              kind: ObstacleKind.ramp,
              stone: true,
              visual: 1,
            ),
          ));
        }
      }
    }
    if (doorWidthX != null) {
      for (final sign in const <double>[-1, 1]) {
        if (!fullPad) {
          final lx = sign * (w * 0.5 - t * 0.5);
          final tp = worldPoint(lx, 0, 0);
          pieces.add(BuildingPiece(
            modularKind: ModularPieceKind.foundation,
            story: -1,
            obstacle: Obstacle(
              position: Vec3(tp.x, bottom, tp.z),
              size: Vec3(doorWidthX, baseY - bottom, t),
              yaw: wrapAngle(yaw + math.pi * 0.5),
              kind: ObstacleKind.floor,
              stone: true,
              visual: 1,
            ),
          ));
        }
        final edgeDistX = fullPad ? (padW * 0.5) : (w * 0.5);
        final probeMid = worldPoint(sign * (edgeDistX + 1.25), 0, 0);
        final probeFar = worldPoint(sign * (edgeDistX + 2.50), 0, 0);
        final outGround = math.min(
          Terrain.height(probeMid.x, probeMid.z),
          Terrain.height(probeFar.x, probeFar.z),
        );
        if (baseY - outGround > 0.06) {
          var rampLen = 2.50;
          var rBottom = outGround - 0.18;
          for (var iter = 0; iter < 5; iter++) {
            final mid = worldPoint(sign * (edgeDistX + rampLen * 0.5), 0, 0);
            final foot = worldPoint(sign * (edgeDistX + rampLen), 0, 0);
            rBottom = math.min(
                  outGround,
                  math.min(
                    Terrain.height(mid.x, mid.z),
                    Terrain.height(foot.x, foot.z),
                  ),
                ) -
                0.18;
            rampLen = math.max(2.50, (baseY - rBottom) / 0.78);
          }
          final outside = worldPoint(sign * (edgeDistX + rampLen * 0.5), 0, 0);
          pieces.add(BuildingPiece(
            modularKind: ModularPieceKind.ramp,
            story: -1,
            obstacle: Obstacle(
              position: Vec3(outside.x, rBottom, outside.z),
              size: Vec3(doorWidthX, baseY - rBottom, rampLen),
              yaw: wrapAngle(
                  yaw + (sign < 0 ? math.pi * 0.5 : -math.pi * 0.5)),
              kind: ObstacleKind.ramp,
              stone: true,
              visual: 1,
            ),
          ));
        }
      }
    }
  }

  void addGroundedWall({
    required double lx,
    required double lz,
    required double sx,
    required double sz,
    required double yTop,
    required double localYaw,
    int visual = 1,
    bool stone = false,
    bool metal = false,
    ModularPieceKind modKind = ModularPieceKind.wall,
  }) {
    final pYaw = wrapAngle(yaw + localYaw);
    final wp = worldPoint(lx, 0, lz);
    final footY = _groundFootY(wp, sx, sz, pYaw);
    final topWorld = baseY + yTop;
    pieces.add(BuildingPiece(
      modularKind: modKind,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(wp.x, footY, wp.z),
        size: Vec3(sx, topWorld - footY, sz),
        yaw: pYaw,
        kind: ObstacleKind.wall,
        visual: visual,
        stone: stone,
        metal: metal,
      ),
    ));
  }

  void addUpperWall({
    required double lx,
    required double ly,
    required double lz,
    required double sx,
    required double sy,
    required double sz,
    required double localYaw,
    required int story,
    int visual = 1,
    bool stone = false,
    bool metal = false,
    ModularPieceKind modKind = ModularPieceKind.wall,
  }) {
    final pYaw = wrapAngle(yaw + localYaw);
    final wp = worldPoint(lx, ly, lz);
    pieces.add(BuildingPiece(
      modularKind: modKind,
      story: story,
      obstacle: Obstacle(
        position: wp,
        size: Vec3(sx, sy, sz),
        yaw: pYaw,
        kind: ObstacleKind.wall,
        visual: visual,
        stone: stone,
        metal: metal,
      ),
    ));
  }

  void addDoorwayWallZ({
    required double lz,
    required double span,
    required double thickness,
    required double y0,
    required double height,
    required double doorWidth,
    required double doorHeight,
    required double outwardSignZ,
    required int story,
    int visual = 1,
    bool stone = false,
    bool metal = false,
  }) {
    final jambW = (span - doorWidth) * 0.5;
    final jambOffset = doorWidth * 0.5 + jambW * 0.5;
    for (final side in const <double>[-1, 1]) {
      if (y0 == 0) {
        addGroundedWall(
          lx: side * jambOffset,
          lz: lz,
          sx: jambW,
          sz: thickness,
          yTop: doorHeight,
          localYaw: 0,
          visual: visual,
          stone: stone,
          metal: metal,
          modKind: ModularPieceKind.wallDoor,
        );
      } else {
        addUpperWall(
          lx: side * jambOffset,
          ly: y0,
          lz: lz,
          sx: jambW,
          sy: doorHeight,
          sz: thickness,
          localYaw: 0,
          story: story,
          visual: visual,
          stone: stone,
          metal: metal,
          modKind: ModularPieceKind.wallDoor,
        );
      }
    }
    addUpperWall(
      lx: 0,
      ly: y0 + doorHeight,
      lz: lz,
      sx: span,
      sy: height - doorHeight,
      sz: thickness,
      localYaw: 0,
      story: story,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.wallDoor,
    );
    doorways.add(DoorwayOpening(
      worldCenter: worldPoint(0, y0, lz),
      outwardNormal: Vec3(0, 0, outwardSignZ).rotateY(yaw),
      width: doorWidth,
      height: doorHeight,
      sillY: baseY + y0,
    ));
  }

  void addSideDoorWindowWallX({
    required double lx,
    required double span,
    required double thickness,
    required double height,
    required double doorWidth,
    required double doorHeight,
    required double outwardSignX,
    int visual = 1,
    bool stone = false,
    bool metal = false,
  }) {
    final jambW = (span - doorWidth) * 0.5;
    final jambOffset = doorWidth * 0.5 + jambW * 0.5;
    for (final side in const <double>[-1, 1]) {
      addGroundedWall(
        lx: lx,
        lz: side * jambOffset,
        sx: jambW,
        sz: thickness,
        yTop: doorHeight,
        localYaw: math.pi * 0.5,
        visual: visual,
        stone: stone,
        metal: metal,
        modKind: ModularPieceKind.wallDoor,
      );
    }
    addUpperWall(
      lx: lx,
      ly: doorHeight,
      lz: 0,
      sx: span,
      sy: height - doorHeight,
      sz: thickness,
      localYaw: math.pi * 0.5,
      story: 0,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.wallDoor,
    );
    doorways.add(DoorwayOpening(
      worldCenter: worldPoint(lx, 0, 0),
      outwardNormal: Vec3(outwardSignX, 0, 0).rotateY(yaw),
      width: doorWidth,
      height: doorHeight,
      sillY: baseY,
    ));
  }

  void addWindowWallX({
    required double lx,
    required double span,
    required double thickness,
    required double y0,
    required double height,
    required double winWidth,
    required double sillHeight,
    required double winTop,
    required int story,
    int visual = 1,
    bool stone = false,
    bool metal = false,
  }) {
    if (y0 == 0) {
      addGroundedWall(
        lx: lx,
        lz: 0,
        sx: span,
        sz: thickness,
        yTop: sillHeight,
        localYaw: math.pi * 0.5,
        visual: visual,
        stone: stone,
        metal: metal,
        modKind: ModularPieceKind.wallWindow,
      );
    } else {
      addUpperWall(
        lx: lx,
        ly: y0,
        lz: 0,
        sx: span,
        sy: sillHeight,
        sz: thickness,
        localYaw: math.pi * 0.5,
        story: story,
        visual: visual,
        stone: stone,
        metal: metal,
        modKind: ModularPieceKind.wallWindow,
      );
    }
    final mullionW = (span - winWidth) * 0.5;
    final mullionOffset = winWidth * 0.5 + mullionW * 0.5;
    for (final side in const <double>[-1, 1]) {
      addUpperWall(
        lx: lx,
        ly: y0 + sillHeight,
        lz: side * mullionOffset,
        sx: mullionW,
        sy: winTop - sillHeight,
        sz: thickness,
        localYaw: math.pi * 0.5,
        story: story,
        visual: visual,
        stone: stone,
        metal: metal,
        modKind: ModularPieceKind.wallWindow,
      );
    }
    addUpperWall(
      lx: lx,
      ly: y0 + winTop,
      lz: 0,
      sx: span,
      sy: height - winTop,
      sz: thickness,
      localYaw: math.pi * 0.5,
      story: story,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.wallWindow,
    );
  }

  void addWindowWallZ({
    required double lz,
    required double span,
    required double thickness,
    required double y0,
    required double height,
    required double winWidth,
    required double sillHeight,
    required double winTop,
    required int story,
    int visual = 1,
    bool stone = false,
    bool metal = false,
  }) {
    addUpperWall(
      lx: 0,
      ly: y0,
      lz: lz,
      sx: span,
      sy: sillHeight,
      sz: thickness,
      localYaw: 0,
      story: story,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.wallWindow,
    );
    final mullionW = (span - winWidth) * 0.5;
    final mullionOffset = winWidth * 0.5 + mullionW * 0.5;
    for (final side in const <double>[-1, 1]) {
      addUpperWall(
        lx: side * mullionOffset,
        ly: y0 + sillHeight,
        lz: lz,
        sx: mullionW,
        sy: winTop - sillHeight,
        sz: thickness,
        localYaw: 0,
        story: story,
        visual: visual,
        stone: stone,
        metal: metal,
        modKind: ModularPieceKind.wallWindow,
      );
    }
    addUpperWall(
      lx: 0,
      ly: y0 + winTop,
      lz: lz,
      sx: span,
      sy: height - winTop,
      sz: thickness,
      localYaw: 0,
      story: story,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.wallWindow,
    );
  }

  void addFloor({
    required double lx,
    required double ly,
    required double lz,
    required double sx,
    required double sy,
    required double sz,
    required int story,
    int visual = 4,
    bool stone = false,
    bool metal = false,
    bool isRoof = false,
  }) {
    pieces.add(BuildingPiece(
      modularKind: isRoof ? ModularPieceKind.roof : ModularPieceKind.floor,
      story: story,
      obstacle: Obstacle(
        position: worldPoint(lx, ly, lz),
        size: Vec3(sx, sy, sz),
        yaw: yaw,
        kind: ObstacleKind.floor,
        visual: visual,
        stone: stone,
        metal: metal,
      ),
    ));
  }

  void addRoofCrown({
    required double lx,
    required double ly,
    required double lz,
    required double sx,
    required double sy,
    required double sz,
    required int story,
    required int visual,
    bool metal = false,
    bool asFloor = false,
  }) {
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.roof,
      story: story,
      obstacle: Obstacle(
        position: worldPoint(lx, ly, lz),
        size: Vec3(sx, sy, sz),
        yaw: yaw,
        kind: asFloor ? ObstacleKind.floor : ObstacleKind.crate,
        visual: visual,
        metal: metal,
      ),
    ));
  }

  void addPillar({
    required double lx,
    required double lz,
    required double yTop,
    required double width,
    required double depth,
    int visual = 4,
    bool stone = false,
    bool metal = false,
  }) {
    addGroundedWall(
      lx: lx,
      lz: lz,
      sx: width,
      sz: depth,
      yTop: yTop,
      localYaw: 0,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.pillar,
    );
  }

  void addUpperPillar({
    required double lx,
    required double ly,
    required double lz,
    required double height,
    required double width,
    required double depth,
    required int story,
    int visual = 4,
    bool stone = false,
    bool metal = false,
  }) {
    addUpperWall(
      lx: lx,
      ly: ly,
      lz: lz,
      sx: width,
      sy: height,
      sz: depth,
      localYaw: 0,
      story: story,
      visual: visual,
      stone: stone,
      metal: metal,
      modKind: ModularPieceKind.pillar,
    );
  }

  void addGroundedFence({
    required double lx,
    required double lz,
    required double span,
    required double height,
    required double localYaw,
  }) {
    addGroundedWall(
      lx: lx,
      lz: lz,
      sx: span,
      sz: 0.20,
      yTop: height,
      localYaw: localYaw,
      visual: 8,
      modKind: ModularPieceKind.fence,
    );
  }

  void addUpperFence({
    required double lx,
    required double ly,
    required double lz,
    required double span,
    required double height,
    required double localYaw,
    required int story,
  }) {
    addUpperWall(
      lx: lx,
      ly: ly,
      lz: lz,
      sx: span,
      sy: height,
      sz: 0.18,
      localYaw: localYaw,
      story: story,
      visual: 8,
      modKind: ModularPieceKind.fence,
    );
  }

  void addGroundedStairs({
    required double lx,
    required double lz,
    required double yTop,
    required double sx,
    required double sz,
    required double localYaw,
    int visual = 9,
    bool metal = false,
  }) {
    final pYaw = wrapAngle(yaw + localYaw);
    final wp = worldPoint(lx, 0, lz);
    final lowEnd = Vec3(0, 0, -sz * 0.5).rotateY(pYaw) + wp;
    final footY = math.min(baseY, Terrain.height(lowEnd.x, lowEnd.z));
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.stairs,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(wp.x, footY, wp.z),
        size: Vec3(sx, (baseY + yTop) - footY, sz),
        yaw: pYaw,
        kind: ObstacleKind.ramp,
        visual: visual,
        metal: metal,
      ),
    ));
  }

  void addUpperStairs({
    required double lx,
    required double ly,
    required double lz,
    required double rise,
    required double sx,
    required double sz,
    required double localYaw,
    required int story,
    int visual = 9,
    bool metal = false,
  }) {
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.stairs,
      story: story,
      obstacle: Obstacle(
        position: worldPoint(lx, ly, lz),
        size: Vec3(sx, rise, sz),
        yaw: wrapAngle(yaw + localYaw),
        kind: ObstacleKind.ramp,
        visual: visual,
        metal: metal,
      ),
    ));
  }

  void addGroundedRamp({
    required double lx,
    required double lz,
    required double yTop,
    required double sx,
    required double sz,
    required double localYaw,
    int visual = 4,
    bool stone = false,
  }) {
    final pYaw = wrapAngle(yaw + localYaw);
    final wp = worldPoint(lx, 0, lz);
    final lowEnd = Vec3(0, 0, -sz * 0.5).rotateY(pYaw) + wp;
    final footY = math.min(baseY, Terrain.height(lowEnd.x, lowEnd.z));
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.ramp,
      story: 0,
      obstacle: Obstacle(
        position: Vec3(wp.x, footY, wp.z),
        size: Vec3(sx, (baseY + yTop) - footY, sz),
        yaw: pYaw,
        kind: ObstacleKind.ramp,
        visual: visual,
        stone: stone,
      ),
    ));
  }

  void addProp({
    required double lx,
    required double ly,
    required double lz,
    required double sx,
    required double sy,
    required double sz,
    required int visual,
    bool metal = false,
  }) {
    pieces.add(BuildingPiece(
      modularKind: ModularPieceKind.prop,
      story: 0,
      obstacle: Obstacle(
        position: worldPoint(lx, ly, lz),
        size: Vec3(sx, sy, sz),
        yaw: yaw,
        kind: ObstacleKind.crate,
        visual: visual,
        metal: metal,
      ),
    ));
  }

  void addLootSpot(double lx, double ly, double lz) {
    lootSpots.add(worldPoint(lx, ly, lz));
  }

  PlacedBuilding finish({
    required double width,
    required double depth,
    required double boundWidth,
    required double boundDepth,
  }) =>
      PlacedBuilding(
        poiId: poiId,
        type: type,
        center: Vec3(cx, baseY, cz),
        yaw: yaw,
        width: width,
        depth: depth,
        boundWidth: boundWidth,
        boundDepth: boundDepth,
        minTerrainY: site.minTerrainY,
        maxTerrainY: site.maxTerrainY,
        baseY: baseY,
        enclosed: enclosed,
        spansWater: spansWater,
        ceilingClearance: ceilingClearance,
        entranceCount: entranceCount,
        hasClimbAccess: hasClimbAccess,
        silhouetteHeight: silhouetteHeight,
        doorways: doorways,
        pieces: pieces,
        lootSpots: lootSpots,
        riftAnchor: riftAnchor,
      );
}
