import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/profile/player_profile.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../telemetry/perf_diagnostics.dart';

Future<void> showGameSettings(BuildContext context, PlayerProfile profile) =>
    showDialog<void>(
        context: context,
        builder: (context) => Dialog(
            backgroundColor: Colors.transparent,
            child: SettingsPanel(profile: profile)));

Future<void> openPerformanceReport(BuildContext context) =>
    Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => const PerformanceReportScreen()));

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
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('AJUSTES DE CAMPO',
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.6)),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: GameButton(
                      label: 'Relatório de desempenho',
                      compact: true,
                      onTap: () => openPerformanceReport(context)),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: GameButton(
                      label: 'GERAL',
                      compact: true,
                      selected: _tab == 0,
                      onTap: () => setState(() => _tab = 0)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: GameButton(
                      label: 'HUD & LUNETA',
                      compact: true,
                      selected: _tab == 1,
                      onTap: () => setState(() => _tab = 1)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: GameButton(
                      label: 'DESEMPENHO',
                      compact: true,
                      selected: _tab == 2,
                      onTap: () => setState(() => _tab = 2)),
                ),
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
              ] else if (_tab == 1) ...[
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
              ] else ...[
                const Text('DIAGNÓSTICO EM TELA DURANTE A PARTIDA',
                    style: TextStyle(
                        color: GameColors.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                GameButton(
                    label:
                        'FPS, P95 E ETAPA MAIS LENTA: ${s.showPerfOverlay ? "LIGADO" : "DESLIGADO"}',
                    selected: s.showPerfOverlay,
                    onTap: () {
                      setState(() => s.showPerfOverlay = !s.showPerfOverlay);
                      widget.profile.save();
                    }),
                const SizedBox(height: 10),
                const Text('ARQUIVO CIRCULAR (60 S) E ENCERRAMENTO DO SISTEMA',
                    style: TextStyle(
                        color: GameColors.blue,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                GameButton(
                    label: 'Relatório de desempenho',
                    icon: Icons.assignment_outlined,
                    onTap: () => openPerformanceReport(context)),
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

/// Offline "Relatório de desempenho" screen (<= 8 KB) with Copy action.
class PerformanceReportScreen extends StatefulWidget {
  const PerformanceReportScreen({super.key, this.initialReport});
  final String? initialReport;

  @override
  State<PerformanceReportScreen> createState() =>
      _PerformanceReportScreenState();
}

class _PerformanceReportScreenState extends State<PerformanceReportScreen> {
  String _report = '';
  bool _loading = true;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialReport != null) {
      _report = PerformanceReportBuilder.enforceUtf8Limit(
          widget.initialReport!, PerformanceReportBuilder.maxReportBytes);
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final text = await PerfDiagnosticsService.instance.buildCurrentReport();
    if (!mounted) return;
    setState(() {
      _report = text;
      _loading = false;
      _copied = false;
    });
  }

  Future<void> _copy() async {
    if (_report.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _report));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final byteCount = utf8.encode(_report).length;
    return Scaffold(
      backgroundColor: const Color(0xFF09131C),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: BevelPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Relatório de desempenho',
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GameButton(
                      label: _copied ? 'Copiado' : 'Copiar',
                      primary: true,
                      compact: true,
                      icon: Icons.copy_rounded,
                      onTap: _loading ? null : _copy,
                    ),
                    const SizedBox(width: 6),
                    GameButton(
                      label: 'VOLTAR',
                      compact: true,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Sem internet  •  $byteCount / ${PerformanceReportBuilder.maxReportBytes} bytes',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xB3304749),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFF101D28),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0x33304749)),
                    ),
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : Scrollbar(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(10),
                              child: SelectableText(
                                _report,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  height: 1.35,
                                  color: Color(0xFFEFF4F6),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
