import 'package:flutter/material.dart';
import '../../core/profile/player_profile.dart';
import 'gpu_scene.dart';

class LobbyCharacter extends StatefulWidget {
  const LobbyCharacter({super.key, required this.appearance});
  final Appearance appearance;
  @override
  State<LobbyCharacter> createState() => _LobbyCharacterState();
}

class _LobbyCharacterState extends State<LobbyCharacter> {
  double _yaw = .35;
  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Girar personagem',
      child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (e) => setState(() => _yaw += e.delta.dx * .012),
          child: Stack(fit: StackFit.expand, children: [
            const DecoratedBox(
                decoration: BoxDecoration(
                    gradient: RadialGradient(
                        center: Alignment(0, .2),
                        radius: .85,
                        colors: [Color(0x66FFFFFF), Color(0x00FFFFFF)]))),
            GpuScene(lobbyYaw: _yaw, appearance: widget.appearance),
          ])));
}
