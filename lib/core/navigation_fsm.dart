import 'package:flutter/foundation.dart';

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

/// Deterministic navigation state machine governing the 5 full-screen lobby
/// pages and active match lifecycle.
class AppNavigationFsm extends ChangeNotifier {
  AppNavigationFsm({AppPage initial = AppPage.lobby}) : _current = initial;

  AppPage _current;
  AppPage? _previous;
  int _transitions = 0;

  AppPage get current => _current;
  AppPage? get previous => _previous;
  int get transitions => _transitions;
  bool get canGoBack => _current.isMenuSubpage;
  bool get isOpaqueSubpage => _current.isMenuSubpage;
  bool get rendersLobby3D =>
      _current == AppPage.lobby || _current == AppPage.locker;

  bool canTransitionTo(AppPage next) {
    if (next == _current) return false;
    if (_current == AppPage.inMatch) {
      return next == AppPage.lobby;
    }
    if (next == AppPage.inMatch) {
      return _current == AppPage.lobby;
    }
    return true;
  }

  bool goTo(AppPage next) {
    if (!canTransitionTo(next)) return false;
    _previous = _current;
    _current = next;
    _transitions++;
    notifyListeners();
    return true;
  }

  bool back() {
    if (_current.isMenuSubpage) {
      return goTo(AppPage.lobby);
    }
    return false;
  }

  bool startMatch() => goTo(AppPage.inMatch);

  bool exitMatch() {
    if (_current != AppPage.inMatch) return false;
    return goTo(AppPage.lobby);
  }
}
