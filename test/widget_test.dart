import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/core/app.dart';

void main() {
  testWidgets('landscape menu starts match, pauses, resumes and exits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SaborRoyaleApp());
    expect(find.text('JOGAR'), findsOneWidget);
    await tester.tap(find.text('JOGAR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('ATIRAR'), findsOneWidget);
    await tester.tap(find.byTooltip('Pausar'));
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsOneWidget);
    await tester.tap(find.text('CONTINUAR'));
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsNothing);
    await tester.tap(find.byTooltip('Pausar'));
    await tester.pump();
    await tester.tap(find.text('Sair da partida'));
    await tester.pump();
    expect(find.text('JOGAR'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('sensitivity settings can be opened', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SaborRoyaleApp());
    await tester.tap(find.byTooltip('Configurações de sensibilidade'));
    await tester.pumpAndSettle();
    expect(find.text('Sensibilidade da mira'), findsOneWidget);
    await tester.tap(find.text('PRONTO'));
    await tester.pumpAndSettle();
    expect(find.text('JOGAR'), findsOneWidget);
  });
}
