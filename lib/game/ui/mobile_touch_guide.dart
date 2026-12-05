import 'package:flutter/material.dart';
import '../../core/theme.dart';

/// A small phone-shaped touch map, intentionally free of keyboard legends.
class MobileTouchGuide extends StatelessWidget {
  const MobileTouchGuide({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
      label:
          'Joystick esquerdo para mover. Arraste no centro para mirar. Botões à direita para atirar, pular e construir.',
      child: ExcludeSemantics(
          child: Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
            border: Border.all(color: Colors.white12),
            borderRadius: BorderRadius.circular(12),
            color: Colors.black12),
        child: Row(children: [
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white38)),
                child:
                    const Icon(Icons.circle, size: 10, color: Colors.white54)),
            const Text('MOVER',
                style: TextStyle(fontSize: 8, color: Colors.white54)),
          ]),
          const Expanded(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                Icon(Icons.swipe_outlined, size: 21, color: Colors.white38),
                Text('ARRASTAR / MIRA',
                    style: TextStyle(fontSize: 8, color: Colors.white54))
              ])),
          const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(children: [
              Icon(Icons.my_location, size: 17, color: GameColors.blue),
              SizedBox(width: 7),
              Icon(Icons.arrow_upward, size: 17, color: Colors.white54),
              SizedBox(width: 7),
              Icon(Icons.construction, size: 17, color: Colors.white54)
            ]),
            Text('TIRO • PULO • PEÇAS',
                style: TextStyle(fontSize: 8, color: Colors.white54)),
          ]),
        ]),
      )));
}
