import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../game/audio/audio_manager.dart';
import '../game/ui/game_screen.dart';
import '../game/ui/lobby_character.dart';
import '../game/ui/settings_panel.dart';
import 'profile/player_profile.dart';
import 'profile/cosmetics.dart';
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

class _MainMenuState extends State<MainMenu> {
  final _profile = PlayerProfile();
  final _audio = AudioManager();
  bool _playing = false;
  int _page = 0, _category = 0;
  CosmeticItem? _preview;
  FieldReward? _rewardPreview;
  String _notice = '';
  static const _modes = [
    'BATTLE ROYALE SOLO',
    'ARENA RÁPIDA',
    'TREINO DE CONSTRUÇÃO & MIRA'
  ];
  @override
  void initState() {
    super.initState();
    unawaited(_profile.load());
    unawaited(_audio.initialize());
  }

  void _go(int page) => setState(() {
        _page = page;
        _preview = null;
        _rewardPreview = null;
        _notice = '';
      });
  void _save() {
    unawaited(_profile.save());
    setState(() {});
  }

  Appearance get _appearance {
    final a = _profile.appearance.copy();
    final item = _preview;
    if (item != null) {
      switch (item.kind) {
        case CosmeticKind.outfit:
          a.skin = item.variant;
        case CosmeticKind.backpack:
          a.backpack = item.variant;
        case CosmeticKind.extractor:
          a.extractor = item.variant;
        case CosmeticKind.wrap:
          a.weapon = item.variant;
        case CosmeticKind.emote:
          a.emote = item.variant;
      }
    }
    return a;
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
            body: SafeArea(child: LayoutBuilder(builder: (context, c) {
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
                            Positioned.fill(
                                child: LobbyCharacter(
                                    appearance: _appearance,
                                    previewKind: _preview?.kind.index ?? -1)),
                            const Positioned.fill(
                                child: IgnorePointer(
                                    child: DecoratedBox(
                                        decoration: BoxDecoration(
                                            gradient: LinearGradient(colors: [
                              Color(0xD9E4EADA),
                              Color(0x00E4EADA),
                              Color(0x66D6DCC4)
                            ], stops: [
                              0,
                              .5,
                              1
                            ]))))),
                            Positioned(
                                top: 16,
                                left: 22,
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text('TIMBERFALL',
                                          style: TextStyle(
                                              fontSize: 32,
                                              fontWeight: FontWeight.w700,
                                              fontStyle: FontStyle.italic,
                                              letterSpacing: 3,
                                              height: 1)),
                                      const Text('ILHA DO ECO  /  ACAMPAMENTO',
                                          style: TextStyle(
                                              fontSize: 10, letterSpacing: 2)),
                                    ])),
                            Positioned(
                                top: 16,
                                right: 22,
                                child: _glass(Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.hexagon_outlined,
                                          size: 18),
                                      Text(
                                          ' ${_profile.coins} CR   /   NÍV. ${_profile.level}',
                                          style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold)),
                                      const SizedBox(width: 16),
                                      SizedBox(
                                          width: 110,
                                          child: Column(children: [
                                            Text(
                                                '${_profile.xp % 250} / 250 XP'),
                                            const SizedBox(height: 4),
                                            LinearProgressIndicator(
                                                value:
                                                    (_profile.xp % 250) / 250,
                                                color: GameColors.ink,
                                                backgroundColor:
                                                    const Color(0xFFB9C7AD),
                                                minHeight: 7)
                                          ])),
                                    ]))),
                            Positioned(
                                left: 22,
                                top: 88,
                                bottom: 18,
                                width: 188,
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0; i < 5; i++)
                                        Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 6),
                                            child: SizedBox(
                                                height: 44,
                                                child: Material(
                                                    color: _page == i
                                                        ? const Color(
                                                            0xFFCFDCC4)
                                                        : const Color(
                                                            0xF0F0E6CF),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            5),
                                                    child: InkWell(
                                                        onTap: () => _go(i),
                                                        child: Padding(
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                                    horizontal:
                                                                        10),
                                                            child: Row(
                                                                children: [
                                                                  Icon(
                                                                      const [
                                                                        Icons
                                                                            .play_arrow,
                                                                        Icons
                                                                            .checkroom,
                                                                        Icons
                                                                            .route,
                                                                        Icons
                                                                            .explore,
                                                                        Icons
                                                                            .bar_chart
                                                                      ][i],
                                                                      size: 18),
                                                                  const SizedBox(
                                                                      width: 8),
                                                                  Expanded(
                                                                      child: Text(
                                                                          const [
                                                                            'JOGAR',
                                                                            'VESTIÁRIO',
                                                                            'PASSE DE CAMPO',
                                                                            'MODOS DE JOGO',
                                                                            'CARREIRA'
                                                                          ][i],
                                                                          maxLines:
                                                                              2,
                                                                          style: const TextStyle(
                                                                              fontSize: 12,
                                                                              height: 1.1,
                                                                              fontWeight: FontWeight.bold)))
                                                                ])))))),
                                      const Spacer(),
                                      GameButton(
                                          label: 'CONFIGURAÇÕES',
                                          compact: true,
                                          icon: Icons.tune,
                                          onTap: () => showGameSettings(
                                              context, _profile)),
                                    ])),
                            if (_page == 0)
                              Positioned(
                                  right: 22,
                                  top: 86,
                                  bottom: 22,
                                  width: 252,
                                  child: _play()),
                            if (_page == 1)
                              Positioned(
                                  right: 18,
                                  top: 82,
                                  bottom: 18,
                                  width: 325,
                                  child: _locker()),
                            if (_page == 2) ...[
                              Positioned(
                                  left: 235,
                                  top: 78,
                                  right: 24,
                                  child: Row(children: [
                                    Expanded(
                                        child: _glass(Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                          const FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text('PASSE DE CAMPO',
                                                  style: TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.bold))),
                                          Text(
                                              'TEMPORADA ZERO • ${_profile.passLevel}/20 • 250 XP por nível',
                                              maxLines: 2,
                                              style: const TextStyle(
                                                  fontSize: 11)),
                                        ]))),
                                    const SizedBox(width: 12),
                                    SizedBox(
                                        width: 218,
                                        child: GameButton(
                                            label: _profile.elite
                                                ? 'ELITE ATIVO'
                                                : 'PASSE ELITE • 500 CR',
                                            primary: !_profile.elite,
                                            onTap: _profile.elite
                                                ? null
                                                : () {
                                                    setState(() => _notice = _profile
                                                            .buyElite()
                                                        ? 'Passe Elite desbloqueado'
                                                        : 'Jogue para ganhar CR. São necessários 500 CR.');
                                                    _save();
                                                  })),
                                  ])),
                              Positioned(
                                  left: 235,
                                  right: 24,
                                  bottom: 16,
                                  height: 148,
                                  child: _pass()),
                              if (_rewardPreview != null)
                                Positioned(
                                    right: 24,
                                    top: 147,
                                    width: 230,
                                    child: _rewardDetails()),
                            ],
                            if (_page == 3 || _page == 4)
                              Positioned(
                                  left: 235,
                                  right: 24,
                                  top: 85,
                                  bottom: 20,
                                  child:
                                      _page == 3 ? _modesPanel() : _career()),
                            if (_page < 2)
                              Positioned(
                                  left: 230,
                                  bottom: 20,
                                  width: 300,
                                  child: IgnorePointer(
                                      child: _glass(Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(_preview?.name ?? 'BATEDOR DO ECO',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 17)),
                                        Text(
                                            _preview == null
                                                ? 'ARRASTE • GIRO 360° COM INÉRCIA'
                                                : '${kindLabel(_preview!.kind)} • ${rarityLabel(_preview!.rarity)}',
                                            style:
                                                const TextStyle(fontSize: 11)),
                                      ])))),
                            if (_notice.isNotEmpty)
                              Positioned(
                                  left: 235,
                                  right: 24,
                                  top: 55,
                                  child: Text(_notice,
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                          color: GameColors.ink,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12))),
                          ])))));
        })));
      });
  Widget _glass(Widget child) => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xEBF3EFDF),
          border: Border.all(color: const Color(0x66849F91)),
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [
            BoxShadow(
                color: Color(0x18000000), blurRadius: 12, offset: Offset(0, 4))
          ]),
      child: child);
  Widget _heading(String title, String subtitle) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(title,
                maxLines: 1,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 23))),
        Text(subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: GameColors.blue)),
        const SizedBox(height: 8)
      ]);
  Widget _play() =>
      _glass(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: SingleChildScrollView(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              _heading('SUA EXPEDIÇÃO', 'ILHA DO ECO • TEMPORADA ZERO'),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(_modes[_profile.mode.index],
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 20))),
              const SizedBox(height: 10),
              Text(
                  _profile.mode == ArenaMode.solo
                      ? 'Explore ruínas, abra baús e construa.\nA tempestade fecha em 3:40.'
                      : _profile.mode == ArenaMode.quick
                          ? 'Círculo veloz • tempestade em 1:40.'
                          : 'Sem tempestade ou dano dos alvos.\nMunição e materiais livres. Sem XP/CR.',
                  style: const TextStyle(fontSize: 12, height: 1.4)),
              const SizedBox(height: 8),
              GameButton(
                  label: 'MUDAR MODO', compact: true, onTap: () => _go(3)),
            ]))),
        const SizedBox(height: 8),
        GameButton(
            label: 'PRONTO!',
            icon: Icons.bolt,
            primary: true,
            onTap: () => setState(() => _playing = true)),
      ]));
  Color _rarity(ItemRarity r) => const [
        Color(0xFF75857B),
        Color(0xFF428AA7),
        Color(0xFF9367BC),
        Color(0xFFD49B30)
      ][r.index];
  IconData _icon(CosmeticKind k) => const [
        Icons.checkroom,
        Icons.backpack,
        Icons.handyman,
        Icons.format_paint,
        Icons.accessibility_new
      ][k.index];
  Widget _locker() =>
      _glass(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _heading('VESTIÁRIO', 'PRÉVIA AO VIVO • EQUIPAMENTO PERSISTENTE'),
        SizedBox(
            height: 36,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < 5; i++)
                Padding(
                    padding: const EdgeInsets.only(right: 5),
                    child: ChoiceChip(
                        label: Text(kindLabel(CosmeticKind.values[i]),
                            style: const TextStyle(fontSize: 11)),
                        selected: _category == i,
                        onSelected: (_) => setState(() {
                              _category = i;
                              _preview = null;
                            })))
            ])),
        const SizedBox(height: 8),
        Expanded(
            child: ListView(children: [
          for (final item
              in cosmeticCatalog.where((i) => i.kind.index == _category))
            Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                    onTap: () => setState(() => _preview = item),
                    child: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                            color: _preview == item
                                ? const Color(0xFFE1E9DC)
                                : const Color(0xFFF7F4E9),
                            border: Border(
                                left: BorderSide(
                                    color: _rarity(item.rarity), width: 4))),
                        child: Row(children: [
                          Icon(_icon(item.kind), color: _rarity(item.rarity)),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(item.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                Text(
                                    '${rarityLabel(item.rarity)} • ${_profile.owns(item) ? 'Disponível' : 'No Passe de Campo'}',
                                    style: const TextStyle(fontSize: 11))
                              ])),
                          Icon(
                              _profile.owns(item)
                                  ? Icons.check_circle_outline
                                  : Icons.lock_outline,
                              size: 18)
                        ])))),
        ])),
        if (_preview != null)
          GameButton(
              label: _profile.owns(_preview!) ? 'EQUIPAR' : 'VER NO PASSE',
              primary: true,
              onTap: () {
                if (_profile.equip(_preview!)) {
                  _notice = 'Equipado no lobby e na partida';
                  _save();
                } else {
                  _go(2);
                }
              }),
      ]));
  Widget _pass() => _glass(ListView.separated(
      key: const ValueKey("pass-track"),
      scrollDirection: Axis.horizontal,
      itemCount: 20,
      separatorBuilder: (_, __) => const SizedBox(width: 7),
      itemBuilder: (context, i) {
        final tier = i + 1;
        return SizedBox(
            width: 120,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('NÍVEL $tier',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: tier <= _profile.passLevel
                              ? GameColors.ink
                              : Colors.grey)),
                  for (final elite in [false, true])
                    Expanded(
                        child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Material(
                                color: elite
                                    ? const Color(0xFFECDDAD)
                                    : const Color(0xFFE0E8DE),
                                borderRadius: BorderRadius.circular(4),
                                child: InkWell(
                                    key: ValueKey(
                                        'reward-${elite ? 'elite' : 'free'}-$tier'),
                                    onTap: () => setState(() {
                                          _rewardPreview =
                                              FieldReward.at(tier, elite);
                                          _preview = _rewardPreview!.item;
                                        }),
                                    child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Row(children: [
                                          Icon(
                                              elite
                                                  ? Icons.workspace_premium
                                                  : Icons.card_giftcard,
                                              size: 16),
                                          const SizedBox(width: 4),
                                          Expanded(
                                              child: Text(
                                                  '${elite ? 'ELITE' : 'GRÁTIS'}\n${FieldReward.at(tier, elite).label}',
                                                  style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.bold),
                                                  maxLines: 2)),
                                          if (_profile.claimed.contains(
                                              FieldReward.at(tier, elite).id))
                                            const Icon(Icons.check, size: 13)
                                        ]))))))
                ]));
      }));
  Widget _rewardDetails() {
    final r = _rewardPreview!;
    final claimed = _profile.claimed.contains(r.id);
    return _glass(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(r.label,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      Text(r.item == null
          ? 'Créditos ganhos jogando'
          : rarityLabel(r.item!.rarity)),
      GameButton(
          label: claimed
              ? 'RESGATADO'
              : r.tier > _profile.passLevel
                  ? 'REQUER NÍVEL ${r.tier}'
                  : r.elite && !_profile.elite
                      ? 'REQUER ELITE'
                      : 'RESGATAR',
          compact: true,
          onTap: claimed ||
                  r.tier > _profile.passLevel ||
                  r.elite && !_profile.elite
              ? null
              : () {
                  _profile.claim(r);
                  _save();
                })
    ]));
  }

  Widget _modesPanel() =>
      _glass(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _heading('ESCOLHA SEU CAMPO', 'MODOS • REGRAS DIFERENTES, MESMA ILHA'),
        Expanded(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++)
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Material(
                        color: _profile.mode.index == i
                            ? const Color(0xFFD5E2CD)
                            : const Color(0xFFF9F4E5),
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                            key: ValueKey('mode-$i'),
                            onTap: () {
                              _profile.mode = ArenaMode.values[i];
                              _save();
                              _go(0);
                            },
                            child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: SingleChildScrollView(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Icon(
                                          const [
                                            Icons.terrain,
                                            Icons.cyclone,
                                            Icons.construction
                                          ][i],
                                          size: 46,
                                          color: GameColors.mint),
                                      const SizedBox(height: 12),
                                      Text(_modes[i],
                                          style: const TextStyle(
                                              fontSize: 19,
                                              fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 8),
                                      Text(
                                          const [
                                            '7 rivais em queda livre. Explore, equipe-se e sobreviva até o fim.',
                                            'Zona menor, fechamento acelerado. Combate sem esperar.',
                                            'Alvos sem ataque. Recursos e munição livres para praticar. Sem recompensas.'
                                          ][i],
                                          style: const TextStyle(fontSize: 12)),
                                      const SizedBox(height: 12),
                                      const Text('SELECIONAR →',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold))
                                    ])))))))
        ])),
      ]));
  Widget _career() =>
      _glass(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _heading('CARREIRA', 'REGISTRO LOCAL • ÚLTIMAS 30 PARTIDAS'),
        Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          for (final stat in [
            '${_profile.matches}\nPARTIDAS',
            '${_profile.wins}\nVITÓRIAS',
            '${_profile.totalKills}\nABATES',
            '${_profile.accuracy.toStringAsFixed(1)}%\nPRECISÃO'
          ])
            Text(stat,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))
        ]),
        const Divider(),
        Expanded(
            child: _profile.history.isEmpty
                ? const Center(
                    child: Text('Sua próxima expedição começa esta história.'))
                : ListView(children: [
                    for (final match in _profile.history)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(children: [
                            Icon(
                                match['victory'] == true
                                    ? Icons.emoji_events
                                    : Icons.flag_outlined,
                                color: GameColors.clay),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Text(
                                    '${match['date'].toString().split('T').first}  •  ${match['victory'] == true ? 'VITÓRIA' : 'EXPEDIÇÃO'}')),
                            Text(
                                '${match['kills']} ABATES  /  ${match['hits']}/${match['shots']} ACERTOS')
                          ]))
                  ])),
        const Text(
            'Precisão: projéteis que acertaram ÷ projéteis disparados. Corpo a corpo e treino não contam.',
            style: TextStyle(fontSize: 11)),
      ]));
  @override
  void dispose() {
    _profile.dispose();
    unawaited(_audio.dispose());
    super.dispose();
  }
}
