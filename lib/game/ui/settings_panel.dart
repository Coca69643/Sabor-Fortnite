import 'package:flutter/material.dart';
import '../../core/profile/player_profile.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

Future<void> showGameSettings(BuildContext context, PlayerProfile profile) =>
    showDialog<void>(
        context: context,
        builder: (context) => Dialog(
            backgroundColor: Colors.transparent,
            child: SettingsPanel(profile: profile)));

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, required this.profile});
  final PlayerProfile profile;
  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  @override
  Widget build(BuildContext context) {
    final s = widget.profile.settings;
    return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: BevelPanel(
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              const Text('AJUSTES DE CAMPO',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2)),
              const SizedBox(height: 8),
              _slider('Volume', s.volume, 0, 1, (v) => s.volume = v),
              _slider('Sensibilidade da câmera', s.cameraSensitivity, .3, 2.5,
                  (v) => s.cameraSensitivity = v),
              _slider('Sensibilidade de mira', s.aimSensitivity, .2, 1.5,
                  (v) => s.aimSensitivity = v),
              const Text('QUALIDADE GRÁFICA',
                  style: TextStyle(color: GameColors.blue)),
              Row(children: [
                for (final q in GraphicsQuality.values)
                  Expanded(
                      child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: GameButton(
                              label: const ['BAIXA', 'MÉDIA', 'ALTA'][q.index],
                              selected: s.quality == q,
                              compact: true,
                              onTap: () {
                                setState(() => s.quality = q);
                                widget.profile.save();
                              })))
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: GameButton(
                        label: 'INVERTER Y: ${s.invertY ? "SIM" : "NÃO"}',
                        compact: true,
                        selected: s.invertY,
                        onTap: () {
                          setState(() => s.invertY = !s.invertY);
                          widget.profile.save();
                        })),
                const SizedBox(width: 8),
                Expanded(
                    child: GameButton(
                        label: 'ÁUDIO: ${s.sound ? "ON" : "OFF"}',
                        compact: true,
                        selected: s.sound,
                        onTap: () {
                          setState(() => s.sound = !s.sound);
                          widget.profile.save();
                        }))
              ]),
              const SizedBox(height: 12),
              GameButton(
                  label: 'SALVAR E VOLTAR',
                  primary: true,
                  onTap: () {
                    widget.profile.save();
                    Navigator.pop(context);
                  }),
            ]))));
  }

  Widget _slider(String label, double value, double min, double max,
          ValueChanged<double> change) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label  ${value.toStringAsFixed(2)}×'),
        SliderTheme(
            data: SliderTheme.of(context).copyWith(
                activeTrackColor: GameColors.blue,
                thumbColor: GameColors.yellow,
                trackHeight: 3),
            child: Slider(
                value: value,
                min: min,
                max: max,
                onChanged: (v) => setState(() => change(v)),
                onChangeEnd: (_) => widget.profile.save())),
      ]);
}
