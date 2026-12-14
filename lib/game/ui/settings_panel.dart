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
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.profile.settings;
    return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: BevelPanel(
            child: SingleChildScrollView(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              Row(children: [
                const Expanded(
                  child: Text('AJUSTES DE CAMPO',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6)),
                ),
                GameButton(
                    label: 'GERAL',
                    compact: true,
                    selected: _tab == 0,
                    onTap: () => setState(() => _tab = 0)),
                const SizedBox(width: 6),
                GameButton(
                    label: 'HUD & LUNETA',
                    compact: true,
                    selected: _tab == 1,
                    onTap: () => setState(() => _tab = 1)),
              ]),
              const SizedBox(height: 10),
              if (_tab == 0) ...[
                _slider('Volume', s.volume, 0, 1, (v) => s.volume = v),
                _slider('Sensibilidade da câmera', s.cameraSensitivity, .3, 2.5,
                    (v) => s.cameraSensitivity = v),
                _slider('Sensibilidade de mira', s.aimSensitivity, .2, 1.5,
                    (v) => s.aimSensitivity = v),
                const Text('PREDEFINIÇÃO DE APARELHO',
                    style: TextStyle(
                        color: GameColors.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Row(children: [
                  for (final q in GraphicsQuality.values)
                    Expanded(
                        child: Padding(
                            padding: const EdgeInsets.all(2.5),
                            child: GameButton(
                                label: const [
                                  'ENTRADA · 60%',
                                  'INTERMED. · 80%',
                                  'TOPO · 100%'
                                ][q.index],
                                selected: s.quality == q,
                                compact: true,
                                onTap: () {
                                  setState(() {
                                    s.quality = q;
                                    s.renderScale = 0.0;
                                  });
                                  widget.profile.save();
                                })))
                ]),
                const SizedBox(height: 6),
                const Text('MODO DE MIRA MOBILE',
                    style: TextStyle(
                        color: GameColors.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Row(children: [
                  for (final m in AimMode.values)
                    Expanded(
                        child: Padding(
                            padding: const EdgeInsets.all(2.5),
                            child: GameButton(
                                label: const [
                                  'MANUAL',
                                  'ASSISTIDO',
                                  'TIRO AUTO'
                                ][m.index],
                                selected: s.aimMode == m,
                                compact: true,
                                onTap: () {
                                  setState(() => s.aimMode = m);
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
              ] else ...[
                _slider('Sensibilidade da luneta 3×', s.scopeSensitivity, .15,
                    1.2, (v) => s.scopeSensitivity = v),
                _slider(
                    s.renderScale <= 0.01
                        ? 'Escala de resolução (Auto)'
                        : 'Escala de resolução',
                    s.renderScale <= 0.01 ? 0.85 : s.renderScale,
                    .55,
                    1.0,
                    (v) => s.renderScale = v),
                _slider('Tamanho dos botões HUD', s.hudScale, .85, 1.15,
                    (v) => s.hudScale = v),
                _slider('Opacidade do HUD', s.hudOpacity, .45, 1.0,
                    (v) => s.hudOpacity = v),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                      child: GameButton(
                          label:
                              'COLETA: ${s.autoPickup ? "AUTO" : "BOTÃO"}',
                          compact: true,
                          selected: s.autoPickup,
                          onTap: () {
                            setState(() => s.autoPickup = !s.autoPickup);
                            widget.profile.save();
                          })),
                  const SizedBox(width: 8),
                  Expanded(
                      child: GameButton(
                          label:
                              'LAYOUT: ${s.leftHanded ? "CANHOTO" : "DESTRO"}',
                          compact: true,
                          selected: s.leftHanded,
                          onTap: () {
                            setState(() => s.leftHanded = !s.leftHanded);
                            widget.profile.save();
                          })),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                      child: GameButton(
                          label:
                              'MÚSICA LOBBY: ${s.lobbyMusic ? "ON" : "OFF"}',
                          compact: true,
                          selected: s.lobbyMusic,
                          onTap: () {
                            setState(() => s.lobbyMusic = !s.lobbyMusic);
                            widget.profile.save();
                          })),
                  const SizedBox(width: 8),
                  Expanded(
                      child: GameButton(
                          label:
                              'CONTATO DEBUG: ${s.debugBounds ? "ON" : "OFF"}',
                          compact: true,
                          selected: s.debugBounds,
                          onTap: () {
                            setState(() => s.debugBounds = !s.debugBounds);
                            widget.profile.save();
                          })),
                ]),
              ],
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
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                onChanged: (v) => setState(() => change(v)),
                onChangeEnd: (_) => widget.profile.save())),
      ]);
}
