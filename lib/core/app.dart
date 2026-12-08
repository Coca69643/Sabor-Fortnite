import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../game/audio/audio_manager.dart';
import '../game/ui/game_screen.dart';
import '../game/ui/lobby_character.dart';
import '../game/ui/settings_panel.dart';
import 'profile/player_profile.dart';
import 'theme.dart';
import 'widgets.dart';

class TimberfallApp extends StatelessWidget {
  const TimberfallApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'TIMBERFALL',
      debugShowCheckedModeBanner: false,
      theme: gameTheme(),
      home: const MainMenu());
}

class MainMenu extends StatefulWidget {
  const MainMenu({super.key});
  @override
  State<MainMenu> createState() => _MainMenuState();
}

class _MainMenuState extends State<MainMenu>
    with SingleTickerProviderStateMixin {
  final _profile = PlayerProfile();
  final _audio = AudioManager();
  late final AnimationController _pulse;
  bool _playing = false;
  int _tab = 0;
  @override
  void initState() {
    super.initState();
    unawaited(_profile.load());
    unawaited(_audio.initialize());
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat(reverse: true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _profile,
      builder: (context, _) {
        _audio.enabled = _profile.settings.sound;
        _audio.masterVolume = _profile.settings.volume;
        if (_playing) {
          return GameScreen(
              profile: _profile,
              audio: _audio,
              onExit: () => setState(() => _playing = false));
        }
        return Scaffold(
            body: DecoratedBox(
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                      Color(0xFFA5D1E1),
                      Color(0xFFD1E1D5),
                      Color(0xFFF0DBAA)
                    ])),
                child: SafeArea(child: LayoutBuilder(builder: (context, c) {
                  final scale = math.min(c.maxWidth / 900, c.maxHeight / 420);
                  return Center(
                      child: SizedBox(
                          width: 900 * scale,
                          height: 420 * scale,
                          child: FittedBox(
                              child: SizedBox(
                                  width: 900,
                                  height: 420,
                                  child: Stack(children: [
                                    Positioned(
                                        left: 285,
                                        top: 60,
                                        bottom: 26,
                                        width: 335,
                                        child: LobbyCharacter(
                                            appearance: _profile.appearance)),
                                    Positioned(
                                        left: 25,
                                        top: 18,
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text('TIMBERFALL',
                                                  style: TextStyle(
                                                      fontSize: 38,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontStyle:
                                                          FontStyle.italic,
                                                      letterSpacing: 3,
                                                      height: 1)),
                                              const Text(
                                                  'FORJE SEU ÚLTIMO AMANHÃ',
                                                  style: TextStyle(
                                                      fontSize: 10,
                                                      letterSpacing: 3,
                                                      color: GameColors.blue)),
                                            ])),
                                    Positioned(
                                        right: 24,
                                        top: 20,
                                        width: 275,
                                        child: BevelPanel(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 14, vertical: 8),
                                            child: Row(children: [
                                              const Icon(Icons.hexagon_outlined,
                                                  color: GameColors.yellow,
                                                  size: 23),
                                              const SizedBox(width: 9),
                                              Text('NV. ${_profile.level}',
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 19)),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                  child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                    Text(
                                                        '${_profile.xp % 250} / 250 XP',
                                                        style: const TextStyle(
                                                            fontSize: 10,
                                                            color: GameColors
                                                                .ink)),
                                                    LinearProgressIndicator(
                                                        value: (_profile.xp %
                                                                250) /
                                                            250,
                                                        color: GameColors.blue,
                                                        backgroundColor:
                                                            const Color(
                                                                0xFFB2C8C4),
                                                        minHeight: 7),
                                                  ])),
                                              const SizedBox(width: 14),
                                              Text('${_profile.coins} CR',
                                                  style: const TextStyle(
                                                      color: GameColors.yellow,
                                                      fontWeight:
                                                          FontWeight.w700)),
                                            ]))),
                                    Positioned(
                                        left: 25,
                                        top: 105,
                                        width: 195,
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              for (var i = 0; i < 3; i++)
                                                Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            bottom: 10),
                                                    child: GameButton(
                                                        label: const [
                                                          'JOGAR',
                                                          'VESTIÁRIO',
                                                          'PASSE / LOJA'
                                                        ][i],
                                                        icon: const [
                                                          Icons.play_arrow,
                                                          Icons.checkroom,
                                                          Icons.auto_awesome
                                                        ][i],
                                                        selected: _tab == i,
                                                        onTap: () => setState(
                                                            () => _tab = i))),
                                              GameButton(
                                                  label: 'CONFIGURAÇÕES',
                                                  icon: Icons.tune,
                                                  compact: true,
                                                  onTap: () => showGameSettings(
                                                      context, _profile)),
                                              const SizedBox(height: 22),
                                              const Text(
                                                  'ILHA DO ECO • TEMPORADA ZERO',
                                                  style: TextStyle(
                                                      color: Color(0x80304749),
                                                      fontSize: 10,
                                                      letterSpacing: 1,
                                                      height: 1.7)),
                                            ])),
                                    const Positioned(
                                        left: 325,
                                        bottom: 15,
                                        child: Text(
                                            'BATEDOR  /  ARRASTE PARA GIRAR',
                                            style: TextStyle(
                                                color: GameColors.blue,
                                                fontSize: 11,
                                                letterSpacing: 1.5))),
                                    Positioned(
                                        right: 24,
                                        top: 93,
                                        bottom: 22,
                                        width: 246,
                                        child: _rightPanel()),
                                  ])))));
                }))));
      });

  Widget _rightPanel() => BevelPanel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 24),
                child: _tab == 0
                    ? _playPanel()
                    : _tab == 1
                        ? _locker()
                        : _shop())),
        if (_tab == 0) ...[
          const SizedBox(height: 8),
          _stormDescription(),
          const SizedBox(height: 8),
          _readyButton(),
        ],
      ]));
  Widget _readyButton() => AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) =>
          Transform.scale(scale: 1 + _pulse.value * .018, child: child),
      child: GameButton(
          label: 'PRONTO!',
          icon: Icons.bolt,
          primary: true,
          onTap: () => setState(() => _playing = true)));

  Widget _playPanel() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('ESCOLHA SEU CAMPO',
            style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                fontStyle: FontStyle.italic)),
        const Text('Escolha sua expedição',
            style: TextStyle(color: Color(0x99304749), fontSize: 12)),
        const SizedBox(height: 10),
        GameButton(
            label: 'SOLO • 7 BOTS',
            selected: _profile.mode == ArenaMode.solo,
            onTap: () {
              _profile.mode = ArenaMode.solo;
              _profile.save();
            }),
        const SizedBox(height: 8),
        GameButton(
            label: 'ARENA RÁPIDA',
            selected: _profile.mode == ArenaMode.quick,
            onTap: () {
              _profile.mode = ArenaMode.quick;
              _profile.save();
            }),
      ]);
  Widget _stormDescription() => Text(
        _profile.mode == ArenaMode.solo
            ? 'Explore ruínas, abra baús e construa.\nA tempestade fecha em 3:40.'
            : 'Zona menor. Tempestade em 1:40.\nOs mesmos rivais, sem tempo a perder.',
        style: const TextStyle(
            color: Color(0xB3304749), fontSize: 12, height: 1.5),
      );
  Widget _locker() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('VESTIÁRIO',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700)),
        const Text('TRAJE',
            style: TextStyle(
                color: GameColors.blue, fontSize: 11, letterSpacing: 2)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < 4; i++)
            SizedBox(
                width: 100,
                child: GameButton(
                    label: const ['CAMPO', 'ARGILA', 'SERRANO', 'SOLAR'][i] +
                        (_profile.unlocked.contains(i) ? '' : ' 🔒'),
                    compact: true,
                    selected: _profile.appearance.skin == i,
                    onTap: _profile.unlocked.contains(i)
                        ? () {
                            _profile.appearance.skin = i;
                            _profile.save();
                          }
                        : null))
        ]),
        const SizedBox(height: 12),
        const Text('MOCHILA',
            style: TextStyle(
                color: GameColors.blue, fontSize: 11, letterSpacing: 2)),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (var i = 0; i < 3; i++)
            GameButton(
                label: const ['TÁTICA', 'TRILHA', 'LONA'][i],
                compact: true,
                selected: _profile.appearance.backpack == i,
                onTap: () {
                  _profile.appearance.backpack = i;
                  _profile.save();
                })
        ]),
        const SizedBox(height: 12),
        const Text('ACABAMENTO DA ARMA',
            style: TextStyle(
                color: GameColors.blue, fontSize: 11, letterSpacing: 2)),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (var i = 0; i < 3; i++)
            GameButton(
                label: const ['OURO', 'GELO', 'ÍON'][i],
                compact: true,
                selected: _profile.appearance.weapon == i,
                onTap: () {
                  _profile.appearance.weapon = i;
                  _profile.save();
                })
        ]),
      ]);
  Widget _shop() =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('PASSE DE CAMPO',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700)),
        const Text(
            'Créditos ganhos jogando.\nSem dinheiro real ou compras externas.',
            style: TextStyle(fontSize: 11, color: Color(0xB3304749))),
        const SizedBox(height: 12),
        for (final id in [2, 3])
          Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: BevelPanel(
                  color: id == 2
                      ? const Color(0xFFD9CCAA)
                      : const Color(0xFFE9DEC6),
                  padding: const EdgeInsets.all(10),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                            id == 2
                                ? Icons.auto_awesome
                                : Icons.wb_sunny_outlined,
                            color:
                                id == 2 ? GameColors.clay : GameColors.yellow,
                            size: 30),
                        Text(id == 2 ? 'TRAJE SERRANO' : 'TRAJE SOLAR',
                            textAlign: TextAlign.center,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        GameButton(
                            label: _profile.unlocked.contains(id)
                                ? 'DESBLOQUEADO'
                                : 'RESGATAR • 150 CR',
                            compact: true,
                            onTap: _profile.unlocked.contains(id) ||
                                    _profile.coins < 150
                                ? null
                                : () {
                                    if (_profile.unlock(id)) _profile.save();
                                  }),
                      ]))),
      ]);
  @override
  void dispose() {
    _pulse.dispose();
    _profile.dispose();
    _audio.dispose();
    super.dispose();
  }
}
