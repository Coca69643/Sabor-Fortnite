import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sabor_royale/core/app.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/ui/lobby_character.dart';

void landscape(WidgetTester tester, {Size size = const Size(844, 390)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('lobby starts match, pauses, resumes and exits', (tester) async {
    landscape(tester);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    expect(find.text('TIMBERFALL'), findsOneWidget);
    await tester.tap(find.text('PRONTO!'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.my_location), findsOneWidget);
    for (final label in ['MOVER', 'PULAR', 'CORRER', 'RECARREGAR']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.textContaining('COMMON'), findsNothing);
    expect(find.textContaining('MAD 100'), findsNothing);
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsOneWidget);
    expect(find.textContaining('WASD'), findsNothing);
    expect(find.byType(Slider), findsNWidgets(2));
    await tester.ensureVisible(find.text('CONTINUAR'));
    await tester.tap(find.text('CONTINUAR'));
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsNothing);
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    await tester.ensureVisible(find.text('SAIR DA PARTIDA'));
    await tester.tap(find.text('SAIR DA PARTIDA'));
    await tester.pump();
    expect(find.text('PRONTO!'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'compact landscape keeps storm text, ready and pause sliders visible',
      (tester) async {
    landscape(tester, size: const Size(640, 320));
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    final storm = find.textContaining('A tempestade fecha em 3:40.');
    expect(storm, findsOneWidget);
    final textRect = tester.getRect(storm),
        ready = tester.getRect(find.text('PRONTO!'));
    expect(textRect.bottom, lessThan(ready.top));
    expect(textRect.right, lessThanOrEqualTo(640));
    expect(find.textContaining('ANDROID'), findsNothing);
    expect(find.textContaining('OFFLINE'), findsNothing);
    await tester.tap(find.text('PRONTO!'));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    for (final slider in find.byType(Slider).evaluate()) {
      final rect = tester.getRect(find.byWidget(slider.widget));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(320));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('settings include camera, ADS, quality and inversion',
      (tester) async {
    landscape(tester);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    await tester.tap(find.text('CONFIGURAÇÕES'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('AJUSTES DE CAMPO'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));
    await tester.ensureVisible(find.text('INVERTER Y: NÃO'));
    await tester.tap(find.text('INVERTER Y: NÃO'));
    await tester.pump();
    expect(find.text('INVERTER Y: SIM'), findsOneWidget);
    await tester.ensureVisible(find.text('SALVAR E VOLTAR'));
    await tester.tap(find.text('SALVAR E VOLTAR'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('PRONTO!'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('shop purchase unlocks a skin selectable in locker',
      (tester) async {
    landscape(tester, size: const Size(780, 360));
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    await tester.tap(find.text('PASSE / LOJA'));
    await tester.pump();
    await tester.tap(find.text('RESGATAR • 150 CR').first);
    await tester.pump();
    expect(find.text('DESBLOQUEADO'), findsOneWidget);
    await tester.tap(find.text('VESTIÁRIO').first);
    await tester.pump();
    await tester.tap(find.text('SERRANO'));
    await tester.pump();
    final preview = tester.widget<LobbyCharacter>(find.byType(LobbyCharacter));
    expect(preview.appearance.skin, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  test('profile validates purchases and rewards progression', () {
    final p = PlayerProfile();
    expect(p.unlock(2), isTrue);
    expect(p.coins, 50);
    expect(p.unlock(2), isFalse);
    expect(p.unlock(3), isFalse);
    p.reward(eliminations: 3, victory: true);
    expect(p.xp, 265);
    expect(p.level, 2);
    expect(p.coins, 215);
    p.dispose();
  });
}
