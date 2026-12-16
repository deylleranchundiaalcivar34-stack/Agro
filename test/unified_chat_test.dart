import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proyecto_agro/core/network/supabase_service.dart';
import 'package:proyecto_agro/features/chat/data/models/contact_request.dart';
import 'package:proyecto_agro/features/chat/data/models/unified_chat.dart';
import 'package:proyecto_agro/features/chat/data/repositories/chat_repository.dart';
import 'package:proyecto_agro/features/chat/data/repositories/contact_requests_repository.dart';
import 'package:proyecto_agro/features/chat/presentation/widgets/conversation_request_card.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Account extends SupabaseService {
  _Account(this.client, this.id);
  @override
  final SupabaseClient client;
  final String id;
  @override
  User? get currentUser => User.fromJson({
    'id': id,
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-12-01T00:00:00Z',
  });
}

const _pair = {
  'id_conversacion': 'pareja',
  'usuario_menor': 'ana',
  'usuario_mayor': 'beto',
  'creada_en': '2026-12-01T12:00:00Z',
  'habilitada_en': '2026-12-01T13:00:00Z',
  'conversaciones_chats_historicos': [
    {'id_chat': 'hilo-a'},
    {'id_chat': 'hilo-b'},
  ],
};

const _cards = [
  {
    'id_solicitud': 'mango',
    'id_conversacion': 'pareja',
    'id_producto': 'p1',
    'id_comprador': 'ana',
    'id_destinatario': 'beto',
    'producto_nombre_contacto': 'Mango',
    'unidad_contacto': 'unidad',
    'cantidad_solicitada': 2,
    'mensaje_inicial': 'Consulta por mango',
    'estado_solicitud': 'aceptada',
    'id_chat_historico': 'hilo-a',
    'created_at': '2026-12-01T12:00:00Z',
    'responded_at': '2026-12-01T13:00:00Z',
  },
  {
    'id_solicitud': 'tomate',
    'id_conversacion': 'pareja',
    'id_producto': 'p2',
    'id_comprador': 'beto',
    'id_destinatario': 'ana',
    'producto_nombre_contacto': 'Tomate',
    'unidad_contacto': 'kg',
    'cantidad_solicitada': 3,
    'mensaje_inicial': 'Consulta por tomate',
    'estado_solicitud': 'pendiente',
    'created_at': '2026-12-01T14:00:00Z',
  },
];

Map<String, Object?> _message(
  String id,
  String scope,
  String time,
  String content, {
  bool canonical = false,
  String? attachment,
  String sender = 'beto',
}) => {
  'id_mensaje': id,
  (canonical ? 'id_conversacion' : 'id_chat'): scope,
  'id_remitente': sender,
  'contenido': content,
  'fecha_hora_envio': time,
  'tipo_contenido': attachment == null ? 'texto' : 'imagen',
  'adjunto_ruta': attachment,
};

void main() {
  test(
    'la lectura por producto solo busca consultas activas de la cuenta',
    () async {
      final client = SupabaseClient(
        'https://example.test',
        'test-key',
        httpClient: MockClient((request) async {
          final table = unifiedChatEnabled
              ? 'chat03_tarjetas_solicitud'
              : 'solicitudes_contacto';
          expect(request.url.path, endsWith('/$table'));
          final query = request.url.queryParameters;
          expect(query['id_comprador'], 'eq.ana');
          expect(query['id_producto'], 'eq.p1');
          expect(query['estado_solicitud'], 'in.("pendiente","aceptada")');
          expect(
            query['order'],
            matches(r'^estado_solicitud\.desc[^,]*,created_at\.desc'),
          );
          expect(query['limit'], '1');
          final row = {..._cards.first};
          if (!unifiedChatEnabled) {
            row.remove('id_conversacion');
            row['id_chat'] = 'hilo-a';
          }
          return http.Response(
            jsonEncode([row]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      addTearDown(client.dispose);
      final repository = ContactRequestsRepository(
        supabaseService: _Account(client, 'ana'),
      );
      final request = await repository.readProductContact(
        account: 'ana',
        productId: 'p1',
      );
      expect(request?.isAccepted, isTrue);
      expect(request?.productId, 'p1');
      expect(request?.chatId, unifiedChatEnabled ? 'pareja' : 'hilo-a');
      await expectLater(
        repository.readProductContact(account: 'beto', productId: 'p1'),
        throwsStateError,
      );
    },
  );

  test('el envío conserva un UUID por solicitud y abre la misma conversación para dos productos', () async {
    final sent = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake-key',
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/rpc/chat03_enviar_solicitud')) {
          sent.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('"pareja"', 200, request: request);
        }
        expect(path, '/rest/v1/chat03_tarjetas_solicitud');
        final id = request.url.queryParameters['id_solicitud'];
        final row = _cards.singleWhere(
          (row) => id == 'eq.${row['id_solicitud']}',
        );
        return http.Response(jsonEncode(row), 200, request: request);
      }),
    );
    addTearDown(client.dispose);
    final repository = ContactRequestsRepository(
      supabaseService: _Account(client, 'ana'),
    );
    Future<ContactRequest> send(String id, String product) =>
        repository.createUnified(
          requestId: id,
          productId: product,
          quantity: 2,
          initialMessage: ' Consulta ',
        );
    final first = await send('mango', 'p1');
    final second = await send('tomate', 'p2');
    final replay = await send('mango', 'p1');
    expect(
      [first.chatId, second.chatId, replay.chatId],
      ['pareja', 'pareja', 'pareja'],
    );
    expect([first.id, second.id, replay.id], ['mango', 'tomate', 'mango']);
    expect(sent.first, sent.last);
    expect(sent[1]['p_producto'], 'p2');
    expect(sent.first['p_mensaje'], 'Consulta');
  });

  testWidgets(
    'cada tarjeta muestra su estado y solo ofrece acciones autorizadas',
    (tester) async {
      final requests = _cards.map(ContactRequest.fromMap).toList();
      expect(requests[1].canRespond('ana'), isTrue);
      expect(requests[1].canRespond('beto'), isFalse);
      expect(requests[1].canRespond('tercero'), isFalse);
      expect(requests[0].canRespond('beto'), isFalse);
      bool? decision;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final request in requests)
                  ConversationRequestCard(
                    request: request,
                    onRespond: request.canRespond('ana')
                        ? (value) => decision = value
                        : null,
                  ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('Tomate'), findsOneWidget);
      expect(find.text('2 unidad'), findsOneWidget);
      expect(find.text('3 kg'), findsOneWidget);
      expect(find.text('Aceptada'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('Aceptar'), findsOneWidget);
      await tester.tap(find.text('Rechazar'));
      expect(decision, isFalse);
    },
  );

  // Las respuestas HTTP representan datos autorizados ya devueltos por Supabase.
  test('la lista y el enlace histórico resuelven la misma pareja, lecturas e historial', () async {
    final paths = <String>[];
    const attachment = 'hilo-b/beto/foto.webp';
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake-key',
      httpClient: MockClient((request) async {
        final path = request.url.path;
        final query = request.url.queryParameters;
        paths.add(path);
        final Object payload;
        if (path.endsWith('/conversaciones_privadas')) {
          payload = query['select'] == 'habilitada_en'
              ? {'habilitada_en': _pair['habilitada_en']}
              : query['id_conversacion'] == 'eq.hilo-b'
              ? []
              : [_pair];
        } else if (path.endsWith('/conversaciones_chats_historicos')) {
          payload = [
            {'id_conversacion': 'pareja'},
          ];
        } else if (path.endsWith('/chat03_tarjetas_solicitud')) {
          payload = _cards;
        } else if (path.endsWith('/mensajes')) {
          payload = switch (query['id_chat']) {
            'eq.hilo-a' => [
              _message(
                'copia',
                'hilo-a',
                '2026-12-01T13:00:00Z',
                'Consulta por mango',
                sender: 'ana',
              ),
              _message(
                'texto',
                'hilo-a',
                '2026-12-01T13:10:00Z',
                'Sigue disponible',
              ),
            ],
            'eq.hilo-b' => [
              _message(
                'foto',
                'hilo-b',
                '2026-12-01T13:20:00Z',
                'Foto',
                attachment: attachment,
              ),
            ],
            _ => [
              _message(
                'nuevo',
                'pareja',
                '2026-12-01T15:00:00Z',
                'Mensaje reciente',
                canonical: true,
              ),
            ],
          };
        } else if (path.endsWith('/chats_lecturas')) {
          payload = [
            {'id_chat': 'hilo-a', 'leido_hasta': '2026-12-01T13:10:00Z'},
          ];
        } else if (path.endsWith('/chat04_lecturas')) {
          payload = [];
        } else if (path.endsWith('/perfiles_contacto_publicos')) {
          payload = [
            {
              'id_usuario': 'beto',
              'nombre_publico': 'Beto',
              'avatar_url': 'https://example.com/beto.png',
            },
          ];
        } else if (path.endsWith('/productos')) {
          payload = [];
        } else if (path.endsWith(attachment)) {
          payload = {
            'signedURL': '/object/sign/chat-attachments/$attachment?token=demo',
          };
        } else {
          throw StateError('Ruta inesperada: $path');
        }
        return http.Response(jsonEncode(payload), 200, request: request);
      }),
    );
    addTearDown(client.dispose);
    final repository = ChatRepository(supabaseService: _Account(client, 'ana'));
    final list = await repository.listMine();
    final chat = list.single;
    expect(chat.id, 'pareja');
    expect(chat.participantName, 'Beto');
    expect(chat.participantAvatarUrl, 'https://example.com/beto.png');
    expect(chat.otherParticipantIdFor('beto'), 'ana');
    expect(chat.lastMessagePreview, 'Mensaje reciente');
    expect(chat.unified?.pending, 1);
    expect(chat.unified?.unread, 2);
    expect((await repository.get('hilo-b'))?.id, chat.id);
    final changes = StreamController<void>();
    addTearDown(changes.close);
    final snapshot = await repository
        .watchUnified(chat, changes: changes.stream)
        .first;
    expect(snapshot.messages.map((m) => m.id), ['texto', 'foto', 'nuevo']);
    expect(snapshot.messages[1].attachmentPath, attachment);
    expect(snapshot.messages[1].attachmentUrl, contains('token=demo'));
    expect(paths.any((path) => path.endsWith(attachment)), isTrue);
    expect(snapshot.requests.map((r) => r.status), ['aceptada', 'pendiente']);
    expect(
      latestIncomingByThread(snapshot.messages, 'ana').keys,
      unorderedEquals(['hilo-a', 'hilo-b', 'pareja']),
    );
    expect(paths.where((path) => path.contains('inventario')), isEmpty);
  }, skip: !unifiedChatEnabled);

  test('una denegación canónica conserva el error y no intenta escribir por la vía legada', () async {
    final paths = <String>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'fake-key',
      httpClient: MockClient((request) async {
        paths.add(request.url.path);
        expect(jsonDecode(request.body), {
          'p_solicitud': 'tomate',
          'p_aceptar': false,
        });
        return http.Response(
          '{"code":"42501","message":"Sin acceso"}',
          403,
          request: request,
        );
      }),
    );
    addTearDown(client.dispose);
    final repository = ContactRequestsRepository(
      supabaseService: _Account(client, 'tercero'),
    );
    await expectLater(
      repository.respond(requestId: 'tomate', accept: false),
      throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
    );
    expect(paths, ['/rest/v1/rpc/chat03_responder_solicitud']);
  }, skip: !unifiedChatEnabled);
}
