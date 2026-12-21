part of 'chat_repository.dart';

const _unifiedMessageSelect =
    '${ChatRepository._messageSelect},id_conversacion';
const _conversationSelect =
    'id_conversacion,usuario_menor,usuario_mayor,creada_en,habilitada_en,'
    'conversaciones_chats_historicos(id_chat)';

// Consulta páginas ordenadas para conservar historiales mayores al límite de PostgREST.
Future<List<Map<String, dynamic>>> _chatPages(
  Future<List<Map<String, dynamic>>> Function(int, int) query,
) async {
  const size = 250;
  final result = <Map<String, dynamic>>[];
  for (var offset = 0; ; offset += size) {
    final rows = await query(offset, offset + size - 1);
    result.addAll(rows);
    if (rows.length < size) return result;
  }
}

extension UnifiedChatQueries on ChatRepository {
  List<String> _historicalIds(Map<String, dynamic> row) => [
    for (final history in row['conversaciones_chats_historicos'] as List)
      history['id_chat'] as String,
  ];

  DateTime? _parseTime(Object? value) =>
      DateTime.tryParse(value?.toString() ?? '');

  ChatConversation _unifiedConversation(
    Map<String, dynamic> row, {
    List<ChatMessage> messages = const [],
    List<ContactRequest> requests = const [],
    Map<String, DateTime> reads = const {},
  }) {
    final latest = messages.lastOrNull;
    ContactRequest? recentRequest;
    DateTime? event;
    for (final request in requests) {
      final time = request.respondedAt ?? request.createdAt;
      if (time != null && (event == null || time.isAfter(event))) {
        recentRequest = request;
        event = time;
      }
    }
    final showRequest =
        event != null && (latest == null || !latest.sentAt.isAfter(event));
    return ChatConversation(
      id: row['id_conversacion'] as String,
      productId: '',
      productName: '',
      interestedUserId: '',
      startedAt: _parseTime(row['creada_en']),
      unified: UnifiedChat(
        firstUser: row['usuario_menor'] as String,
        secondUser: row['usuario_mayor'] as String,
        historicalIds: _historicalIds(row),
        canWrite: row['habilitada_en'] != null,
        unread: messages.where((message) {
          final read = reads[message.chatId];
          return message.senderId != currentUserId &&
              (read == null || message.sentAt.isAfter(read));
        }).length,
        pending: requests
            .where((request) => request.canRespond(currentUserId))
            .length,
        hasCommercialRequests: requests.any((request) => request.isCommercial),
        hasOrganicRequests: requests.any((request) => request.isOrganic),
        hasUnknownContextRequests: requests.any(
          (request) => request.isUnknownContext,
        ),
      ),
      lastMessagePreview: showRequest && recentRequest != null
          ? '${recentRequest.isOrganic ? 'Consulta orgánica' : 'Consulta'} '
                '${recentRequest.status} · ${recentRequest.productName}'
          : latest?.content,
      lastMessageAt: showRequest ? event : latest?.sentAt,
      lastMessageSenderId: showRequest ? null : latest?.senderId,
      lastMessageContentType: showRequest ? null : latest?.contentType,
    );
  }

  Future<Map<String, PublicContactProfile>> _unifiedProfiles(
    Iterable<ChatConversation> chats,
  ) async {
    final ids = chats
        .map((c) => c.otherParticipantIdFor(currentUserId))
        .where((id) => id.isNotEmpty)
        .toSet();
    return _contactProfiles.getMany(ids);
  }

  ChatConversation _enrichUnified(
    ChatConversation chat,
    Map<String, PublicContactProfile> profiles,
  ) {
    final id = chat.otherParticipantIdFor(currentUserId);
    final enriched = chat.withParticipant(
      participantId: id,
      profile: profiles[id],
    );
    _rememberConversation(enriched);
    return enriched;
  }

  Future<List<ChatConversation>> _listUnified() async {
    final account = currentUserId;
    final rows = await _chatPages(
      (start, end) => _service.client
          .from('conversaciones_privadas')
          .select(_conversationSelect)
          .order('id_conversacion')
          .range(start, end),
    );
    final chats = await Future.wait(
      rows.map((row) async {
        final chat = _unifiedConversation(row);
        final requests = await _contactRequests.unifiedRequests(
          conversationId: chat.id,
        );
        final messages = await _unifiedMessages(chat, sign: false);
        final reads = await _unifiedReads(chat, currentUserId);
        return _unifiedConversation(
          row,
          messages: unifyMessages(messages, requests),
          requests: requests,
          reads: reads,
        );
      }),
    );
    final profiles = await _unifiedProfiles(chats);
    if (_service.currentUser?.id != account) {
      throw const ChatFailure('La sesión cambió.');
    }
    final result = chats.map((chat) => _enrichUnified(chat, profiles)).toList();
    final oldest = DateTime.fromMillisecondsSinceEpoch(0);
    result.sort(
      (a, b) => (b.lastMessageAt ?? b.startedAt ?? oldest).compareTo(
        a.lastMessageAt ?? a.startedAt ?? oldest,
      ),
    );
    return result;
  }

  Future<ChatConversation?> _getUnified(String id) async {
    final account = currentUserId;
    var row = await _service.client
        .from('conversaciones_privadas')
        .select(_conversationSelect)
        .eq('id_conversacion', id)
        .maybeSingle();
    if (row == null) {
      final link = await _service.client
          .from('conversaciones_chats_historicos')
          .select('id_conversacion')
          .eq('id_chat', id)
          .maybeSingle();
      if (link != null) {
        row = await _service.client
            .from('conversaciones_privadas')
            .select(_conversationSelect)
            .eq('id_conversacion', link['id_conversacion'] as String)
            .maybeSingle();
      }
    }
    if (row == null) return null;
    final chat = _unifiedConversation(row);
    final profiles = await _unifiedProfiles([chat]);
    if (_service.currentUser?.id != account) {
      throw const ChatFailure('La sesión cambió.');
    }
    return _enrichUnified(chat, profiles);
  }

  ContactRequestsRepository get _contactRequests =>
      ContactRequestsRepository(supabaseService: _service);

  Future<List<ChatMessage>> _unifiedMessages(
    ChatConversation chat, {
    required bool sign,
  }) async {
    final groups = await Future.wait([
      _chatPages(
        (start, end) => _service.client
            .from('mensajes')
            .select(_unifiedMessageSelect)
            .eq('id_conversacion', chat.id)
            .order('fecha_hora_envio')
            .order('id_mensaje')
            .range(start, end),
      ),
      for (final id in chat.unified!.historicalIds)
        _chatPages(
          (start, end) => _service.client
              .from('mensajes')
              .select(_unifiedMessageSelect)
              .eq('id_chat', id)
              .order('fecha_hora_envio')
              .order('id_mensaje')
              .range(start, end),
        ),
    ]);
    final rows = groups.expand((rows) => rows).toList();
    if (!sign) return rows.map((row) => ChatMessage.fromMap(row)).toList();
    final cached = {
      for (final message in cachedMessages(chat.id))
        if (message.attachmentUrl != null) message.id: message.attachmentUrl,
    };
    return Future.wait(
      rows.map((row) async {
        final url = cached[row['id_mensaje']];
        return url == null
            ? (await _decodeMessages([row])).single
            : ChatMessage.fromMap(row, attachmentUrl: url);
      }),
    );
  }

  Future<Map<String, DateTime>> _unifiedReads(
    ChatConversation chat,
    String user,
  ) async {
    final ids = chat.unified!.historicalIds;
    final canonical = await _service.client
        .from('chat04_lecturas')
        .select('leido_hasta')
        .eq('id_conversacion', chat.id)
        .eq('id_usuario', user)
        .maybeSingle();
    final legacy = ids.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _service.client
              .from('chats_lecturas')
              .select('id_chat,leido_hasta')
              .inFilter('id_chat', ids)
              .eq('id_usuario', user);
    return {
      if (canonical != null) chat.id: _parseTime(canonical['leido_hasta'])!,
      for (final row in legacy)
        row['id_chat'] as String: _parseTime(row['leido_hasta'])!,
    };
  }

  /// Usa eventos como invalidaciones y conserva el servidor como fuente de verdad.
  Stream<void> watchUnifiedChanges() =>
      ChatRealtime.changes(_service, currentUserId);

  Stream<UnifiedChatSnapshot> watchUnified(
    ChatConversation chat, {
    Stream<void>? changes,
  }) {
    final account = currentUserId;
    return liveChatSnapshots(changes ?? watchUnifiedChanges(), () async {
      final requests = await _contactRequests.unifiedRequests(
        conversationId: chat.id,
        includePhotos: true,
      );
      final raw = await _unifiedMessages(chat, sign: true);
      final reads = await _unifiedReads(
        chat,
        chat.otherParticipantIdFor(account),
      );
      final row = await _service.client
          .from('conversaciones_privadas')
          .select('habilitada_en')
          .eq('id_conversacion', chat.id)
          .single();
      if (_service.currentUser?.id != account) {
        throw const ChatFailure('La sesión cambió.');
      }
      final messages = unifyMessages(raw, requests);
      _rememberMessages(chat.id, messages);
      return UnifiedChatSnapshot(
        messages: messages,
        requests: requests,
        participantReads: reads,
        canWrite: row['habilitada_en'] != null,
      );
    });
  }

  Future<void> markUnifiedRead(String id, DateTime through) async {
    await _service.client.rpc(
      'chat04_marcar_lectura',
      params: {
        'p_hilo': id,
        'p_leido_hasta': through.toUtc().toIso8601String(),
      },
    );
  }
}
