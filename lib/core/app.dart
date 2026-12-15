import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../game/audio/audio_manager.dart';
import '../game/telemetry/perf_diagnostics.dart';
import '../game/ui/game_screen.dart';
import '../game/ui/lobby_character.dart';
import '../game/ui/settings_panel.dart';
import 'navigation_fsm.dart';
import 'profile/cosmetics.dart';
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

class _MainMenuState extends State<MainMenu> with WidgetsBindingObserver {
  final _profile = PlayerProfile();
  final _audio = AudioManager();
  final _nav = AppNavigationFsm();
  int _category = 0;
  CosmeticItem? _preview;
  FieldReward? _rewardPreview;
  String _notice = '';

  static const _modes = [
    'BATTLE ROYALE SOLO',
    'ARENA RÁPIDA',
    'TREINO DE CONSTRUÇÃO & MIRA'
  ];

  static const _navPages = [
    AppPage.lobby,
    AppPage.locker,
    AppPage.pass,
    AppPage.modes,
    AppPage.career,
  ];

  static const _navLabels = [
    'JOGAR',
    'VESTIÁRIO',
    'PASSE DE CAMPO',
    'MODOS DE JOGO',
    'CARREIRA',
  ];

  static const _navIcons = [
    Icons.play_arrow_rounded,
    Icons.checkroom_rounded,
    Icons.route_rounded,
    Icons.explore_rounded,
    Icons.bar_chart_rounded,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PerfDiagnosticsService.instance.recordAppNavigation(_nav.current.index);
    _nav.addListener(_onNavChanged);
    unawaited(_initServices());
  }

  Future<void> _initServices() async {
    await _profile.load();
    await _audio.initialize();
    unawaited(PerfDiagnosticsService.instance.resolveFilesDir());
    _syncAudioState();
  }

  void _onNavChanged() {
    PerfDiagnosticsService.instance.recordAppNavigation(_nav.current.index);
    if (!mounted) return;
    _syncAudioState();
    setState(() {});
  }

  void _syncAudioState() {
    _audio.enabled = _profile.settings.sound;
    _audio.musicEnabled = _profile.settings.lobbyMusic;
    _audio.masterVolume = _profile.settings.volume;
    unawaited(_audio.setLobbyMusic(_nav.current != AppPage.inMatch));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_audio.setLobbyMusic(false));
    } else {
      _syncAudioState();
    }
  }

  void _go(AppPage page) {
    _preview = null;
    _rewardPreview = null;
    _notice = '';
    if (!_nav.goTo(page)) {
      setState(() {});
    }
  }

  void _back() {
    _preview = null;
    _rewardPreview = null;
    _notice = '';
    _nav.back();
  }

  void _startMatch() {
    _preview = null;
    _rewardPreview = null;
    _notice = '';
    _nav.startMatch();
  }

  void _save() {
    unawaited(_profile.save());
    _syncAudioState();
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
        _syncAudioState();
        if (_nav.current == AppPage.inMatch) {
          return GameScreen(
              profile: _profile,
              audio: _audio,
              onExit: () => _nav.exitMatch());
        }
        return PopScope(
          canPop: !_nav.canGoBack,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _nav.canGoBack) _back();
          },
          child: Scaffold(
            backgroundColor: const Color(0xFF09131C),
            body: LayoutBuilder(builder: (context, outer) {
              final fullW = outer.maxWidth;
              final isLocker = _nav.current == AppPage.locker;
              final isFullOpaquePage = _nav.current == AppPage.pass ||
                  _nav.current == AppPage.modes ||
                  _nav.current == AppPage.career;
              final studioLeftWidth = (fullW * 0.40).clamp(180.0, 720.0);

              return Stack(children: [
                // Base studio floor when in Locker so 3D viewport has opaque backing.
                if (isLocker)
                  const Positioned.fill(
                      child: ColoredBox(color: Color(0xFF0B1722))),

                // Layer 0: Single persistent 3D LobbyCharacter.
                // Runs ONLY in Lobby (100% edge-to-edge) and Locker (left 40% preview).
                // Paused on Pass, Modes, and Career.
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: isLocker ? studioLeftWidth : fullW,
                  child: LobbyCharacter(
                    key: const ValueKey('lobby-3d'),
                    appearance: _appearance,
                    previewKind: _preview?.kind.index ?? -1,
                    paused: !_nav.rendersLobby3D,
                  ),
                ),

                // Subtle edge vignette only on Lobby so text stays readable over sky/sand.
                if (_nav.current == AppPage.lobby)
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0x990A1720),
                              Color(0x000A1720),
                              Color(0xAA0A1720),
                            ],
                            stops: [0.0, 0.46, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),

                // Layer 1: Dedicated 100% opaque full-screen page surface for subpages.
                if (isLocker)
                  Positioned(
                    left: studioLeftWidth,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: const ColoredBox(
                      key: ValueKey('opaque-page-locker'),
                      color: Color(0xFF0E1B26),
                    ),
                  ),
                if (isFullOpaquePage)
                  Positioned.fill(
                    child: ColoredBox(
                      key: ValueKey('opaque-page-${_nav.current.name}'),
                      color: const Color(0xFF0E1B26),
                    ),
                  ),

                // Layer 2: SafeArea applied ONLY to interactive controls, never to 3D/background.
                Positioned.fill(
                  child: SafeArea(
                    child: LayoutBuilder(builder: (context, safe) {
                      final compact =
                          safe.maxHeight < 360 || safe.maxWidth < 680;
                      return Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 10 : 16,
                          vertical: compact ? 6 : 10,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTopBar(compact),
                            SizedBox(height: compact ? 6 : 10),
                            if (_notice.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  _notice,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    color: GameColors.yellow,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            Expanded(
                              child: switch (_nav.current) {
                                AppPage.lobby =>
                                  _buildLobbyPage(safe, compact),
                                AppPage.locker => _buildLockerPage(
                                    safe, compact, studioLeftWidth),
                                AppPage.pass => _buildPassPage(safe, compact),
                                AppPage.modes => _buildModesPage(safe, compact),
                                AppPage.career =>
                                  _buildCareerPage(safe, compact),
                                AppPage.inMatch => const SizedBox.shrink(),
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ]);
            }),
          ),
        );
      });

  Widget _buildTopBar(bool compact) {
    final onSubpage = _nav.current != AppPage.lobby;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          if (onSubpage) ...[
            Flexible(
              flex: 2,
              child: GameButton(
                key: const ValueKey('nav-back'),
                label: 'VOLTAR',
                icon: Icons.arrow_back,
                compact: true,
                onTap: _back,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'TIMBERFALL',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: compact ? 19 : 25,
                        fontWeight: FontWeight.w800,
                        fontStyle: FontStyle.italic,
                        letterSpacing: 2.2,
                        height: 1.0,
                        color: Colors.white,
                      ),
                    ),
                    if (!compact && !onSubpage)
                      const Text(
                        'ILHA DO ECO  •  TEMPORADA ZERO',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.6,
                          color: Color(0xCCDAE6DF),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 4,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 8 : 12,
                  vertical: compact ? 4 : 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xEB132533),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: const Color(0x5579D9E5)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.hexagon_outlined,
                      size: 16, color: GameColors.yellow),
                  Text(
                    ' ${_profile.coins} CR  •  NÍV. ${_profile.level}',
                    style: TextStyle(
                      fontSize: compact ? 12 : 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: compact ? 76 : 104,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_profile.xp % 250} / 250 XP',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFFD8E4DF),
                          ),
                        ),
                        const SizedBox(height: 2),
                        LinearProgressIndicator(
                          value: (_profile.xp % 250) / 250,
                          color: GameColors.yellow,
                          backgroundColor: const Color(0x44B9C7AD),
                          minHeight: 7,
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 3,
            child: GameButton(
              label: 'CONFIGURAÇÕES',
              compact: true,
              icon: Icons.tune,
              onTap: () => showGameSettings(context, _profile),
            ),
          ),
        ]),
        SizedBox(height: compact ? 4 : 6),
        SizedBox(
          height: compact ? 34 : 38,
          child: Row(children: [
            for (var i = 0; i < _navPages.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _TopTabButton(
                  label: _navLabels[i],
                  icon: _navIcons[i],
                  selected: _nav.current == _navPages[i],
                  onTap: () => _go(_navPages[i]),
                ),
              ),
            ],
          ]),
        ),
      ],
    );
  }

  Widget _buildLobbyPage(BoxConstraints safe, bool compact) {
    final cardWidth = math.min(316.0, safe.maxWidth * 0.44);
    return Stack(children: [
      Positioned(
        left: 0,
        bottom: 0,
        width: math.min(280.0, safe.maxWidth * 0.46),
        child: IgnorePointer(
          child: _surfaceCard(
            compact: compact,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'BATEDOR DO ECO',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: GameColors.ink,
                  ),
                ),
                const Text(
                  'ARRASTE • GIRO 360° COM INÉRCIA',
                  style: TextStyle(fontSize: 11, color: GameColors.blue),
                ),
              ],
            ),
          ),
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        bottom: 0,
        width: cardWidth,
        child: _surfaceCard(
          compact: compact,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _heading('SUA EXPEDIÇÃO', 'ILHA DO ECO • TEMPORADA ZERO',
                          compact: compact),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _modes[_profile.mode.index],
                          maxLines: 1,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            color: GameColors.ink,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _profile.mode == ArenaMode.solo
                            ? 'Explore ruínas, abra baús e construa.\nA tempestade fecha em 3:40.'
                            : _profile.mode == ArenaMode.quick
                                ? 'Círculo veloz • tempestade em 1:40.'
                                : 'Sem tempestade ou dano dos alvos.\nMunição e materiais livres. Sem XP/CR.',
                        style: TextStyle(
                          fontSize: compact ? 11 : 12,
                          height: 1.35,
                          color: GameColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  flex: 2,
                  child: GameButton(
                    label: 'MUDAR MODO',
                    compact: true,
                    onTap: () => _go(AppPage.modes),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: GameButton(
                    label: 'PRONTO!',
                    icon: Icons.bolt,
                    primary: true,
                    onTap: _startMatch,
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _buildLockerPage(
      BoxConstraints safe, bool compact, double studioLeftWidth) {
    final leftPaneWidth =
        (studioLeftWidth - 16).clamp(140.0, safe.maxWidth * 0.42);
    final items =
        cosmeticCatalog.where((i) => i.kind.index == _category).toList();
    final activeItem = _preview;

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Left ~40% lets touch gestures pass through to the 3D turntable below.
      SizedBox(
        width: leftPaneWidth,
        child: Align(
          alignment: Alignment.bottomLeft,
          child: IgnorePointer(
            child: _surfaceCard(
              compact: compact,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    activeItem?.name ?? 'BATEDOR DO ECO',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: GameColors.ink,
                    ),
                  ),
                  Text(
                    activeItem == null
                        ? 'PRÉVIA 3D AO VIVO • GIRO 360°'
                        : '${kindLabel(activeItem.kind)} • ${rarityLabel(activeItem.rarity)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: GameColors.blue),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 12),
      // Right ~60% dedicated opaque Locker catalog.
      Expanded(
        child: _surfaceCard(
          compact: compact,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading(
                'ARSENAL & TRAJES',
                'PRÉVIA 3D EM TEMPO REAL • EQUIPAMENTO PERSISTENTE',
                compact: compact,
              ),
              // Full-label category pills — zero truncation ("Envelopamentos").
              SizedBox(
                height: compact ? 34 : 38,
                child: Row(children: [
                  for (var i = 0; i < CosmeticKind.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    Expanded(
                      flex: const [2, 3, 3, 4, 2][i],
                      child: Material(
                        color: _category == i
                            ? GameColors.yellow
                            : const Color(0xFFE7E2D0),
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => setState(() {
                            _category = i;
                            _preview = null;
                          }),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  kindLabel(CosmeticKind.values[i]),
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: GameColors.ink,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
              SizedBox(height: compact ? 6 : 8),
              Expanded(
                child: GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: safe.maxWidth >= 740 ? 2 : 1,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 8,
                    mainAxisExtent: compact ? 54 : 62,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, idx) {
                    final item = items[idx];
                    final equipped = _profile.isEquipped(item);
                    final owned = _profile.owns(item);
                    final selected = _preview == item;
                    final statusLabel = equipped
                        ? 'EQUIPADO'
                        : owned
                            ? 'DISPONÍVEL'
                            : item.creditPrice > 0
                                ? '${item.creditPrice} CR'
                                : 'BLOQUEADO • PASSE';
                    return Material(
                      color: selected
                          ? const Color(0xFFDCE7D4)
                          : const Color(0xFFF7F4E9),
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => setState(() => _preview = item),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                  color: _rarity(item.rarity), width: 4),
                            ),
                          ),
                          child: Row(children: [
                            Icon(_icon(item.kind),
                                color: _rarity(item.rarity), size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: GameColors.ink,
                                    ),
                                  ),
                                  Text(
                                    '${rarityLabel(item.rarity)} • $statusLabel',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: GameColors.blue,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              equipped
                                  ? Icons.verified_rounded
                                  : owned
                                      ? Icons.check_circle_outline
                                      : item.creditPrice > 0
                                          ? Icons.hexagon_outlined
                                          : Icons.lock_outline,
                              size: 18,
                              color: equipped
                                  ? GameColors.mint
                                  : GameColors.ink,
                            ),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (activeItem != null) ...[
                const SizedBox(height: 6),
                _buildLockerAction(activeItem),
              ],
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _buildLockerAction(CosmeticItem item) {
    if (_profile.isEquipped(item)) {
      return const GameButton(
        label: 'EQUIPADO',
        compact: true,
        onTap: null,
      );
    }
    if (_profile.owns(item)) {
      return GameButton(
        label: 'EQUIPAR',
        primary: true,
        compact: true,
        onTap: () {
          if (_profile.equip(item)) {
            _notice = '${item.name} equipado no lobby e na partida';
            _save();
          }
        },
      );
    }
    if (item.creditPrice > 0) {
      return GameButton(
        label: 'DESBLOQUEAR • ${item.creditPrice} CR',
        primary: true,
        compact: true,
        onTap: () {
          if (_profile.buyCosmetic(item)) {
            _profile.equip(item);
            _notice = '${item.name} desbloqueado e equipado!';
            _save();
          } else {
            setState(() => _notice =
                'Créditos insuficientes (${_profile.coins}/${item.creditPrice} CR).');
          }
        },
      );
    }
    return GameButton(
      label: 'VER NO PASSE',
      primary: true,
      compact: true,
      onTap: () => _go(AppPage.pass),
    );
  }

  Widget _buildPassPage(BoxConstraints safe, bool compact) {
    final activeReward =
        _rewardPreview ?? FieldReward.at(_profile.passLevel, false);
    final claimed = _profile.claimed.contains(activeReward.id);

    return _surfaceCard(
      compact: compact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'TEMPORADA ZERO • NÍVEL ${_profile.passLevel}/20',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: compact ? 16 : 20,
                        fontWeight: FontWeight.w800,
                        color: GameColors.ink,
                      ),
                    ),
                  ),
                  const Text(
                    'TRILHA GRÁTIS & ELITE • 250 XP POR NÍVEL',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: GameColors.blue),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: math.min(228.0, safe.maxWidth * 0.36),
              child: GameButton(
                label: _profile.elite ? 'ELITE ATIVO' : 'PASSE ELITE • 500 CR',
                primary: !_profile.elite,
                compact: compact,
                onTap: _profile.elite
                    ? null
                    : () {
                        setState(() => _notice = _profile.buyElite()
                            ? 'Passe Elite desbloqueado!'
                            : 'Jogue para ganhar CR. São necessários 500 CR.');
                        _save();
                      },
              ),
            ),
          ]),
          SizedBox(height: compact ? 6 : 10),
          Expanded(
            child: ListView.separated(
              key: const ValueKey('pass-track'),
              scrollDirection: Axis.horizontal,
              itemCount: 20,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final tier = i + 1;
                final isCurrent = tier == _profile.passLevel;
                final unlocked = tier <= _profile.passLevel;
                return Container(
                  width: 148,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? const Color(0xFFE7DFC3)
                        : const Color(0xFFF6F2E4),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: isCurrent
                          ? GameColors.yellow
                          : const Color(0x4451654D),
                      width: isCurrent ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'NÍVEL $tier',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: unlocked ? GameColors.ink : Colors.grey,
                                ),
                              ),
                            ),
                          ),
                          if (isCurrent) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: GameColors.yellow,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: const Text(
                                'ATUAL',
                                style: TextStyle(
                                  fontSize: 8,
                                  fontWeight: FontWeight.w800,
                                  color: GameColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      for (final elite in [false, true])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Material(
                              color: elite
                                  ? const Color(0xFFECDDAD)
                                  : const Color(0xFFE0E8DE),
                              borderRadius: BorderRadius.circular(5),
                              child: InkWell(
                                key: ValueKey(
                                    'reward-${elite ? 'elite' : 'free'}-$tier'),
                                borderRadius: BorderRadius.circular(5),
                                onTap: () => setState(() {
                                  _rewardPreview = FieldReward.at(tier, elite);
                                  _preview = _rewardPreview!.item;
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 4),
                                  child: Row(children: [
                                    Icon(
                                      elite
                                          ? Icons.workspace_premium
                                          : Icons.card_giftcard,
                                      size: 16,
                                      color: GameColors.ink,
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        '${elite ? 'ELITE' : 'GRÁTIS'}\n${FieldReward.at(tier, elite).label}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          height: 1.15,
                                          fontWeight: FontWeight.w700,
                                          color: GameColors.ink,
                                        ),
                                      ),
                                    ),
                                    if (_profile.claimed
                                        .contains(FieldReward.at(tier, elite).id))
                                      const Icon(Icons.check_circle,
                                          size: 14, color: GameColors.mint),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          SizedBox(height: compact ? 6 : 8),
          Container(
            padding: EdgeInsets.symmetric(
                horizontal: 12, vertical: compact ? 6 : 8),
            decoration: BoxDecoration(
              color: const Color(0xFFE7E2D0),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'NÍVEL ${activeReward.tier} (${activeReward.elite ? "ELITE" : "GRÁTIS"}) • ${activeReward.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: GameColors.ink,
                      ),
                    ),
                    Text(
                      activeReward.item == null
                          ? 'Créditos de temporada para desbloquear itens e o Passe Elite.'
                          : '${kindLabel(activeReward.item!.kind)} • ${rarityLabel(activeReward.item!.rarity)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 11, color: GameColors.blue),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 184,
                child: GameButton(
                  label: claimed
                      ? 'RESGATADO'
                      : activeReward.tier > _profile.passLevel
                          ? 'REQUER NÍVEL ${activeReward.tier}'
                          : activeReward.elite && !_profile.elite
                              ? 'REQUER ELITE'
                              : 'RESGATAR',
                  compact: true,
                  primary: !claimed &&
                      activeReward.tier <= _profile.passLevel &&
                      (!activeReward.elite || _profile.elite),
                  onTap: claimed ||
                          activeReward.tier > _profile.passLevel ||
                          (activeReward.elite && !_profile.elite)
                      ? null
                      : () {
                          _profile.claim(activeReward);
                          _notice = '${activeReward.label} resgatado!';
                          _save();
                        },
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _buildModesPage(BoxConstraints safe, bool compact) => _surfaceCard(
        compact: compact,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              'ESCOLHA SEU CAMPO',
              'TRÊS REGRAS DE EXPEDIÇÃO NA MESMA ILHA',
              compact: compact,
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Material(
                        color: _profile.mode.index == i
                            ? const Color(0xFFD5E2CD)
                            : const Color(0xFFF9F4E5),
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          key: ValueKey('mode-$i'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            _profile.mode = ArenaMode.values[i];
                            _save();
                            _go(AppPage.lobby);
                          },
                          child: Padding(
                            padding: EdgeInsets.all(compact ? 10 : 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Icon(
                                              const [
                                                Icons.terrain,
                                                Icons.cyclone,
                                                Icons.construction,
                                              ][i],
                                              size: compact ? 28 : 38,
                                              color: GameColors.mint,
                                            ),
                                            if (_profile.mode.index == i)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: GameColors.yellow,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'ATIVO',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w800,
                                                    color: GameColors.ink,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        SizedBox(height: compact ? 6 : 10),
                                        Text(
                                          _modes[i],
                                          style: TextStyle(
                                            fontSize: compact ? 14 : 17,
                                            fontWeight: FontWeight.w800,
                                            color: GameColors.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          const [
                                            '7 rivais em queda livre. Explore POIs, abra baús e sobreviva até o último círculo.',
                                            'Zona inicial compacta e fechamento em 1:40 para confrontos imediatos.',
                                            'Bots passivos, munição e materiais ilimitados para treinar mira e construção.',
                                          ][i],
                                          style: TextStyle(
                                            fontSize: compact ? 11 : 12,
                                            height: 1.3,
                                            color: GameColors.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  height: compact ? 30 : 34,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  decoration: BoxDecoration(
                                    color: _profile.mode.index == i
                                        ? GameColors.yellow
                                        : const Color(0xFFE7E2D0),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'SELECIONAR',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        letterSpacing: 0.8,
                                        color: GameColors.ink,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  Widget _buildCareerPage(BoxConstraints safe, bool compact) {
    final kpis = [
      ('${_profile.matches}', 'PARTIDAS'),
      ('${_profile.wins}', 'VITÓRIAS'),
      ('${_profile.totalKills}', 'ABATES'),
      ('${_profile.accuracy.toStringAsFixed(1)}%', 'PRECISÃO'),
      ('NÍV. ${_profile.level}', '${_profile.xp} XP TOTAL'),
    ];
    return _surfaceCard(
      compact: compact,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            'REGISTRO DE CARREIRA',
            'HISTÓRICO LOCAL VERIFICADO • ÚLTIMAS 30 EXPEDIÇÕES OFICIAIS',
            compact: compact,
          ),
          Row(children: [
            for (var i = 0; i < kpis.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Container(
                  padding: EdgeInsets.symmetric(
                      vertical: compact ? 5 : 8, horizontal: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE7E2D0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        kpis[i].$1,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: compact ? 15 : 18,
                          fontWeight: FontWeight.w800,
                          color: GameColors.ink,
                        ),
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        kpis[i].$2,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: GameColors.blue,
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ]),
          SizedBox(height: compact ? 6 : 10),
          Expanded(
            child: _profile.history.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.explore_outlined,
                              size: compact ? 26 : 36, color: GameColors.blue),
                          const SizedBox(height: 6),
                          const Text(
                            'Sua próxima expedição começa esta história.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                              color: GameColors.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Conclua partidas Solo ou Arena Rápida para registrar abates, vitórias, precisão e acumular XP/CR.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: GameColors.blue,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              GameButton(
                                label: 'TREINAR MIRA',
                                compact: true,
                                onTap: () {
                                  _profile.mode = ArenaMode.training;
                                  _save();
                                  _go(AppPage.lobby);
                                },
                              ),
                              GameButton(
                                label: 'INICIAR SOLO',
                                compact: true,
                                primary: true,
                                onTap: () {
                                  _profile.mode = ArenaMode.solo;
                                  _save();
                                  _startMatch();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: _profile.history.length,
                    separatorBuilder: (_, __) => const Divider(height: 8),
                    itemBuilder: (context, idx) {
                      final match = _profile.history[idx];
                      final won = match['victory'] == true;
                      return Row(children: [
                        Icon(
                          won ? Icons.emoji_events : Icons.flag_outlined,
                          color: won ? GameColors.yellow : GameColors.clay,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${match['date'].toString().split('T').first}  •  ${won ? 'VITÓRIA ROYALE' : 'EXPEDIÇÃO'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: GameColors.ink,
                            ),
                          ),
                        ),
                        Text(
                          '${match['kills']} ABATES  •  ${match['hits']}/${match['shots']} ACERTOS',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: GameColors.blue,
                          ),
                        ),
                      ]);
                    },
                  ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Precisão: projéteis acertados ÷ disparados. Partidas de treino não alteram estatísticas nem XP.',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: GameColors.blue),
          ),
        ],
      ),
    );
  }

  Widget _surfaceCard({required Widget child, bool compact = false}) =>
      Container(
        padding: EdgeInsets.all(compact ? 8 : 12),
        decoration: BoxDecoration(
          color: const Color(0xF6F3EFDF),
          border: Border.all(color: const Color(0x66849F91)),
          borderRadius: BorderRadius.circular(8),
          boxShadow: const [
            BoxShadow(
              color: Color(0x26000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: child,
      );

  Widget _heading(String title, String subtitle, {bool compact = false}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              maxLines: 1,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: compact ? 16 : 20,
                color: GameColors.ink,
              ),
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: GameColors.blue),
          ),
          SizedBox(height: compact ? 4 : 8),
        ],
      );

  Color _rarity(ItemRarity r) => const [
        Color(0xFF75857B),
        Color(0xFF428AA7),
        Color(0xFF9367BC),
        Color(0xFFD49B30),
      ][r.index];

  IconData _icon(CosmeticKind k) => const [
        Icons.checkroom,
        Icons.backpack,
        Icons.handyman,
        Icons.format_paint,
        Icons.accessibility_new,
      ][k.index];

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nav.removeListener(_onNavChanged);
    _nav.dispose();
    _profile.dispose();
    unawaited(_audio.dispose());
    super.dispose();
  }
}

class _TopTabButton extends StatelessWidget {
  const _TopTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: selected ? GameColors.yellow : const Color(0xE8162A38),
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: selected ? GameColors.ink : const Color(0xFFCEE0DA),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: selected ? GameColors.ink : Colors.white,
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
