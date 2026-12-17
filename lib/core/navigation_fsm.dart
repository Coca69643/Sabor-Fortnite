import 'package:flutter/foundation.dart';

import '../statechart/statechart.dart';
import 'profile/cosmetics.dart';
import 'profile/player_profile.dart';

/// Full-screen application destinations defined by Stage 1 of the mobile audit.
enum AppPage {
  lobby,
  pass,
  locker,
  modes,
  career,
  inMatch,
}

extension AppPageMeta on AppPage {
  String get title => switch (this) {
        AppPage.lobby => 'LOBBY',
        AppPage.pass => 'PASSE DE CAMPO',
        AppPage.locker => 'VESTIÁRIO',
        AppPage.modes => 'MODOS DE JOGO',
        AppPage.career => 'CARREIRA',
        AppPage.inMatch => 'EM PARTIDA',
      };

  /// The 3D scene runs only on Lobby, Vestiário (40% preview), and In-Match.
  /// Passe, Modos, and Carreira pause 3D rendering to save battery and heat.
  bool get renders3D =>
      this == AppPage.lobby ||
      this == AppPage.locker ||
      this == AppPage.inMatch;

  bool get isMenuSubpage =>
      this == AppPage.pass ||
      this == AppPage.locker ||
      this == AppPage.modes ||
      this == AppPage.career;
}

/// Active sub-stage inside [AppPage.inMatch].
enum MatchStage {
  loading,
  playing,
  paused,
  report,
}

/// Complete hierarchical state set of the application UI statechart.
enum AppUiState {
  app,
  menu,
  lobby,
  pass,
  locker,
  lockerHistory,
  lockerOutfits,
  lockerBackpacks,
  lockerExtractors,
  lockerWraps,
  lockerEmotes,
  modes,
  career,
  inMatch,
  matchLoading,
  matchPlaying,
  matchPaused,
  matchReport,
}

/// Events processed one at a time by the application UI statechart.
sealed class AppUiEvent {
  const AppUiEvent();
}

final class GoToPageEvent extends AppUiEvent {
  const GoToPageEvent(this.page);
  final AppPage page;
}

final class BackMenuEvent extends AppUiEvent {
  const BackMenuEvent();
}

final class StartMatchEvent extends AppUiEvent {
  const StartMatchEvent();
}

final class ExitMatchEvent extends AppUiEvent {
  const ExitMatchEvent();
}

final class SelectLockerCategoryEvent extends AppUiEvent {
  const SelectLockerCategoryEvent(this.categoryIndex);
  final int categoryIndex;
}

final class PreviewCosmeticEvent extends AppUiEvent {
  const PreviewCosmeticEvent(this.item);
  final CosmeticItem? item;
}

final class PreviewPassRewardEvent extends AppUiEvent {
  const PreviewPassRewardEvent(this.reward);
  final FieldReward reward;
}

final class ShowNoticeEvent extends AppUiEvent {
  const ShowNoticeEvent(this.message);
  final String message;
}

final class ClearTransientsEvent extends AppUiEvent {
  const ClearTransientsEvent();
}

final class MatchGpuReadyEvent extends AppUiEvent {
  const MatchGpuReadyEvent();
}

final class PauseMatchEvent extends AppUiEvent {
  const PauseMatchEvent();
}

final class ResumeMatchEvent extends AppUiEvent {
  const ResumeMatchEvent();
}

final class FinishMatchEvent extends AppUiEvent {
  const FinishMatchEvent({required this.victory, this.reward});
  final bool victory;
  final MatchReward? reward;
}

final class RestartMatchEvent extends AppUiEvent {
  const RestartMatchEvent();
}

/// Extended state data owned exclusively by the UI statechart.
final class AppUiContext {
  AppPage currentPage = AppPage.lobby;
  AppPage? previousPage;
  int pageTransitions = 0;

  int lockerCategory = 0;
  CosmeticItem? preview;
  FieldReward? rewardPreview;
  String notice = '';

  bool gpuReady = false;
  bool matchVictory = false;
  MatchReward? matchReward;

  bool get hasTransients =>
      preview != null || rewardPreview != null || notice.isNotEmpty;

  void clearTransients() {
    preview = null;
    rewardPreview = null;
    notice = '';
  }

  void applyPageTransition(AppPage next) {
    previousPage = currentPage;
    currentPage = next;
    pageTransitions++;
    clearTransients();
  }
}

TransitionDef<AppUiState, AppUiEvent, AppUiContext> _menuGoToTransition(
  AppPage destination,
  AppUiState targetState,
) =>
    TransitionDef.onType<GoToPageEvent, AppUiState, AppUiEvent, AppUiContext>(
      eventLabel: 'GoTo(${destination.name})',
      target: targetState,
      internal: true,
      guardLabel: 'page==${destination.name} && current!=${destination.name}',
      guard: (ctx, ev) =>
          ev.page == destination && ctx.currentPage != destination,
      actionLabel: 'setPage(${destination.name})',
      action: (ctx, _) => ctx.applyPageTransition(destination),
    );

TransitionDef<AppUiState, AppUiEvent, AppUiContext> _lockerCategoryTransition(
  int index,
  AppUiState targetState,
) =>
    TransitionDef.onType<SelectLockerCategoryEvent, AppUiState, AppUiEvent,
        AppUiContext>(
      eventLabel: 'SelectLockerCategory($index)',
      target: targetState,
      internal: true,
      guardLabel: 'category==$index',
      guard: (_, ev) => ev.categoryIndex == index,
      actionLabel: 'clearPreview',
      action: (ctx, _) => ctx.preview = null,
    );

/// Declarative single-file specification of all application screens, Locker
/// categories (with shallow history), transient previews/notices, and match
/// session stages (`loading`, `playing`, `paused`, `report`).
final StatechartDefinition<AppUiState, AppUiEvent, AppUiContext>
    appNavigationStatechartDefinition =
    StatechartDefinition<AppUiState, AppUiEvent, AppUiContext>(
  id: 'TimberfallAppUi',
  values: AppUiState.values,
  root: StateDef.compound(
    AppUiState.app,
    initial: AppUiState.menu,
    children: [
      StateDef.compound(
        AppUiState.menu,
        initial: AppUiState.lobby,
        transitions: [
          _menuGoToTransition(AppPage.lobby, AppUiState.lobby),
          _menuGoToTransition(AppPage.pass, AppUiState.pass),
          _menuGoToTransition(AppPage.locker, AppUiState.locker),
          _menuGoToTransition(AppPage.modes, AppUiState.modes),
          _menuGoToTransition(AppPage.career, AppUiState.career),
          TransitionDef.onType<BackMenuEvent, AppUiState, AppUiEvent,
              AppUiContext>(
            eventLabel: 'BackMenu',
            target: AppUiState.lobby,
            internal: true,
            guardLabel: 'current.isMenuSubpage',
            guard: (ctx, _) => ctx.currentPage.isMenuSubpage,
            actionLabel: 'setPage(lobby)',
            action: (ctx, _) => ctx.applyPageTransition(AppPage.lobby),
          ),
          TransitionDef.onType<ShowNoticeEvent, AppUiState, AppUiEvent,
              AppUiContext>(
            eventLabel: 'ShowNotice',
            actionLabel: 'setNotice',
            action: (ctx, ev) => ctx.notice = ev.message,
          ),
          TransitionDef.onType<ClearTransientsEvent, AppUiState, AppUiEvent,
              AppUiContext>(
            eventLabel: 'ClearTransients',
            guardLabel: 'hasTransients',
            guard: (ctx, _) => ctx.hasTransients,
            actionLabel: 'clearTransients',
            action: (ctx, _) => ctx.clearTransients(),
          ),
        ],
        children: [
          StateDef.atomic(
            AppUiState.lobby,
            entryLabel: 'page=lobby',
            onEntry: (ctx) => ctx.currentPage = AppPage.lobby,
            transitions: [
              TransitionDef.onType<StartMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'StartMatch',
                target: AppUiState.inMatch,
                actionLabel: 'setPage(inMatch)',
                action: (ctx, _) => ctx.applyPageTransition(AppPage.inMatch),
              ),
              TransitionDef.onType<GoToPageEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'GoTo(inMatch)',
                target: AppUiState.inMatch,
                guardLabel: 'page==inMatch',
                guard: (_, ev) => ev.page == AppPage.inMatch,
                actionLabel: 'setPage(inMatch)',
                action: (ctx, _) => ctx.applyPageTransition(AppPage.inMatch),
              ),
            ],
          ),
          StateDef.compound(
            AppUiState.locker,
            initial: AppUiState.lockerHistory,
            entryLabel: 'page=locker',
            onEntry: (ctx) => ctx.currentPage = AppPage.locker,
            transitions: [
              _lockerCategoryTransition(0, AppUiState.lockerOutfits),
              _lockerCategoryTransition(1, AppUiState.lockerBackpacks),
              _lockerCategoryTransition(2, AppUiState.lockerExtractors),
              _lockerCategoryTransition(3, AppUiState.lockerWraps),
              _lockerCategoryTransition(4, AppUiState.lockerEmotes),
              TransitionDef.onType<PreviewCosmeticEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'PreviewCosmetic',
                actionLabel: 'setPreview',
                action: (ctx, ev) => ctx.preview = ev.item,
              ),
            ],
            children: [
              const StateDef.history(
                AppUiState.lockerHistory,
                history: HistoryKind.shallow,
                defaultTarget: AppUiState.lockerOutfits,
              ),
              StateDef.atomic(
                AppUiState.lockerOutfits,
                entryLabel: 'category=0',
                onEntry: (ctx) => ctx.lockerCategory = 0,
              ),
              StateDef.atomic(
                AppUiState.lockerBackpacks,
                entryLabel: 'category=1',
                onEntry: (ctx) => ctx.lockerCategory = 1,
              ),
              StateDef.atomic(
                AppUiState.lockerExtractors,
                entryLabel: 'category=2',
                onEntry: (ctx) => ctx.lockerCategory = 2,
              ),
              StateDef.atomic(
                AppUiState.lockerWraps,
                entryLabel: 'category=3',
                onEntry: (ctx) => ctx.lockerCategory = 3,
              ),
              StateDef.atomic(
                AppUiState.lockerEmotes,
                entryLabel: 'category=4',
                onEntry: (ctx) => ctx.lockerCategory = 4,
              ),
            ],
          ),
          StateDef.atomic(
            AppUiState.pass,
            entryLabel: 'page=pass',
            onEntry: (ctx) => ctx.currentPage = AppPage.pass,
            transitions: [
              TransitionDef.onType<PreviewPassRewardEvent, AppUiState,
                  AppUiEvent, AppUiContext>(
                eventLabel: 'PreviewPassReward',
                actionLabel: 'setRewardPreview',
                action: (ctx, ev) {
                  ctx.rewardPreview = ev.reward;
                  ctx.preview = ev.reward.item;
                },
              ),
            ],
          ),
          StateDef.atomic(
            AppUiState.modes,
            entryLabel: 'page=modes',
            onEntry: (ctx) => ctx.currentPage = AppPage.modes,
          ),
          StateDef.atomic(
            AppUiState.career,
            entryLabel: 'page=career',
            onEntry: (ctx) => ctx.currentPage = AppPage.career,
          ),
        ],
      ),
      StateDef.compound(
        AppUiState.inMatch,
        initial: AppUiState.matchLoading,
        entryLabel: 'initMatchSession',
        onEntry: (ctx) {
          ctx.currentPage = AppPage.inMatch;
          ctx.gpuReady = false;
          ctx.matchVictory = false;
          ctx.matchReward = null;
        },
        transitions: [
          TransitionDef.onType<ExitMatchEvent, AppUiState, AppUiEvent,
              AppUiContext>(
            eventLabel: 'ExitMatch',
            target: AppUiState.lobby,
            actionLabel: 'setPage(lobby)',
            action: (ctx, _) => ctx.applyPageTransition(AppPage.lobby),
          ),
          TransitionDef.onType<GoToPageEvent, AppUiState, AppUiEvent,
              AppUiContext>(
            eventLabel: 'GoTo(lobby)',
            target: AppUiState.lobby,
            guardLabel: 'page==lobby',
            guard: (_, ev) => ev.page == AppPage.lobby,
            actionLabel: 'setPage(lobby)',
            action: (ctx, _) => ctx.applyPageTransition(AppPage.lobby),
          ),
        ],
        children: [
          StateDef.atomic(
            AppUiState.matchLoading,
            entryLabel: 'stage=loading',
            transitions: [
              TransitionDef.onType<MatchGpuReadyEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'MatchGpuReady',
                target: AppUiState.matchPlaying,
                actionLabel: 'gpuReady=true',
                action: (ctx, _) => ctx.gpuReady = true,
              ),
              TransitionDef.onType<PauseMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'PauseMatch',
                target: AppUiState.matchPaused,
              ),
              TransitionDef.onType<FinishMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'FinishMatch',
                target: AppUiState.matchReport,
                actionLabel: 'recordMatchResult',
                action: (ctx, ev) {
                  ctx.matchVictory = ev.victory;
                  ctx.matchReward = ev.reward;
                },
              ),
            ],
          ),
          StateDef.atomic(
            AppUiState.matchPlaying,
            entryLabel: 'stage=playing',
            transitions: [
              TransitionDef.onType<PauseMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'PauseMatch',
                target: AppUiState.matchPaused,
              ),
              TransitionDef.onType<FinishMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'FinishMatch',
                target: AppUiState.matchReport,
                actionLabel: 'recordMatchResult',
                action: (ctx, ev) {
                  ctx.matchVictory = ev.victory;
                  ctx.matchReward = ev.reward;
                },
              ),
            ],
          ),
          StateDef.atomic(
            AppUiState.matchPaused,
            entryLabel: 'stage=paused',
            transitions: [
              TransitionDef.onType<MatchGpuReadyEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'MatchGpuReadyWhilePaused',
                actionLabel: 'gpuReady=true',
                action: (ctx, _) => ctx.gpuReady = true,
              ),
              TransitionDef.onType<ResumeMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'ResumeMatch(playing)',
                target: AppUiState.matchPlaying,
                guardLabel: 'gpuReady',
                guard: (ctx, _) => ctx.gpuReady,
              ),
              TransitionDef.onType<ResumeMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'ResumeMatch(loading)',
                target: AppUiState.matchLoading,
                guardLabel: '!gpuReady',
                guard: (ctx, _) => !ctx.gpuReady,
              ),
              TransitionDef.onType<FinishMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'FinishMatch',
                target: AppUiState.matchReport,
                actionLabel: 'recordMatchResult',
                action: (ctx, ev) {
                  ctx.matchVictory = ev.victory;
                  ctx.matchReward = ev.reward;
                },
              ),
            ],
          ),
          StateDef.atomic(
            AppUiState.matchReport,
            entryLabel: 'stage=report',
            transitions: [
              TransitionDef.onType<RestartMatchEvent, AppUiState, AppUiEvent,
                  AppUiContext>(
                eventLabel: 'RestartMatch',
                target: AppUiState.matchLoading,
                actionLabel: 'resetMatchSession',
                action: (ctx, _) {
                  ctx.gpuReady = false;
                  ctx.matchVictory = false;
                  ctx.matchReward = null;
                },
              ),
            ],
          ),
        ],
      ),
    ],
  ),
);

/// Deterministic UI navigation & session controller backed by the single
/// pure-Dart [StatechartMachine]. Connects to Flutter widgets via [ChangeNotifier]
/// or [changes] stream without duplicating state outside the statechart.
class AppNavigationFsm extends ChangeNotifier {
  AppNavigationFsm({
    AppPage initial = AppPage.lobby,
    StatechartClock? clock,
  }) : machine = StatechartMachine<AppUiState, AppUiEvent, AppUiContext>(
          definition: appNavigationStatechartDefinition,
          context: AppUiContext(),
          clock: clock,
        ) {
    if (initial != AppPage.lobby) {
      machine.send(GoToPageEvent(initial));
      machine.context.previousPage = null;
      machine.context.pageTransitions = 0;
    }
    machine.addListener(notifyListeners);
  }

  final StatechartMachine<AppUiState, AppUiEvent, AppUiContext> machine;

  Stream<StatechartChange<AppUiState, AppUiEvent>> get changes =>
      machine.changes;

  AppPage get current => machine.context.currentPage;
  AppPage? get previous => machine.context.previousPage;
  int get transitions => machine.context.pageTransitions;

  bool get canGoBack => current.isMenuSubpage;
  bool get isOpaqueSubpage => current.isMenuSubpage;
  bool get rendersLobby3D =>
      current == AppPage.lobby || current == AppPage.locker;

  int get lockerCategory => machine.context.lockerCategory;
  CosmeticItem? get preview => machine.context.preview;
  FieldReward? get rewardPreview => machine.context.rewardPreview;
  String get notice => machine.context.notice;

  bool get isMatchGpuReady => machine.context.gpuReady;
  bool get matchVictory => machine.context.matchVictory;
  MatchReward? get matchReward => machine.context.matchReward;

  MatchStage? get matchStage {
    if (!machine.isIn(AppUiState.inMatch)) return null;
    if (machine.isIn(AppUiState.matchReport)) return MatchStage.report;
    if (machine.isIn(AppUiState.matchPaused)) return MatchStage.paused;
    if (machine.isIn(AppUiState.matchPlaying)) return MatchStage.playing;
    return MatchStage.loading;
  }

  bool canTransitionTo(AppPage next) => machine.canHandle(GoToPageEvent(next));

  bool goTo(AppPage next) => machine.send(GoToPageEvent(next));

  /// Selects a menu destination from UI tabs/buttons, clearing transient
  /// previews/notices even if [next] is already active.
  bool selectPage(AppPage next) {
    final moved = goTo(next);
    if (!moved) {
      machine.send(const ClearTransientsEvent());
    }
    return moved;
  }

  bool back() => machine.send(const BackMenuEvent());

  bool startMatch() => machine.send(const StartMatchEvent());

  bool exitMatch() => machine.send(const ExitMatchEvent());

  bool selectLockerCategory(int categoryIndex) =>
      machine.send(SelectLockerCategoryEvent(categoryIndex));

  bool previewCosmetic(CosmeticItem? item) =>
      machine.send(PreviewCosmeticEvent(item));

  bool previewPassReward(FieldReward reward) =>
      machine.send(PreviewPassRewardEvent(reward));

  bool showNotice(String message) => machine.send(ShowNoticeEvent(message));

  bool clearTransients() => machine.send(const ClearTransientsEvent());

  bool markMatchLoaded() => machine.send(const MatchGpuReadyEvent());

  bool pauseMatch() => machine.send(const PauseMatchEvent());

  bool resumeMatch() => machine.send(const ResumeMatchEvent());

  bool finishMatch({required bool victory, MatchReward? reward}) =>
      machine.send(FinishMatchEvent(victory: victory, reward: reward));

  bool restartMatch() => machine.send(const RestartMatchEvent());

  String formatDefinition() => machine.formatDefinition();

  String formatRecentTransitions() => machine.formatRecentTransitions();

  @override
  void dispose() {
    machine.removeListener(notifyListeners);
    machine.dispose();
    super.dispose();
  }
}
