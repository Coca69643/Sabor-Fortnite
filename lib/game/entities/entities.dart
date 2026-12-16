import '../../core/profile/player_profile.dart';
import '../animation/actor_pose.dart';
import '../fsm/player_fsm.dart';
import '../fsm/bot_fsm.dart';
import '../fsm/actor_hfsm.dart';
import '../engine/math3d.dart';

enum ObstacleKind { crate, wall, ramp, tree, rock, floor }

enum LootKind { health, shield, ammo, wood, stone, weapon, chest }

enum WeaponRarity { common, rare, epic, legendary }

enum WeaponSlot { pickaxe, rifle, shotgun, sniper, heal }

enum MatchPhase { playing, victory, eliminated }

enum BuildKind { wall, ramp, floor }

enum MaterialKind { wood, stone, metal }

class Actor {
  Actor(this.position,
      {this.yaw = 0, this.health = 100, this.bodyRadius = defaultBodyRadius});
  static const double defaultBodyRadius = 0.48;
  Vec3 position;
  double bodyRadius;
  double yaw;
  double? _legsYaw;
  double get legsYaw => _legsYaw ?? yaw;
  set legsYaw(double value) => _legsYaw = value;
  double health;
  final fsm = PlayerFsm();
  final pose = ActorPose();
  Appearance appearance = Appearance();
  bool extracting = false;
  bool crouching = false;
  double deathTimer = 0;

  bool get gliding => fsm.hfsm.motion.state == Motion.gliding || skydiving;
  set gliding(bool value) {
    if (value) {
      fsm.hfsm.motion.enter(Motion.gliding);
    } else if (gliding) {
      fsm.hfsm.motion.enter(grounded ? Motion.landing : Motion.fall);
    }
  }

  bool get skydiving => fsm.hfsm.motion.state == Motion.skydiving;
  set skydiving(bool value) {
    if (value) {
      fsm.hfsm.motion.enter(Motion.skydiving);
    } else if (skydiving) {
      fsm.hfsm.motion.enter(Motion.gliding);
    }
  }

  int outfit = -1;
  Vec3? dropTarget;
  WeaponSlot weapon = WeaponSlot.rifle;
  double speed = 0;
  double dissolve = 0;
  double shield = 0;
  Vec3 velocity = Vec3.zero, groundNormal = const Vec3(0, 1, 0);
  double verticalSpeed = 0;
  bool grounded = true;
  bool get alive => health > 0;
}

class Bot extends Actor {
  Bot(super.position, {required this.id, required this.patrolTarget});
  final brain = BotFsm();
  Actor? combatTarget;
  Actor? lastAttacker;
  double coverCooldown = 0;
  double heardRemaining = 0, hurtRemaining = 0, healBudget = 50;
  Vec3? heardPosition;
  Vec3? lastKnownTargetPos;
  double targetMemoryRemaining = 0;
  double reactionRemaining = 0;
  bool hadLineOfSight = false;
  double focusTime = 0;
  Vec3? cover;
  bool builtCover = false;
  WeaponRarity rarity = WeaponRarity.common;
  int lootCollected = 0;
  Loot? lootTarget;
  double chestProgress = 0;
  final int id;
  Vec3 patrolTarget;
  double shotCooldown = 1.8;
  double stuckTime = 0, avoidRemaining = 0, sensorTime = 0;
  Vec3 steering = Vec3.zero;
  Vec3 avoidDirection = Vec3.zero;
  Vec3? progressAnchor;
  int unstuckCount = 0, burstShots = 0;
}

class Obstacle {
  const Obstacle({
    required this.position,
    required this.size,
    required this.kind,
    this.yaw = 0,
    this.built = false,
    this.stone = false,
    this.metal = false,
    this.doorway = false,
    this.visual = 0,
  });
  final Vec3 position; // Base center, not geometric center.
  final Vec3 size;
  final double yaw;
  final ObstacleKind kind;
  final bool built;
  final bool stone;
  final bool metal;
  final bool doorway;

  /// 0 ordinary, 1 plaster, 2 red roof, 3 blue roof, 4 barn wood, 5 rift metal,
  /// 6 silo, 7 hay bale, 8 fence, 9 stairs, 10 doorway wall.
  final int visual;
  Vec3 get center => position + Vec3(0, size.y / 2, 0);

  Obstacle copyWith({
    Vec3? position,
    Vec3? size,
    double? yaw,
    ObstacleKind? kind,
    bool? built,
    bool? stone,
    bool? metal,
    bool? doorway,
    int? visual,
  }) =>
      Obstacle(
        position: position ?? this.position,
        size: size ?? this.size,
        yaw: yaw ?? this.yaw,
        kind: kind ?? this.kind,
        built: built ?? this.built,
        stone: stone ?? this.stone,
        metal: metal ?? this.metal,
        doorway: doorway ?? this.doorway,
        visual: visual ?? this.visual,
      );
}

class Loot {
  Loot(this.position, this.kind, {this.rarity = WeaponRarity.common});
  final WeaponRarity rarity;
  final Vec3 position;
  final LootKind kind;
  bool collected = false;
  double openedAt = -1;
}

class Tracer {
  Tracer.pooled();
  final PooledVec3 start = PooledVec3(), end = PooledVec3();
  bool enemy = false;
  double remaining = 0;
}

/// Gameplay values shared by firing, bots and regression tests.
class WeaponStats {
  static double cooldown(WeaponSlot slot, WeaponRarity rarity) =>
      (slot == WeaponSlot.sniper
          ? 1.35
          : slot == WeaponSlot.shotgun
              ? .88
              : .12) *
      (1 - rarity.index * .075);
  static int damage(WeaponSlot slot, WeaponRarity rarity) =>
      ((slot == WeaponSlot.sniper
                  ? 90
                  : slot == WeaponSlot.shotgun
                      ? 23
                      : 28) *
              (1 + rarity.index * .15))
          .round();
  static int pellets(WeaponSlot slot) => slot == WeaponSlot.shotgun ? 6 : 1;
}

class KillEvent {
  const KillEvent(this.killer, this.victim, this.time);
  final String killer, victim;
  final double time;
}

/// Swept projectile: never tests only the destination (avoids tunnelling).
class Pellet {
  Pellet.pooled();
  final PooledVec3 position = PooledVec3(), direction = PooledVec3();
  int damage = 0;
  double traveled = 0;
}

/// Render-only debris. Removed from collision immediately, falls for a bounded
/// lifetime using the same GLB as the original structure. Never yields loot.
class FallingStructure {
  Obstacle? source;
  double y = 0, velocity = 0, remaining = 0;
}
