import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/splash/startup_viewmodel.dart';
import 'package:proyecto_agro/features/splash/splash_view.dart';
import 'package:flutter/material.dart';

void main() {
  testWidgets('comparte el arranque y espera al perfil y al catálogo', (
    tester,
  ) async {
    final session = Completer<void>();
    final home = Completer<void>();
    var starts = 0;
    var homeStarts = 0;
    final vm = StartupViewModel(
      initialize: () async {
        starts++;
      },
      restoreSession: () => session.future,
      prepareHome: () {
        homeStarts++;
        return home.future;
      },
    );
    addTearDown(vm.dispose);
    final first = vm.start();
    final second = vm.start();
    expect(identical(first, second), isTrue);
    await tester.pump();
    expect(starts, 1);
    expect(homeStarts, 0);
    session.complete();
    await tester.pump();
    expect(homeStarts, 1);
    expect(vm.status, StartupStatus.loading);
    home.complete();
    await first;
    expect(vm.status, StartupStatus.ready);
  });
  testWidgets(
    'un catálogo lento no retiene el arranque ni cambia por una respuesta tardía',
    (tester) async {
      final home = Completer<void>();
      final vm = StartupViewModel(
        initialize: () async {},
        restoreSession: () async {},
        prepareHome: () => home.future,
      );
      addTearDown(vm.dispose);
      final pending = vm.start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 8));
      await pending;
      expect(vm.status, StartupStatus.ready);
      home.completeError(Exception('Tardía'));
      await tester.pump();
      expect(vm.status, StartupStatus.ready);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'perfil lento ofrece error y permite reintentar sin iniciar Inicio',
    (tester) async {
      var retry = false;
      var homeStarts = 0;
      final slow = Completer<void>();
      final vm = StartupViewModel(
        initialize: () async {},
        restoreSession: () => retry ? Future.value() : slow.future,
        prepareHome: () async {
          homeStarts++;
        },
      );
      addTearDown(vm.dispose);
      final pending = vm.start();
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      await pending;
      expect(vm.status, StartupStatus.error);
      expect(homeStarts, 0);
      retry = true;
      await vm.start();
      expect(vm.status, StartupStatus.ready);
      expect(homeStarts, 1);
      slow.complete();
    },
  );
  testWidgets('servicios fallidos se pueden recuperar y no abren sesión', (
    tester,
  ) async {
    var fail = true;
    var restored = false;
    final vm = StartupViewModel(
      initialize: () async {
        if (fail) throw Exception('Sin conexión');
      },
      restoreSession: () async {
        restored = true;
      },
      prepareHome: () async {},
    );
    addTearDown(vm.dispose);
    await vm.start();
    expect(vm.status, StartupStatus.error);
    expect(restored, isFalse);
    fail = false;
    await vm.start();
    expect(vm.status, StartupStatus.ready);
  });
  testWidgets('la carga usa el logo original y respeta movimiento reducido', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: SplashView(autoNavigate: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Logotipo de Agro+'), findsOneWidget);
    expect(find.text('Preparando tu espacio...'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(800, 600),
  ]) {
    testWidgets('la carga queda centrada en $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: SplashView(autoNavigate: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final group = tester.getRect(
        find.byKey(const ValueKey('startup-content')),
      );
      expect(group.center.dx, closeTo(size.width / 2, 1));
      expect(group.center.dy, closeTo(size.height / 2, 1));
      final title = tester.widget<Text>(find.text('Agro+'));
      expect(title.maxLines, 1);
      final bar = tester.getRect(find.byType(LinearProgressIndicator));
      expect(bar.width, 160);
      expect(bar.center.dx, closeTo(size.width / 2, 1));
      expect(tester.takeException(), isNull);
    });
  }
}
