import '../../../../core/widgets/agro_feedback.dart';
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';

import '../../../../core/behavior/device_features.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/permission_notice.dart';
import '../../../../core/network/module_controls.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../main/presentation/views/main_navigation_view.dart';
import '../../../products/data/models/direct_purchase.dart';
import '../../../products/data/models/organic_offer.dart';
import '../../../products/data/models/product_quantity.dart';
import '../../../profile/data/models/public_contact_profile.dart';
import '../../../profile/presentation/widgets/public_profile_avatar.dart';
import '../../data/models/chat_conversation.dart';
import '../../data/models/chat_message.dart';
import '../../data/models/consultation_context.dart';
import '../../data/models/contact_request.dart';
import '../../data/models/unified_chat.dart';
import '../../data/repositories/chat_repository.dart';
import '../../data/repositories/canonical_purchases_repository.dart';
import '../../data/repositories/contact_requests_repository.dart';
import '../../data/repositories/chat_typing_service.dart';
import '../../utils/chat_timestamp_formatter.dart';
import '../widgets/chat_contact_dialog.dart';
import '../widgets/conversation_request_card.dart';
import '../widgets/quick_reply_bar.dart';
import '../widgets/canonical_purchase_card.dart';
import '../widgets/organic_delivery_section.dart';
import '../widgets/unified_negotiation_details.dart';

/// Presenta los mensajes de una conversacion.
class ChatRoomView extends StatefulWidget {
  const ChatRoomView({
    super.key,
    required this.roomId,
    this.requestId,
    this.purchaseId,
    this.negotiationId,
    this.repository,
    this.requestsRepository,
    this.unifiedChanges,
    this.readOnly = false,
    this.standalone = false,
  });
  final String roomId;
  final String? requestId;
  final String? purchaseId;
  final String? negotiationId;
  final ChatRepository? repository;
  final ContactRequestsRepository? requestsRepository;
  final Stream<void>? unifiedChanges;
  final bool readOnly;
  final bool standalone;

  @override
  State<ChatRoomView> createState() => _ChatRoomViewState();
}

/// Gestiona la lectura, envio y actualizacion de mensajes.
class _ChatRoomViewState extends State<ChatRoomView>
    with WidgetsBindingObserver {
  late final ChatRepository _repository =
      widget.repository ?? ChatRepository(supabaseService: SupabaseService());
  final _draft = TextEditingController();
  final _draftFocus = FocusNode();
  final _scroll = ScrollController();
  final _imagePicker = ImagePicker();
  StreamSubscription<List<ChatMessage>>? _subscription;
  StreamSubscription<DateTime?>? _readSubscription;
  ChatTypingService? _typingService;
  ChatRoomHeaderController? _headerController;
  Timer? _typingDebounce;
  Timer? _remoteTypingExpiry;
  ChatConversation? _chat;
  Map<String, PublicContactProfile> _profiles = const {};
  List<ChatMessage> _messages = const [];
  // Los marcadores antiguos siguen perteneciendo a su hilo de origen.
  List<ContactRequest> _requests = const [];
  List<CanonicalPurchase> _purchases = const [];
  StreamSubscription<List<CanonicalPurchase>>? _purchaseEvents;
  late final _purchaseRepository = CanonicalPurchasesRepository(
    _repository.supabaseService,
  );
  final _respondingPurchases = <String>{};
  bool _purchasesFailed = false;
  Map<String, DateTime> _unifiedReads = const {};
  final _markedThreads = <String, DateTime>{};
  final _responding = <String>{};
  final _organicContexts = <String, ConsultationContext>{};
  final _organicContextLoading = <String>{};
  final _organicContextErrors = <String, String>{};
  final _organicContextRevision = ValueNotifier<int>(0);
  String? _shownNotice;
  bool _unifiedWritable = false;
  bool get _canWrite =>
      !widget.readOnly &&
      _chat != null &&
      (_chat!.unified == null || _unifiedWritable);
  late final _requestRepository =
      widget.requestsRepository ??
      ContactRequestsRepository(supabaseService: SupabaseService());
  bool _loading = true;
  bool _sending = false;
  bool _sendingImage = false;
  bool _remoteTyping = false;
  bool _isAppResumed = true;
  int _unreadNewMessages = 0;
  DateTime? _participantReadAt;
  DateTime? _lastMarkedReadAt;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _draftFocus.addListener(_onFocusChanged);
    _scroll.addListener(_onScrollChanged);
    _start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _headerController = ChatRoomHeaderScope.maybeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _publishHeader();
    });
  }

  @override
  void didUpdateWidget(covariant ChatRoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      _shownNotice = null;
      _draft.clear();
      _draftFocus.unfocus();
      _start();
    } else if (oldWidget.requestId != widget.requestId ||
        oldWidget.purchaseId != widget.purchaseId ||
        oldWidget.negotiationId != widget.negotiationId) {
      _shownNotice = null;
      _focusRequestNotice();
      _focusPurchaseNotice();
    }
  }

  Future<void> _start() async {
    final generation = ++_generation;
    await _purchaseEvents?.cancel();
    _purchaseEvents = null;
    await _subscription?.cancel();
    _subscription = null;
    await _readSubscription?.cancel();
    _readSubscription = null;
    await _typingService?.dispose();
    _typingService = null;
    _typingDebounce?.cancel();
    _remoteTypingExpiry?.cancel();

    try {
      final cachedChat = _repository.cachedConversation(widget.roomId);
      final cachedMessages = unifiedChatEnabled
          ? const <ChatMessage>[]
          : _orderedMessages(_repository.cachedMessages(widget.roomId));
      if (mounted) {
        setState(() {
          _chat = cachedChat;
          _profiles = const {};
          _messages = cachedMessages;
          _requests = const [];
          _purchases = const [];
          _respondingPurchases.clear();
          _purchasesFailed = false;
          _unifiedReads = const {};
          _markedThreads.clear();
          _responding.clear();
          _organicContexts.clear();
          _organicContextLoading.clear();
          _organicContextErrors.clear();
          _organicContextRevision.value++;
          _unifiedWritable = false;
          _loading = cachedMessages.isEmpty;
          _remoteTyping = false;
          _participantReadAt = null;
          _lastMarkedReadAt = null;
          _unreadNewMessages = 0;
          _error = null;
        });
        _publishHeader();
      }

      final chat = await _repository.get(widget.roomId);
      if (!mounted || generation != _generation) return;
      if (chat == null) {
        setState(() {
          _chat = null;
          _messages = const [];
          _error = 'No tienes acceso a esta conversacion.';
          _loading = false;
        });
        _publishHeader();
        return;
      }

      final profiles = await _repository.loadParticipantProfiles(chat);
      if (!mounted || generation != _generation) return;
      setState(() {
        _chat = chat;
        _unifiedWritable = chat.unified?.canWrite ?? false;
        _profiles = profiles;
        _error = null;
      });
      _publishHeader();

      final otherParticipantId = chat.participantId;
      if (chat.unified == null &&
          otherParticipantId != null &&
          otherParticipantId.isNotEmpty) {
        _readSubscription = _repository
            .watchReadAt(chat.id, otherParticipantId)
            .listen((readAt) {
              if (!mounted || generation != _generation) return;
              setState(() => _participantReadAt = readAt);
            }, onError: (Object _) {});
      }

      if (comp01Enabled && chat.unified != null) {
        _purchaseEvents = _purchaseRepository
            .watch(
              _repository.currentUserId,
              chat.id,
              changes: widget.unifiedChanges,
            )
            .listen(
              (purchases) {
                if (!mounted || generation != _generation) return;
                setState(() {
                  _purchases = purchases;
                  _purchasesFailed = false;
                });
                _focusPurchaseNotice();
              },
              onError: (Object _) {
                if (mounted && generation == _generation) {
                  setState(() => _purchasesFailed = true);
                }
              },
            );
      }
      final stream = chat.unified == null
          ? _repository.watchMessages(chat.id)
          : _repository.watchUnified(chat, changes: widget.unifiedChanges).map((
              snapshot,
            ) {
              if (mounted && generation == _generation) {
                final connect = !_unifiedWritable && snapshot.canWrite;
                _requests = snapshot.requests;
                _unifiedReads = snapshot.participantReads;
                _unifiedWritable = snapshot.canWrite;
                _syncOrganicContexts(
                  snapshot.requests,
                  generation,
                  force: true,
                );
                if (connect && !widget.readOnly) _connectTyping(generation);
              }
              return snapshot.messages;
            });
      _subscription = stream.listen(
        (incomingMessages) {
          if (!mounted || generation != _generation) return;
          final messages = _orderedMessages(incomingMessages);
          final wasNearLatest = _isNearLatest;
          final oldIds = _messages.map((message) => message.id).toSet();
          final newIncoming = messages
              .where(
                (message) =>
                    !oldIds.contains(message.id) &&
                    message.senderId != _repository.currentUserId,
              )
              .length;
          setState(() {
            _messages = messages;
            _loading = false;
            _error = null;
            if (wasNearLatest) {
              _unreadNewMessages = 0;
            } else {
              _unreadNewMessages += newIncoming;
            }
          });
          _focusRequestNotice();
          if (wasNearLatest) {
            _scrollToLatest(animate: false);
            _markLatestIncomingRead();
          }
        },
        onError: (Object _) {
          if (!mounted || generation != _generation) return;
          setState(() {
            _loading = false;
            _error = 'No se pudieron actualizar los mensajes.';
          });
        },
      );
      // La consulta administrativa no emite eventos de escritura ni de lectura.
      if (_canWrite) _connectTyping(generation);
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'No se pudo actualizar esta conversacion.';
          _loading = false;
        });
      }
    }
  }

  void _connectTyping(int generation) {
    final chat = _chat;
    if (chat == null ||
        _typingService != null ||
        widget.unifiedChanges != null) {
      return;
    }
    final service = ChatTypingService(
      supabaseService: _repository.supabaseService,
    );
    _typingService = service;
    service.connect(
      chatId: chat.id,
      unified: chat.unified != null,
      onRemoteTyping: (isTyping) {
        if (!mounted || generation != _generation) return;
        _remoteTypingExpiry?.cancel();
        setState(() => _remoteTyping = isTyping);
        _publishHeader();
        if (isTyping) {
          _remoteTypingExpiry = Timer(const Duration(seconds: 5), () {
            if (!mounted || generation != _generation) return;
            setState(() => _remoteTyping = false);
            _publishHeader();
          });
        }
      },
    );
  }

  void _onDraftChanged(String value) {
    _typingDebounce?.cancel();
    if (value.trim().isEmpty) {
      _typingService?.setLocalTyping(false);
      return;
    }
    _typingDebounce = Timer(const Duration(milliseconds: 320), () {
      _typingService?.setLocalTyping(true);
    });
  }

  void _onFocusChanged() {
    if (!_draftFocus.hasFocus) {
      _typingDebounce?.cancel();
      _typingService?.setLocalTyping(false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isAppResumed = state == AppLifecycleState.resumed;
    if (state != AppLifecycleState.resumed) {
      _typingDebounce?.cancel();
      _typingService?.setLocalTyping(false);
    } else if (_isNearLatest) {
      _markLatestIncomingRead();
    }
  }

  Future<void> _send() async {
    if (!_canWrite || _sending || _draft.text.trim().isEmpty) return;
    final generation = _generation;
    _typingDebounce?.cancel();
    _typingService?.setLocalTyping(false);
    final text = _draft.text;
    setState(() => _sending = true);
    try {
      final persisted = await _repository.send(_chat!.id, text);
      if (!mounted || generation != _generation) return;
      _draft.clear();
      setState(() {
        if (!_messages.any((message) => message.id == persisted.id)) {
          _messages = [..._messages, persisted]
            ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
        }
      });
      _scrollToLatest();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo enviar. El mensaje sigue en el borrador.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _nameFor(String userId) {
    if (userId == _repository.currentUserId) {
      final own = _profiles[userId];
      return own?.displayName ?? 'Tu';
    }
    return _profiles[userId]?.displayName ??
        _chat?.participantName ??
        'Usuario de Agro+';
  }

  String? _avatarFor(String userId) {
    if (userId == _chat?.participantId) {
      return _profiles[userId]?.avatarUrl ?? _chat?.participantAvatarUrl;
    }
    return _profiles[userId]?.avatarUrl;
  }

  String _initialFor(String userId) {
    final name = _nameFor(userId).trim();
    return name.isEmpty ? 'A' : name[0].toUpperCase();
  }

  Future<void> _attachImage() async {
    if (!_canWrite || _sendingImage || _chat == null) return;
    if (!DeviceFeatures.instance.isEnabled(DeviceFeature.photos)) {
      showPermissionNotice(context, addPhotoPermissionMessage);
      return;
    }
    final generation = _generation;
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (image == null ||
          !mounted ||
          generation != _generation ||
          !_canWrite) {
        return;
      }
      setState(() => _sendingImage = true);
      _typingService?.setLocalTyping(false);
      final persisted = await _repository.sendImage(_chat!.id, image);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!_messages.any((message) => message.id == persisted.id)) {
          _messages = [..._messages, persisted]
            ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
        }
      });
      _scrollToLatest();
    } catch (error) {
      if (mounted) {
        final message = error is ChatFailure
            ? error.message
            : 'No se pudo adjuntar la imagen. Intenta de nuevo.';
        ScaffoldMessenger.of(context)
            .showAgroSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _sendingImage = false);
    }
  }

  void _publishHeader() {
    final chat = _chat;
    final controller = _headerController;
    if (controller == null) return;
    if (chat == null) {
      controller.clear();
      return;
    }
    final participantId = chat.participantId ?? '';
    final participant = _profiles[participantId];
    final name =
        participant?.displayName ?? chat.participantName ?? 'Usuario de Agro+';
    controller.show(
      ChatRoomHeaderData(
        name: name,
        initial: name.trim().isEmpty ? 'A' : name.trim()[0].toUpperCase(),
        avatarUrl: participant?.avatarUrl ?? chat.participantAvatarUrl,
        subtitle: _remoteTyping
            ? 'Está escribiendo…'
            : chat.unified != null
            ? 'Conversación privada'
            : chat.productName,
        onOpenContact: _showContactDetails,
      ),
    );
  }

  Future<void> _showContactDetails() async {
    final chat = _chat;
    if (chat == null) return;
    final participantId = chat.participantId ?? '';
    final profile = _profiles[participantId];
    final name =
        profile?.displayName ?? chat.participantName ?? 'Usuario de Agro+';
    final phone = profile?.whatsappVisible == true
        ? profile?.whatsappPhone
        : chat.participantWhatsAppPhone;
    // El nombre y el botón de información comparten el mismo diálogo.
    await showDialog<void>(
      context: context,
      useSafeArea: true,
      barrierDismissible: true,
      builder: (_) => ChatContactDialog(
        name: name,
        avatarUrl: profile?.avatarUrl ?? chat.participantAvatarUrl,
        subtitle: chat.unified == null
            ? 'Conversación por ${chat.productName}'
            : null,
        phone: phone,
        onOpenWhatsApp: phone == null ? null : () => _openWhatsApp(phone),
      ),
    );
  }

  Future<void> _openWhatsApp(String phone) async {
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final uri = Uri.https('wa.me', '/$digits');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(content: Text('No se pudo abrir WhatsApp.')),
      );
    }
  }

  bool get _isNearLatest =>
      !_scroll.hasClients || _scroll.position.pixels <= 72;

  void _onScrollChanged() {
    if (!_isNearLatest) return;
    if (_unreadNewMessages > 0 && mounted) {
      setState(() => _unreadNewMessages = 0);
    }
    _markLatestIncomingRead();
  }

  void _markLatestIncomingRead() {
    if (widget.readOnly || !_isAppResumed || !_isNearLatest || _chat == null) {
      return;
    }
    final currentUserId = _repository.currentUserId;
    if (_chat!.unified != null) {
      for (final entry in latestIncomingByThread(
        _messages,
        currentUserId,
      ).entries) {
        final last = _markedThreads[entry.key];
        if (last != null && !entry.value.isAfter(last)) continue;
        _markedThreads[entry.key] = entry.value;
        final generation = _generation;
        unawaited(
          _repository.markUnifiedRead(entry.key, entry.value).catchError((_) {
            if (generation == _generation &&
                _markedThreads[entry.key] == entry.value) {
              _markedThreads.remove(entry.key);
            }
          }),
        );
      }
      return;
    }
    ChatMessage? latestIncoming;
    for (final message in _messages.reversed) {
      if (message.senderId != currentUserId) {
        latestIncoming = message;
        break;
      }
    }
    if (latestIncoming == null ||
        (_lastMarkedReadAt != null &&
            !latestIncoming.sentAt.isAfter(_lastMarkedReadAt!))) {
      return;
    }
    final readThrough = latestIncoming.sentAt;
    final chatId = _chat!.id;
    _lastMarkedReadAt = readThrough;
    unawaited(
      _repository.markRead(chatId, readThrough).catchError((_) {
        if (mounted && _lastMarkedReadAt == readThrough) {
          _lastMarkedReadAt = null;
        }
      }),
    );
  }

  void _scrollToLatest({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        if (!animate) {
          _scroll.jumpTo(0);
          return;
        }
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftFocus.removeListener(_onFocusChanged);
    _scroll.removeListener(_onScrollChanged);
    _typingDebounce?.cancel();
    _remoteTypingExpiry?.cancel();
    final activeChatId = _chat?.id;
    if (activeChatId != null) {
      _headerController?.clear();
    }
    _subscription?.cancel();
    unawaited(_purchaseEvents?.cancel());
    _readSubscription?.cancel();
    unawaited(_typingService?.dispose() ?? Future<void>.value());
    _draft.dispose();
    _draftFocus.dispose();
    _organicContextRevision.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _syncOrganicContexts(
    List<ContactRequest> requests,
    int generation, {
    bool force = false,
  }) {
    if (!_requestRepository.isOrganicEnabled) return;
    for (final request in requests) {
      if (!request.isOrganic) continue;
      if (!force &&
          (_organicContexts.containsKey(request.id) ||
              _organicContextErrors.containsKey(request.id))) {
        continue;
      }
      unawaited(_loadOrganicContext(request.id, generation, force: force));
    }
  }

  Future<void> _loadOrganicContext(
    String requestId,
    int generation, {
    bool force = false,
  }) async {
    if (!_requestRepository.isOrganicEnabled) return;
    if (!force && _organicContexts.containsKey(requestId)) return;
    if (!_organicContextLoading.add(requestId)) return;
    _organicContextErrors.remove(requestId);
    _organicContextRevision.value++;
    if (mounted) setState(() {});
    try {
      final ctx = await _requestRepository.readOrganicContext(requestId);
      if (!mounted || generation != _generation) return;
      if (ctx != null) {
        _organicContexts[requestId] = ctx;
      }
      _organicContextErrors.remove(requestId);
    } on OrganicOfferException catch (error) {
      if (!mounted || generation != _generation) return;
      _organicContextErrors[requestId] = error.message;
    } catch (_) {
      if (!mounted || generation != _generation) return;
      _organicContextErrors[requestId] =
          'No se pudo verificar la disponibilidad orgánica.';
    } finally {
      _organicContextLoading.remove(requestId);
      if (mounted && generation == _generation) {
        _organicContextRevision.value++;
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    // Fuera del shell, el chat ofrece su propio regreso y acceso al contacto.
    appBar: widget.standalone
        ? AgroPageAppBar(
            title: 'Conversación',
            titleContent: Row(
              children: [
                PublicProfileAvatar(
                  radius: 17,
                  initial: _chat?.participantId == null
                      ? 'A'
                      : _initialFor(_chat!.participantId!),
                  imageUrl: _chat?.participantAvatarUrl,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _chat?.participantName ?? 'Conversación',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(color: Colors.white),
                      ),
                      Text(
                        _remoteTyping
                            ? 'Está escribiendo…'
                            : 'Conversación privada',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              if (_chat != null)
                IconButton(
                  tooltip: 'Información del contacto',
                  onPressed: _showContactDetails,
                  icon: const Icon(Icons.info_outline),
                ),
            ],
          )
        : null,
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(child: _buildMessages()),
                if (_unreadNewMessages > 0)
                  Positioned(
                    right: 16,
                    bottom: 14,
                    child: FilledButton.tonalIcon(
                      onPressed: _scrollToLatest,
                      icon: const Icon(Icons.south_rounded),
                      label: Text(
                        _unreadNewMessages == 1
                            ? '1 mensaje nuevo'
                            : '$_unreadNewMessages mensajes nuevos',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_error != null && (_messages.isNotEmpty || _requests.isNotEmpty))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off_outlined,
                    size: 18,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: _start,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          if (_canWrite &&
              [
                'producer',
                'buyer',
              ].contains(context.watch<AuthViewModel?>()?.profile?.role))
            QuickReplyBar(
              key: ValueKey('quick:${_repository.currentUserId}:${_chat!.id}'),
              owner: _repository.currentUserId,
              role: context.read<AuthViewModel>().profile!.role,
              chatId: _chat!.id,
              contextId:
                  '${_messages.where((m) => m.senderId != _repository.currentUserId).lastOrNull?.id}:${_purchases.firstOrNull?.deal.currentProposalId}:${_purchases.firstOrNull?.deal.status}',
              requestId: _requests
                  .where((r) => r.status == 'aceptada')
                  .lastOrNull
                  ?.id,
              draft: _draft,
              onInserted: () {
                _onDraftChanged(_draft.text);
                _draftFocus.requestFocus();
              },
            ),
          if (widget.readOnly)
            const SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text(adminCommercialWriteNotice),
              ),
            )
          else
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 8, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: !_canWrite || _sendingImage || _sending
                          ? null
                          : _attachImage,
                      tooltip: 'Adjuntar imagen',
                      icon: _sendingImage
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            )
                          : const Icon(Icons.add_photo_alternate_outlined),
                      color: AppColors.primary,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _draft,
                        focusNode: _draftFocus,
                        enabled: _canWrite && !_sendingImage,
                        maxLength: 2000,
                        minLines: 1,
                        maxLines: 4,
                        onChanged: _onDraftChanged,
                        decoration: InputDecoration(
                          hintText: _chat?.unified != null && !_unifiedWritable
                              ? 'Disponible al aceptar una consulta'
                              : 'Escribe un mensaje',
                          counterText: '',
                          filled: true,
                          fillColor: Theme.of(context)
                              .colorScheme
                              .surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: !_canWrite || _sending || _sendingImage
                          ? null
                          : _send,
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.surface,
                      ),
                      icon: _sending || _sendingImage
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.surface,
                              ),
                            )
                          : const Icon(Icons.send_rounded),
                      tooltip: 'Enviar mensaje',
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildMessages() {
    if (_error != null && _messages.isEmpty && _requests.isEmpty && !_loading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 56),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _start, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    }
    if (_loading && _messages.isEmpty) return const _ChatRoomSkeleton();
    if (_messages.isEmpty &&
        _requests.isEmpty &&
        _purchases.isEmpty &&
        !_purchasesFailed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.forum_outlined,
                size: 56,
                color: AppColors.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'Aun no hay mensajes',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text('Saluda para empezar a conversar.'),
            ],
          ),
        ),
      );
    }

    if (_chat?.unified != null) return _buildUnifiedTimeline();

    final timeline = <_ChatTimelineEntry>[];
    for (var index = 0; index < _messages.length; index++) {
      if (index == 0 ||
          !_isSameEcuadorianDay(
            _messages[index - 1].sentAt,
            _messages[index].sentAt,
          )) {
        timeline.add(
          _ChatTimelineEntry.divider(
            index,
            _dateDividerLabel(_messages[index].sentAt),
          ),
        );
      }
      timeline.add(_ChatTimelineEntry.message(index));
    }
    // Mantener el índice cero como mensaje más reciente al fondo del chat.
    final reversedTimeline = timeline.reversed.toList(growable: false);

    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
      itemCount: reversedTimeline.length,
      itemBuilder: (context, index) {
        final entry = reversedTimeline[index];
        return entry.isDivider
            ? _DateDivider(label: entry.label)
            : _buildMessage(entry.messageIndex);
      },
    );
  }

  // Intercala la solicitud persistida con los mensajes sin duplicar sus estados.
  Widget _buildUnifiedTimeline() {
    final timeline =
        <
            ({
              DateTime at,
              int? index,
              ContactRequest? request,
              CanonicalPurchase? purchase,
            })
          >[
            for (var index = 0; index < _messages.length; index++)
              (
                at: _messages[index].sentAt,
                index: index,
                request: null,
                purchase: null,
              ),
            for (final request in _requests)
              if (request.createdAt != null)
                (
                  at: request.createdAt!,
                  index: null,
                  request: request,
                  purchase: null,
                ),
            for (final purchase in _purchases)
              (
                at: purchase.createdAt,
                index: null,
                request: null,
                purchase: purchase,
              ),
          ]
          ..sort((a, b) {
            final order = a.at.compareTo(b.at);
            if (order != 0) return order;
            final aId =
                a.request?.id ?? a.purchase?.deal.id ?? _messages[a.index!].id;
            final bId =
                b.request?.id ?? b.purchase?.deal.id ?? _messages[b.index!].id;
            return aId.compareTo(bId);
          });
    final items = <Widget>[];
    DateTime? previous;
    for (final entry in timeline) {
      if (previous == null || !_isSameEcuadorianDay(previous, entry.at)) {
        items.add(_DateDivider(label: _dateDividerLabel(entry.at)));
      }
      previous = entry.at;
      final purchase = entry.purchase;
      if (purchase != null) {
        items.add(
          CanonicalPurchaseCard(
            key: ValueKey(purchase.deal.id),
            purchase: purchase,
            account: _repository.currentUserId,
            busy: _respondingPurchases.contains(purchase.deal.id),
            onAction: widget.readOnly
                ? null
                : (action) => _respondToPurchase(purchase, action),
            onCounterOffer: widget.readOnly
                ? null
                : (terms) => _respondToPurchase(
                    purchase,
                    'contraofertar',
                    terms: terms,
                  ),
          ),
        );
        continue;
      }
      final request = entry.request;
      if (request == null) {
        items.add(_buildMessage(entry.index!));
      } else {
        final ctx = _organicContexts[request.id];
        final showCommercial =
            neg01Enabled &&
            request.isAccepted &&
            request.allowsCommercialOperations &&
            (ctx?.allowsCommercialOperations ?? true);
        final showOrganicDeliveries =
            organicDeliveriesEnabled && request.isAccepted && request.isOrganic;
        items.add(
          ConversationRequestCard(
            key: ValueKey(request.id),
            request: request,
            responding: _responding.contains(request.id),
            organicContext: ctx,
            organicContextLoading: _organicContextLoading.contains(request.id),
            organicContextError: _organicContextErrors[request.id],
            onRetryOrganicContext: () => unawaited(
              _loadOrganicContext(request.id, _generation, force: true),
            ),
            commercialDetails: showCommercial
                ? UnifiedNegotiationDetails(
                    request: request,
                    account: _repository.currentUserId,
                    readOnly: widget.readOnly,
                    supabaseService: _repository.supabaseService,
                    changes: widget.unifiedChanges,
                  )
                : null,
            organicDeliverySection: showOrganicDeliveries
                ? OrganicDeliverySection(
                    request: request,
                    conversationId: _chat?.id ?? request.chatId ?? '',
                    account: _repository.currentUserId,
                    readOnly: widget.readOnly,
                    organicContext: ctx,
                    organicContextLoading: _organicContextLoading.contains(
                      request.id,
                    ),
                    supabaseService: _repository.supabaseService,
                    changes: widget.unifiedChanges,
                    onDeliveryChanged: () => unawaited(
                      _loadOrganicContext(request.id, _generation, force: true),
                    ),
                  )
                : null,
            onRespond:
                !widget.readOnly &&
                    request.canRespond(_repository.currentUserId)
                ? (accept) => _respondInRoom(request, accept)
                : null,
          ),
        );
      }
    }
    if (_purchasesFailed) {
      items.add(
        ListTile(
          title: const Text('No se pudo actualizar el historial de compras.'),
          trailing: TextButton(
            onPressed: _start,
            child: const Text('Reintentar'),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
      itemCount: items.length,
      itemBuilder: (_, index) => items[items.length - 1 - index],
    );
  }

  // La respuesta comercial opera por su UUID y deja el estado de contacto intacto.
  Future<void> _respondToPurchase(
    CanonicalPurchase purchase,
    String action, {
    Map<String, String>? terms,
  }) async {
    final account = _repository.currentUserId;
    final id = purchase.deal.id;
    if (widget.readOnly ||
        !purchase.actionsFor(account).contains(action) ||
        _respondingPurchases.contains(id)) {
      return;
    }
    String? counterQuantity;
    String? counterPrice;
    if (action == 'contraofertar' && terms == null) {
      final values = await _showCounterofferDialog(purchase);
      if (!mounted || values == null) return;
      counterQuantity = values.$1;
      counterPrice = values.$2;
      terms = {'p_cantidad': counterQuantity, 'p_precio': counterPrice};
    }
    if (!purchase.actionsFor(account).contains(action) ||
        !_respondingPurchases.add(id)) {
      return;
    }
    final generation = _generation;
    setState(() {});
    try {
      final proposal = purchase.deal.proposals.firstWhere(
        (p) => p.id == purchase.deal.currentProposalId,
      );
      await _purchaseRepository.respond(
        account,
        id,
        action,
        proposal: proposal,
        terms: terms,
      );
      try {
        final refreshed = await _purchaseRepository.read(
          account,
          purchase.deal.chatId,
        );
        if (mounted && generation == _generation) {
          setState(() {
            _purchases = refreshed;
            _purchasesFailed = false;
          });
        }
      } catch (_) {}
    } on PostgrestException catch (error) {
      if (mounted && generation == _generation) {
        final message = switch (error.code) {
          'PGRST202' ||
          '42883' => 'Las contraofertas todavía no están disponibles.',
          '42501' => 'Tu cuenta no puede responder esta compra.',
          'P0001' =>
            'La propuesta cambió o ya no es vigente. Actualiza el chat.',
          '23514' => 'La disponibilidad o la fase del producto cambiaron.',
          '22023' || '23505' => 'Revisa la cantidad y el precio ingresados.',
          _ => 'No se pudo confirmar. Revisa el estado y la disponibilidad.',
        };
        ScaffoldMessenger.of(context)
            .showAgroSnackBar(SnackBar(content: Text(message)));
        if (error.code == 'P0001' || error.code == '23514') {
          try {
            final refreshed = await _purchaseRepository.read(
              account,
              purchase.deal.chatId,
            );
            if (mounted && generation == _generation) {
              setState(() => _purchases = refreshed);
            }
          } catch (_) {}
        }
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          SnackBar(
            content: const Text(
              'No se pudo confirmar. Revisa el estado y la disponibilidad.',
            ),
            action: SnackBarAction(
              label: 'Reintentar',
              onPressed: () {
                if (mounted &&
                    generation == _generation &&
                    account == _repository.currentUserId) {
                  unawaited(_respondToPurchase(purchase, action, terms: terms));
                }
              },
            ),
          ),
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _respondingPurchases.remove(id));
      }
    }
  }

  Future<(String, String)?> _showCounterofferDialog(
    CanonicalPurchase purchase,
  ) {
    final proposal = purchase.currentProposal;
    final unit = proposal.unit;
    final form = GlobalKey<FormState>();
    var quantity = proposal.quantity;
    var price = proposal.price;
    String normalize(String input) => input.trim().replaceAll(',', '.');
    return showDialog<(String, String)>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Contraoferta de compra'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(purchase.name),
              const SizedBox(height: 8),
              TextFormField(
                key: const ValueKey('comp01-counteroffer-quantity'),
                initialValue: quantity,
                decoration: InputDecoration(
                  labelText: 'Cantidad (${unit.symbol})',
                ),
                keyboardType: TextInputType.numberWithOptions(
                  decimal: unit.value != 'unidad',
                ),
                validator: (value) {
                  final normalized = normalize(value ?? '');
                  final qtyError = ProductQuantity.validate(
                    normalized,
                    unit: unit,
                  );
                  if (qtyError != null) return qtyError;
                  final normalizedPrice = normalize(price);
                  if (isCommercialPrice(normalizedPrice)) {
                    final cents = estimatePurchaseCents(
                      normalized,
                      normalizedPrice,
                    );
                    if (cents < BigInt.one || cents > BigInt.from(9999999999)) {
                      return 'El total debe estar entre \$0.01 y \$99999999.99.';
                    }
                  }
                  return null;
                },
                onChanged: (value) => quantity = value,
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: const ValueKey('comp01-counteroffer-price'),
                initialValue: price,
                decoration: const InputDecoration(
                  labelText: 'Precio unitario (USD)',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) => isCommercialPrice(normalize(value ?? ''))
                    ? null
                    : 'Ingresa un precio positivo con hasta 4 decimales.',
                onChanged: (value) => price = value,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              final cleanQty = normalize(quantity);
              final cleanPrice = normalize(price);
              Navigator.of(dialog).pop((cleanQty, cleanPrice));
            },
            child: const Text('Enviar contraoferta'),
          ),
        ],
      ),
    );
  }

  Future<void> _respondInRoom(ContactRequest request, bool accept) async {
    if (widget.readOnly || !request.canRespond(_repository.currentUserId)) {
      return;
    }
    if (accept &&
        request.isOrganic &&
        _organicContexts[request.id]?.offerAvailable == false) {
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text('La oferta orgánica ya no está disponible.'),
        ),
      );
      return;
    }
    if (!_responding.add(request.id)) return;
    final generation = _generation;
    setState(() {});
    try {
      await _requestRepository.respond(requestId: request.id, accept: accept);
      final refreshed = await _requestRepository.unifiedRequests(
        conversationId: request.chatId,
        includePhotos: true,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _requests = refreshed;
        if (accept) _unifiedWritable = true;
      });
      if (request.isOrganic && _requestRepository.isOrganicEnabled) {
        unawaited(_loadOrganicContext(request.id, generation, force: true));
      }
      if (_canWrite) _connectTyping(generation);
    } on PostgrestException catch (error) {
      if (!mounted || generation != _generation) return;
      final lower = error.message.toLowerCase();
      final unavailable =
          error.code == '42501' ||
          lower.contains('no disponible') ||
          lower.contains('retirada') ||
          lower.contains('disponibilidad');
      // La pausa de ORG-03 bloquea la aceptación, sin cerrar una sala ya habilitada.
      final message =
          request.isOrganic && ModuleControls.organicOffersDisabled(error)
          ? ModuleControls.organicMessage
          : unavailable && request.isOrganic
          ? 'Esta oferta orgánica ya no está disponible para aceptar.'
          : 'No se pudo confirmar la respuesta. Actualiza la conversación.';
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(SnackBar(content: Text(message)));
      if (request.isOrganic && _requestRepository.isOrganicEnabled) {
        unawaited(_loadOrganicContext(request.id, generation, force: true));
      }
      try {
        final refreshed = await _requestRepository.unifiedRequests(
          conversationId: request.chatId,
          includePhotos: true,
        );
        if (mounted && generation == _generation) {
          setState(() => _requests = refreshed);
        }
      } catch (_) {}
    } catch (_) {
      if (!mounted || generation != _generation) return;
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo confirmar la respuesta. Actualiza la conversación.',
          ),
        ),
      );
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _responding.remove(request.id));
      }
    }
  }

  void _focusPurchaseNotice() {
    final id = widget.purchaseId;
    if (id == null || _shownNotice == id) return;
    final purchase = _purchases.where((item) => item.deal.id == id).firstOrNull;
    if (purchase == null) return;
    _shownNotice = id;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || widget.purchaseId != id) {
        return;
      }
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheet) => SingleChildScrollView(
            child: CanonicalPurchaseCard(
              purchase: purchase,
              account: _repository.currentUserId,
              onAction: widget.readOnly
                  ? null
                  : (action) {
                      Navigator.of(sheet).pop();
                      unawaited(_respondToPurchase(purchase, action));
                    },
              onCounterOffer: widget.readOnly
                  ? null
                  : (terms) {
                      Navigator.of(sheet).pop();
                      unawaited(
                        _respondToPurchase(
                          purchase,
                          'contraofertar',
                          terms: terms,
                        ),
                      );
                    },
            ),
          ),
        ),
      );
    });
  }

  // Los enlaces a solicitudes abren la tarjeta exacta, incluso fuera de pantalla.
  void _focusRequestNotice() {
    final id = widget.requestId;
    if (id == null || _shownNotice == id) return;
    final request = _requests.where((item) => item.id == id).firstOrNull;
    if (request == null) return;
    _shownNotice = id;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation || widget.requestId != id) {
        return;
      }
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (sheet) => ListenableBuilder(
            listenable: _organicContextRevision,
            builder: (_, _) {
              final currentRequest =
                  _requests.where((item) => item.id == id).firstOrNull ??
                  request;
              final ctx = _organicContexts[currentRequest.id];
              final showCommercial =
                  neg01Enabled &&
                  currentRequest.isAccepted &&
                  currentRequest.allowsCommercialOperations &&
                  (ctx?.allowsCommercialOperations ?? true);
              final showOrganicDeliveries =
                  organicDeliveriesEnabled &&
                  currentRequest.isAccepted &&
                  currentRequest.isOrganic;
              return SingleChildScrollView(
                child: ConversationRequestCard(
                  request: currentRequest,
                  responding: _responding.contains(currentRequest.id),
                  organicContext: ctx,
                  organicContextLoading: _organicContextLoading.contains(
                    currentRequest.id,
                  ),
                  organicContextError: _organicContextErrors[currentRequest.id],
                  onRetryOrganicContext: () => unawaited(
                    _loadOrganicContext(
                      currentRequest.id,
                      generation,
                      force: true,
                    ),
                  ),
                  commercialDetails: showCommercial
                      ? UnifiedNegotiationDetails(
                          request: currentRequest,
                          account: _repository.currentUserId,
                          readOnly: widget.readOnly,
                          negotiationId: widget.negotiationId,
                          supabaseService: _repository.supabaseService,
                          changes: widget.unifiedChanges,
                        )
                      : null,
                  organicDeliverySection: showOrganicDeliveries
                      ? OrganicDeliverySection(
                          request: currentRequest,
                          conversationId:
                              _chat?.id ?? currentRequest.chatId ?? '',
                          account: _repository.currentUserId,
                          readOnly: widget.readOnly,
                          organicContext: ctx,
                          organicContextLoading: _organicContextLoading
                              .contains(currentRequest.id),
                          supabaseService: _repository.supabaseService,
                          changes: widget.unifiedChanges,
                          onDeliveryChanged: () => unawaited(
                            _loadOrganicContext(
                              currentRequest.id,
                              generation,
                              force: true,
                            ),
                          ),
                        )
                      : null,
                  onRespond:
                      !widget.readOnly &&
                          currentRequest.canRespond(_repository.currentUserId)
                      ? (accept) {
                          Navigator.of(sheet).pop();
                          unawaited(_respondInRoom(currentRequest, accept));
                        }
                      : null,
                ),
              );
            },
          ),
        ),
      );
    });
  }

  Widget _buildMessage(int index) {
    final message = _messages[index];
    final mine = message.senderId == _repository.currentUserId;
    bool grouped(ChatMessage a, ChatMessage b) =>
        a.senderId == b.senderId &&
        _isSameEcuadorianDay(a.sentAt, b.sentAt) &&
        b.sentAt.difference(a.sentAt).inMinutes <= 5;
    final previousSameSender =
        index > 0 && grouped(_messages[index - 1], message);
    final nextSameSender =
        index < _messages.length - 1 && grouped(message, _messages[index + 1]);
    final metadata = _buildMessageMetadata(message, mine, index);
    final imageWidth = (MediaQuery.sizeOf(context).width * 0.76 - 17)
        .clamp(0.0, 250.0)
        .toDouble();
    final radius = BorderRadius.only(
      topLeft: const Radius.circular(18),
      topRight: const Radius.circular(18),
      bottomLeft: Radius.circular(mine || !nextSameSender ? 18 : 5),
      bottomRight: Radius.circular(!mine || !nextSameSender ? 18 : 5),
    );

    return Padding(
      padding: EdgeInsets.only(top: previousSameSender ? 2 : 8),
      child: Row(
        mainAxisAlignment: mine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            SizedBox(
              width: 28,
              child: previousSameSender
                  ? const SizedBox.shrink()
                  : PublicProfileAvatar(
                      radius: 13,
                      initial: _initialFor(message.senderId),
                      imageUrl: _avatarFor(message.senderId),
                    ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.76,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: mine
                    ? Theme.of(context).colorScheme.primaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: radius,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant
                      .withValues(alpha: .45),
                ),
              ),
              child: message.isImage
                  ? SizedBox(
                      width: imageWidth,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MessageImage(
                            width: imageWidth,
                            imageUrl: message.attachmentUrl,
                            onTap: message.attachmentUrl == null
                                ? null
                                : () => _showImage(message),
                          ),
                          if (message.content.trim().isNotEmpty &&
                              message.content != 'Foto adjunta') ...[
                            const SizedBox(height: 6),
                            Text(
                              message.content,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                          const SizedBox(height: 3),
                          Align(
                            alignment: Alignment.centerRight,
                            child: metadata,
                          ),
                        ],
                      ),
                    )
                  : IntrinsicWidth(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            message.content,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 3),
                          Align(
                            alignment: Alignment.centerRight,
                            child: metadata,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageMetadata(ChatMessage message, bool mine, int index) {
    final textStyle = Theme.of(context).textTheme.labelSmall;
    final isRead = _isRead(message);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _formatTime(message.sentAt),
          style: textStyle?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (mine && _isLastOutgoingMessage(index)) ...[
          const SizedBox(width: 6),
          Text(
            isRead ? 'Leído' : 'Enviado',
            style: textStyle?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: isRead ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ],
    );
  }

  String _formatTime(DateTime dateTime) {
    return ChatTimestampFormatter.time(dateTime);
  }

  List<ChatMessage> _orderedMessages(Iterable<ChatMessage> messages) {
    // La vista depende de este orden y descarta eventos de otra conversación.
    final scoped = messages
        .where(
          (message) =>
              _chat?.unified != null || message.chatId == widget.roomId,
        )
        .toList();
    scoped.sort((a, b) {
      final sentAtOrder = a.sentAt.compareTo(b.sentAt);
      return sentAtOrder != 0 ? sentAtOrder : a.id.compareTo(b.id);
    });
    return scoped;
  }

  bool _isLastOutgoingMessage(int index) =>
      _messages.lastIndexWhere(
        (message) => message.senderId == _repository.currentUserId,
      ) ==
      index;

  bool _isRead(ChatMessage message) {
    final read = _chat?.unified != null
        ? _unifiedReads[message.chatId]
        : _participantReadAt;
    return read != null && !read.isBefore(message.sentAt);
  }

  bool _isSameEcuadorianDay(DateTime first, DateTime second) {
    final a = first.toUtc().add(const Duration(hours: -5));
    final b = second.toUtc().add(const Duration(hours: -5));
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _dateDividerLabel(DateTime dateTime) {
    final date = dateTime.toUtc().add(const Duration(hours: -5));
    final now = DateTime.now().toUtc().add(const Duration(hours: -5));
    final today = DateTime.utc(now.year, now.month, now.day);
    final day = DateTime.utc(date.year, date.month, date.day);
    if (day == today) return 'Hoy';
    if (day == today.subtract(const Duration(days: 1))) return 'Ayer';
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> _showImage(ChatMessage message) async {
    final url = message.attachmentUrl;
    if (url == null) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: AppColors.textPrimary,
        insetPadding: const EdgeInsets.all(20),
        child: Stack(
          children: [
            InteractiveViewer(
              child: CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                memCacheWidth: 2048,
                placeholder: (_, _) => const Center(
                  child: CircularProgressIndicator(color: AppColors.surface),
                ),
                errorWidget: (_, _, _) => const Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    size: 56,
                    color: AppColors.surface,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 6,
              right: 6,
              child: IconButton.filledTonal(
                onPressed: () => Navigator.pop(dialogContext),
                tooltip: 'Cerrar imagen',
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Agrupa una entrada para la cronologia de la conversacion.
class _ChatTimelineEntry {
  const _ChatTimelineEntry.message(this.messageIndex)
    : isDivider = false,
      label = '';
  const _ChatTimelineEntry.divider(this.messageIndex, this.label)
    : isDivider = true;

  final int messageIndex;
  final bool isDivider;
  final String label;
}

/// Separa visualmente mensajes de fechas distintas.
class _DateDivider extends StatelessWidget {
  const _DateDivider({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Presenta una imagen incluida en un mensaje.
class _MessageImage extends StatelessWidget {
  const _MessageImage({
    required this.width,
    required this.imageUrl,
    required this.onTap,
  });
  final double width;
  final String? imageUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Imagen adjunta al mensaje',
    button: onTap != null,
    child: GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: width,
          height: width * 0.76,
          child: imageUrl == null
              ? const ColoredBox(
                  color: AppColors.surfaceVariant,
                  child: Center(
                    child: Icon(
                      Icons.image_not_supported_outlined,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              : CachedNetworkImage(
                  imageUrl: AgroImageSource.thumbnail(
                    imageUrl!,
                    AgroImageSource.pixels(
                      width,
                      MediaQuery.devicePixelRatioOf(context),
                    ),
                  ),
                  memCacheWidth: AgroImageSource.pixels(
                    width,
                    MediaQuery.devicePixelRatioOf(context),
                  ),
                  fit: BoxFit.cover,
                  placeholder: (_, _) => const ColoredBox(
                    color: AppColors.surfaceVariant,
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  errorWidget: (_, _, _) => const ColoredBox(
                    color: AppColors.surfaceVariant,
                    child: Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    ),
  );
}

/// Muestra una estructura temporal mientras carga la conversacion.
class _ChatRoomSkeleton extends StatelessWidget {
  const _ChatRoomSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    reverse: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
    children: const [
      _SkeletonBubble(widthFactor: 0.64, alignedRight: true),
      SizedBox(height: 16),
      _SkeletonBubble(widthFactor: 0.72, alignedRight: false),
      SizedBox(height: 16),
      _SkeletonBubble(widthFactor: 0.48, alignedRight: false),
    ],
  );
}

/// Representa una burbuja temporal de carga.
class _SkeletonBubble extends StatelessWidget {
  const _SkeletonBubble({
    required this.widthFactor,
    required this.alignedRight,
  });

  final double widthFactor;
  final bool alignedRight;

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.sizeOf(context).width * widthFactor;
    final bubble = Container(
      width: maxWidth,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.primarySurface,
        borderRadius: BorderRadius.circular(18),
      ),
    );
    return Row(
      mainAxisAlignment: alignedRight
          ? MainAxisAlignment.end
          : MainAxisAlignment.start,
      children: [bubble],
    );
  }
}
