import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:proyecto_agro/core/constants/app_routes.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/profile/data/models/profile_notification.dart';
import 'package:proyecto_agro/features/profile/data/repositories/profile_notifications_repository.dart';
import 'package:proyecto_agro/features/profile/presentation/viewmodels/profile_notifications_viewmodel.dart';
import 'package:proyecto_agro/features/profile/presentation/views/profile_notifications_view.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/profile_notifications_action.dart';

class _InboxRepository extends ProfileNotificationsRepository {
  _InboxRepository() : super(supabaseService: SupabaseService());

  final updates = <String, StreamController<List<ProfileNotification>>>{};
  final read = <String>[];
  Completer<void>? pendingRead;

  StreamController<List<ProfileNotification>> channel(String userId) =>
      updates.putIfAbsent(userId, () => StreamController.broadcast());

  @override
  Stream<List<ProfileNotification>> watchMine(String userId) =>
      channel(userId).stream;

  @override
  Future<void> markAsRead(String userId, String notificationId) async {
    read.add('$userId:$notificationId');
    await pendingRead?.future;
  }

  Future<void> close() async {
    for (final channel in updates.values) {
      await channel.close();
    }
  }
}

ProfileNotification _item(String id, {int? day, bool read = false}) =>
    ProfileNotification(
      id: id,
      title: id,
      message: 'Detalle de $id',
      isRead: read,
      createdAt: day == null ? null : DateTime.utc(2026, 12, day, 14),
    );

void main() {
  late _InboxRepository repository;
  late ProfileNotificationsViewModel inbox;
  setUp(() {
    repository = _InboxRepository();
    inbox = ProfileNotificationsViewModel(repository);
  });
  tearDown(() async {
    inbox.dispose();
    await repository.close();
  });

  testWidgets('una repetición de Realtime no duplica filas ni contador', (
    tester,
  ) async {
    inbox.setAccount('one');
    repository.channel('one').add([_item('mismo'), _item('mismo')]);
    await tester.pump();
    expect(inbox.notifications.length, 1);
    expect(inbox.unreadCount, 1);
  });

  testWidgets(
    'la propuesta histórica sigue visible si no existe bandeja privada',
    (tester) async {
      inbox.setAccount('one');
      repository.channel('one').add([
        const ProfileNotification(
          id: 'fase',
          title: 'Revisar cosecha',
          message: 'Confirma la cosecha',
          isRead: false,
          referenceType: 'propuesta_fase',
          referenceId: 'producto',
        ),
      ]);
      await tester.pump();
      expect(inbox.notifications.single.id, 'fase');
      expect(inbox.unreadCount, 1);
    },
  );

  test('marcar todas sincroniza el contador y conserva las leídas', () async {
    inbox.setAccount('one');
    repository.channel('one').add([
      _item('a'),
      _item('b'),
      _item('c', read: true),
    ]);
    await Future<void>.delayed(Duration.zero);
    await inbox.markAllAsRead();
    expect(inbox.unreadCount, 0);
    expect(inbox.notifications.length, 3);
    expect(repository.read, ['one:b', 'one:a']);
  });

  testWidgets('centro filtra pendientes y conserva el historial leído', (
    tester,
  ) async {
    inbox.setAccount('one');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: inbox,
        child: const MaterialApp(home: ProfileNotificationsView()),
      ),
    );
    repository.channel('one').add([
      _item('Pendiente'),
      _item('Historial', read: true),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Leídas'));
    await tester.pumpAndSettle();
    expect(find.text('Historial'), findsOneWidget);
    expect(find.text('Pendiente'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Pendientes · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Historial'), findsNothing);
    await tester.tap(find.text('Marcar todas como leídas'));
    await tester.pumpAndSettle();
    expect(inbox.unreadCount, 0);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Leídas'));
    await tester.pumpAndSettle();
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Historial'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la campana y la lista comparten las lecturas y el orden', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            appBar: PreferredSize(
              preferredSize: Size.fromHeight(56),
              child: ProfileNotificationsAction(),
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.profileNotifications,
          builder: (_, _) => const ProfileNotificationsView(),
        ),
      ],
    );
    addTearDown(router.dispose);
    inbox.setAccount('one');
    final old = _item('Aviso antiguo', day: 1, read: true);
    final recent = _item('Aviso reciente', day: 2);
    final latest = _item('Aviso nuevo', day: 3);
    final undated = _item('Pendiente anterior');

    await tester.pumpWidget(
      ChangeNotifierProvider<ProfileNotificationsViewModel>.value(
        value: inbox,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    repository.channel('one').add([recent, old, undated]);
    await tester.pumpAndSettle();
    expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    expect(find.text('2'), findsOneWidget);

    repository.channel('one').add([recent, old, undated, latest]);
    await tester.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);

    await tester.tap(find.byTooltip('Notificaciones'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Aviso nuevo')).dy,
      lessThan(tester.getTopLeft(find.text('Aviso reciente')).dy),
    );
    expect(find.text('Sin leer'), findsNWidgets(3));
    await tester.tap(find.text('Aviso nuevo'));
    await tester.pumpAndSettle();
    expect(repository.read, ['one:Aviso nuevo']);
    expect(find.text('Sin leer'), findsNWidgets(2));
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);

    repository.channel('one').add([recent, old, undated, latest]);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets(
    'una lectura pendiente de otra cuenta no cambia el contador actual',
    (tester) async {
      inbox.setAccount('one');
      repository.channel('one').add([_item('Uno')]);
      await tester.pump();
      repository.pendingRead = Completer();
      final marking = inbox.markAsRead('Uno');

      inbox.setAccount('two');
      expect(inbox.unreadCount, 0);
      repository.channel('one').add([_item('Anterior')]);
      repository.channel('two').add([_item('Dos')]);
      repository.pendingRead!.complete();
      await tester.pump();

      expect(await marking, isFalse);
      expect(inbox.unreadCount, 1);
      expect(inbox.notifications.single.id, 'Dos');
    },
  );

  testWidgets(
    'los avisos anteriores sin fecha muestran primero los pendientes',
    (tester) async {
      inbox.setAccount('one');
      repository.channel('one').add([
        _item('Primero leído', read: true),
        _item('Pendiente anterior'),
        _item('Último leído', read: true),
        _item('Pendiente nuevo'),
      ]);
      await tester.pump();

      expect(inbox.notifications.map((item) => item.id), [
        'Pendiente nuevo',
        'Pendiente anterior',
        'Último leído',
        'Primero leído',
      ]);
    },
  );
}
