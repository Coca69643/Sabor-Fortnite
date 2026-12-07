import 'dart:ui';
import '../entities/entities.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'render_resources.dart';

/// Distinct receivers/barrels/stocks/grips, attached to the right-hand rig.
class WeaponMeshes {
  static List<Face3> make(WeaponSlot slot, Color accent) {
    const steel = Color(0xFF747E79), wood = Color(0xFF99764F);
    final faces = <Face3>[];
    void part(Vec3 p, Vec3 size, Color color) {
      faces.addAll(Meshes.box(p, size, color).map((f) => Face3(
          f.vertices, f.color,
          uv: f.textureUV,
          material:
              color == wood ? SurfaceMaterial.wood : SurfaceMaterial.metal)));
    }

    switch (slot) {
      case WeaponSlot.pickaxe:
        part(const Vec3(0, -.06, -.12), const Vec3(.09, .1, 1.25), wood);
        part(const Vec3(0, -.12, .86), const Vec3(.95, .19, .17), steel);
        part(const Vec3(.4, -.22, .86), const Vec3(.12, .16, .12), accent);
      case WeaponSlot.rifle:
        part(const Vec3(0, -.08, .12), const Vec3(.19, .19, .64), steel);
        part(const Vec3(0, -.06, -.22), const Vec3(.17, .17, .28), wood);
        part(const Vec3(0, -.03, .67), const Vec3(.07, .08, .62), steel);
        part(const Vec3(0, -.27, .19), const Vec3(.13, .24, .22), steel);
        part(const Vec3(0, .12, .3), const Vec3(.08, .06, .24), accent);
        part(const Vec3(0, -.18, .49), const Vec3(.16, .1, .3), wood);
      case WeaponSlot.shotgun:
        part(const Vec3(0, -.06, -.15), const Vec3(.19, .2, .32), wood);
        part(const Vec3(0, -.07, .2), const Vec3(.24, .22, .48), steel);
        for (final x in [-.075, .075]) {
          part(Vec3(x, -.02, .66), const Vec3(.09, .12, .62), steel);
        }
        part(const Vec3(0, -.19, .59), const Vec3(.24, .15, .24), wood);
        part(const Vec3(0, -.24, .04), const Vec3(.12, .2, .13), wood);
      case WeaponSlot.sniper:
        part(const Vec3(0, -.06, .1), const Vec3(.17, .19, .7), steel);
        part(const Vec3(0, .0, .8), const Vec3(.06, .06, .9), steel);
        part(const Vec3(0, .18, .2), const Vec3(.12, .12, .4), steel);
      case WeaponSlot.heal:
        part(const Vec3(0, -.1, .15), const Vec3(.4, .3, .42),
            const Color(0xFF8BA176));
        part(const Vec3(0, .2, .17), const Vec3(.09, .02, .3),
            const Color(0xFFF2EAD9));
        part(const Vec3(0, .2, .17), const Vec3(.26, .025, .08),
            const Color(0xFFF2EAD9));
    }
    return faces;
  }
}
