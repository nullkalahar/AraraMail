import 'package:araramail/main.dart';
import 'package:araramail/presentation/mail_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpApp(WidgetTester tester) async {
  await tester.pumpWidget(const ProviderScope(child: AraraMailApp(home: Scaffold(body: Text('CONTEÚDO')))));
  // Carrega as preferências e tenta a biometria (sem plugin no teste: falha).
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('com o bloqueio ativo, o conteúdo fica escondido até autenticar', (tester) async {
    SharedPreferences.setMockInitialValues({'appLock': true});
    await _pumpApp(tester);
    expect(find.text('Arara Mail está bloqueado'), findsOneWidget);
    expect(find.text('Desbloquear'), findsOneWidget);
    expect(find.text('CONTEÚDO'), findsNothing);
  });

  testWidgets('sem bloqueio, o app abre direto', (tester) async {
    SharedPreferences.setMockInitialValues({'appLock': false});
    await _pumpApp(tester);
    expect(find.text('Arara Mail está bloqueado'), findsNothing);
    expect(find.text('CONTEÚDO'), findsOneWidget);
  });

  testWidgets('desligar o bloqueio nas configurações libera o app', (tester) async {
    SharedPreferences.setMockInitialValues({'appLock': true});
    await _pumpApp(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    final settings = container.read(settingsProvider);
    await settings.update(settings.value.copyWith(appLock: false));
    await tester.pump();
    expect(find.text('CONTEÚDO'), findsOneWidget);
  });
}
