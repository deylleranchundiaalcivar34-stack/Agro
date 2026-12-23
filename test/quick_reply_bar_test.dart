import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/features/chat/data/repositories/quick_replies_service.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/quick_reply_bar.dart';

void main() {
  testWidgets('sin IA no consulta, inserta sin enviar y protege el borrador', (
    tester,
  ) async {
    final draft = TextEditingController();
    addTearDown(draft.dispose);
    var calls = 0, inserted = 0;
    final service = QuickRepliesService(
      account: () => 'owner',
      transport: (_) async {
        calls++;
        return {
          'suggestions': ['¿Qué cantidad buscas?'],
        };
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              QuickReplyBar(
                owner: 'owner',
                role: 'producer',
                chatId: 'room',
                contextId: 'm1',
                draft: draft,
                service: service,
                onInserted: () => inserted++,
              ),
              TextField(controller: draft),
            ],
          ),
        ),
      ),
    );
    expect(calls, 0);
    final expandedHeight = tester.getSize(find.byType(QuickReplyBar)).height;
    await tester.tap(find.byTooltip('Ocultar respuestas rápidas'));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué cantidad necesitas?'), findsNothing);
    expect(
      tester.getSize(find.byType(QuickReplyBar)).height,
      lessThan(expandedHeight),
    );
    expect(calls, 0);
    await tester.tap(find.byTooltip('Mostrar respuestas rápidas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('¿Qué cantidad necesitas?'));
    await tester.pump();
    expect(draft.text, '¿Qué cantidad necesitas?');
    expect(inserted, 1);
    expect(calls, 0);
    draft.text = 'Mi borrador';
    await tester.tap(find.text('¿Qué cantidad necesitas?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conservar'));
    await tester.pumpAndSettle();
    expect(draft.text, 'Mi borrador');
    expect(inserted, 1);
    await tester.tap(find.text('¿Qué cantidad necesitas?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reemplazar'));
    await tester.pumpAndSettle();
    expect(draft.text, '¿Qué cantidad necesitas?');
    expect(inserted, 2);
    await tester.tap(find.byIcon(Icons.auto_awesome_outlined));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('¿Qué cantidad buscas?'), findsOneWidget);
    expect(inserted, 2); // Generar nunca inserta ni envía.
  });

  testWidgets(
    'fallos de red o cuota conservan chips en pantalla pequeña y oscura',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final draft = TextEditingController(text: 'Borrador');
      addTearDown(draft.dispose);
      final service = QuickRepliesService(
        account: () => 'owner',
        transport: (_) async => throw StateError('429'),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: QuickReplyBar(
              owner: 'owner',
              role: 'buyer',
              chatId: 'room',
              contextId: 'm1',
              draft: draft,
              service: service,
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.auto_awesome_outlined));
      await tester.pumpAndSettle();
      expect(find.text('¿Sigue disponible?'), findsOneWidget);
      expect(find.textContaining('IA no disponible'), findsOneWidget);
      expect(draft.text, 'Borrador');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'solo envía referencias, rechaza cambio de cuenta y roles ajenos',
    () async {
      var owner = 'owner';
      Map<String, dynamic>? sent;
      final service = QuickRepliesService(
        account: () => owner,
        transport: (body) async {
          sent = body;
          return {
            'suggestions': ['¿Podrías aclarar la cantidad?'],
          };
        },
      );
      await service.suggest(owner: 'owner', role: 'buyer', chatId: 'room');
      expect(sent!.keys.toSet(), {'operation', 'role', 'chatId'});
      owner = 'other';
      expect(
        service.suggest(owner: 'owner', role: 'buyer', chatId: 'room'),
        throwsStateError,
      );
      expect(
        service.suggest(owner: 'other', role: 'admin', chatId: 'room'),
        throwsStateError,
      );
    },
  );
}
