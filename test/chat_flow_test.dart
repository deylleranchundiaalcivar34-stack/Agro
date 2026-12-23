import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:proyecto_agro/features/profile/data/models/public_contact_profile.dart';
import 'package:proyecto_agro/features/profile/presentation/widgets/public_profile_avatar.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/chat_conversation.dart';
import 'package:proyecto_agro/features/chat/data/models/chat_message.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/views/chat_list_view.dart';
import 'package:proyecto_agro/features/chat/presentation/views/chat_room_view.dart';

class _FakeChats extends ChatRepository {
  _FakeChats() : super(supabaseService: _FakeSupabaseService());
  final updates = StreamController<List<ChatMessage>>.broadcast();
  bool failSend = false;
  int readWrites = 0;
  @override
  Future<void> markRead(String chatId, DateTime readThrough) async {
    readWrites++;
  }

  @override
  String get currentUserId => 'buyer-1';
  @override
  Future<List<ChatConversation>> listMine() async => [];
  @override
  Future<ChatConversation?> get(String chatId) async => const ChatConversation(
    id: 'chat-1',
    productId: 'product-1',
    buyerId: 'buyer-1',
    productName: 'Tomate',
    producerId: 'producer-1',
  );
  @override
  Future<Map<String, PublicContactProfile>> loadParticipantProfiles(
    ChatConversation chat,
  ) async => const {};
  @override
  Stream<List<ChatMessage>> watchMessages(String chatId) => updates.stream;
  @override
  Future<ChatMessage> send(String chatId, String content) async {
    if (failSend) throw const ChatFailure('No se pudo enviar');
    return ChatMessage(
      id: 'm2',
      chatId: chatId,
      senderId: 'buyer-1',
      content: content,
      sentAt: DateTime(2026, 11, 7),
    );
  }
}

class _FakeSupabaseService extends SupabaseService {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();
}

void main() {
  testWidgets(
    'chat compacto oscuro respeta teclado y agrupa solo mensajes cercanos',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final repository = _FakeChats();
      addTearDown(repository.updates.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: ChatRoomView(
            roomId: 'chat-1',
            repository: repository,
            standalone: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      repository.updates.add([
        ChatMessage(
          id: 'm1',
          chatId: 'chat-1',
          senderId: 'producer-1',
          content: 'Hola, ¿qué cantidad buscas?',
          sentAt: DateTime(2026, 11, 7, 14),
        ),
        ChatMessage(
          id: 'm2',
          chatId: 'chat-1',
          senderId: 'producer-1',
          content: 'Podemos conversar por aquí.',
          sentAt: DateTime(2026, 11, 7, 14, 1),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('Hola, ¿qué cantidad buscas?'), findsOneWidget);
      expect(
        find.byType(PublicProfileAvatar),
        findsNWidgets(2),
      ); // Encabezado y grupo recibido.
      expect(find.byTooltip('Información del contacto'), findsOneWidget);
      final send = find.byTooltip('Enviar mensaje');
      expect(tester.getRect(send).bottom, lessThanOrEqualTo(500));
      await tester.enterText(find.byType(TextField), 'Mi borrador');
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      expect(find.text('Mi borrador'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  // La conversación sigue disponible para consulta sin componer ni marcar como leído.
  testWidgets('el chat de consulta no envía escrituras', (tester) async {
    final repository = _FakeChats();
    addTearDown(repository.updates.close);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatRoomView(
          roomId: 'chat-1',
          repository: repository,
          readOnly: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    repository.updates.add([
      ChatMessage(
        id: 'm1',
        chatId: 'chat-1',
        senderId: 'producer-1',
        content: 'Disponible para consulta',
        sentAt: DateTime(2026, 11, 7),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Disponible para consulta'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Adjuntar imagen'), findsNothing);
    expect(repository.readWrites, 0);
  });

  testWidgets('empty chat list is honest and actionable', (tester) async {
    final repository = _FakeChats();
    addTearDown(repository.updates.close);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatListView(
          repository: repository,
          changes: Stream<void>.value(null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Aun no tienes conversaciones'), findsOneWidget);
  });

  testWidgets('new messages appear and a failed send keeps the draft', (
    tester,
  ) async {
    final repository = _FakeChats()..failSend = true;
    addTearDown(repository.updates.close);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatRoomView(roomId: 'chat-1', repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(repository.updates.hasListener, isTrue);
    repository.updates.add([
      ChatMessage(
        id: 'm1',
        chatId: 'chat-1',
        senderId: 'producer-1',
        content: 'Buenos dias',
        sentAt: DateTime(2026, 11, 7),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Buenos dias'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Me interesa el tomate');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    expect(find.text('Me interesa el tomate'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(repository.updates.hasListener, isFalse);
  });
}
