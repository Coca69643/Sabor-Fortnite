import '../../core/profile/player_profile.dart';
import '../animation/actor_pose.dart';
import '../fsm/player_fsm.dart';
import '../fsm/bot_fsm.dart';
import '../engine/math3d.dart';

enum ObstacleKind { crate, wall, ramp, tree, rock }

enum LootKind { health, shield, ammo, wood, stone, weapon, chest }

enum WeaponRarity { common, rare, epic, legendary }

enum WeaponSlot { pickaxe, rifle, shotgun, heal }

enum MatchPhase { playing, victory, eliminated }

enum BuildKind { wall, ramp }

enum MaterialKind { wood, stone }

class Actor {
  Actor(this.position, {this.yaw = 0, this.health = 100});
  Vec3 position;
  double yaw;
  double health;
  final fsm = PlayerFsm();
  final pose = ActorPose();
  Appearance appearance = Appearance();
  double speed = 0;
  double dissolve = 0;
  double shield = 0;
  double verticalSpeed = 0;
  bool grounded = true;
  bool get alive => health > 0;
}

class Bot extends Actor {
  Bot(super.position, {required this.id, required this.patrolTarget});
  final brain = BotFsm();
  double heardRemaining = 0, hurtRemaining = 0, healBudget = 50;
  Vec3? heardPosition;
  Vec3? cover;
  bool builtCover = false;
  final int id;
  Vec3 patrolTarget;
  double shotCooldown = 1.8;
  double stuckTime = 0;
}

class Obstacle {
  const Obstacle({
    required this.position,
    required this.size,
    required this.kind,
    this.yaw = 0,
    this.built = false,
    this.stone = false,
  });
  final Vec3 position; // Base center, not geometric center.
  final Vec3 size;
  final double yaw;
  final ObstacleKind kind;
  final bool built;
  final bool stone;
  Vec3 get center => position + Vec3(0, size.y / 2, 0);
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
  Tracer(this.start, this.end, {this.enemy = false});
  final Vec3 start;
  final Vec3 end;
  final bool enemy;
  double remaining = 0.12;
}
