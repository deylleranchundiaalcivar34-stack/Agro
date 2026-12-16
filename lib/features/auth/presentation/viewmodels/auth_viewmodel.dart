import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/app_constants.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/notifications/push_notifications_service.dart';
import '../../data/models/user_profile.dart';
import '../../data/repositories/profile_repository.dart';

/// Identifica los roles disponibles para las cuentas.
enum UserRole { producer, buyer, admin }

/// Modo visual disponible para una cuenta administrativa confirmada.
enum AdminNavigationMode { administrator, producer }

const adminCommercialWriteNotice =
    'Esta acción no está disponible en una vista de solo consulta.';

/// Convierte los roles entre sus etiquetas y valores persistidos.
extension UserRoleExtension on UserRole {
  String get label {
    switch (this) {
      case UserRole.producer:
        return 'Productor';
      case UserRole.buyer:
        return 'Comprador';
      case UserRole.admin:
        return 'Administrador';
    }
  }

  String get value {
    switch (this) {
      case UserRole.producer:
        return 'producer';
      case UserRole.buyer:
        return 'buyer';
      case UserRole.admin:
        return 'admin';
    }
  }

  static UserRole fromValue(String value) {
    return UserRole.values.firstWhere(
      (role) => role.value == value,
      orElse: () => UserRole.buyer,
    );
  }
}

/// Describe el estado de autenticacion expuesto a las vistas.
enum AuthStatus { initial, loading, authenticated, unauthenticated, error }

/// Coordina la sesion, el perfil y los cambios de autenticacion.
class AuthViewModel extends ChangeNotifier {
  final SupabaseService _supabaseService;
  final ProfileRepository _profileRepository;
  final bool _adminProfileEditingEnabled;
  late final StreamSubscription<AuthState> _authSubscription;
  late final Future<void> initialLoad;

  AuthViewModel({
    required SupabaseService supabaseService,
    required ProfileRepository profileRepository,
    bool adminProfileEditingEnabled = const bool.fromEnvironment(
      'AGRO_ADMIN_PROFILE_EDITING',
    ),
  }) : this._(supabaseService, profileRepository, adminProfileEditingEnabled);

  AuthViewModel._(
    this._supabaseService,
    this._profileRepository,
    this._adminProfileEditingEnabled,
  ) {
    _authSubscription = _supabaseService.authStateChanges.listen(
      _onAuthStateChanged,
    );

    final currentUser = _supabaseService.currentUser;
    if (currentUser == null) {
      _status = AuthStatus.unauthenticated;
      initialLoad = Future<void>.value();
    } else {
      initialLoad = _hydrateAuthenticatedUser(currentUser);
    }
  }

  AuthStatus _status = AuthStatus.initial;
  String? _errorMessage;
  UserRole _selectedRole = UserRole.buyer;
  User? _currentUser;
  UserProfile? _profile;
  AdminNavigationMode _adminMode = AdminNavigationMode.administrator;
  int _profileRequest = 0;
  int _sessionRevision = 0;
  ({String userId, Future<void> future})? _pendingProfile;

  AuthStatus get status => _status;
  String? get errorMessage => _errorMessage;
  UserRole get selectedRole => _selectedRole;
  User? get currentUser => _currentUser ?? _supabaseService.currentUser;
  UserProfile? get profile => _profile;
  String get displayName => _profile?.fullName ?? 'Usuario Agro+';
  String get userInitial => _profile?.initial ?? 'A';
  bool get isLoading => _status == AuthStatus.loading;
  bool get isAuthenticated => _status == AuthStatus.authenticated;

  // El modo solo existe en memoria y pertenece al perfil administrativo de la sesión.
  bool get _hasAdminProfile =>
      _profile?.role == UserRole.admin.value &&
      _profile?.id == _supabaseService.currentUser?.id;
  bool get isVerifiedAdministrator => isAuthenticated && _hasAdminProfile;
  bool get canSwitchAdminMode => isVerifiedAdministrator;

  // La edición administrativa se activa cuando Supabase está validado.
  bool get isAdminProfileReadOnly =>
      _hasAdminProfile && !_adminProfileEditingEnabled;

  AdminNavigationMode get adminMode =>
      canSwitchAdminMode ? _adminMode : AdminNavigationMode.administrator;
  bool get isAdminProducerMode => adminMode == AdminNavigationMode.producer;
  bool get showsProducerNavigation =>
      selectedRole == UserRole.producer || isAdminProducerMode;

  bool switchAdminMode(AdminNavigationMode mode) {
    if (!canSwitchAdminMode || _adminMode == mode) return false;
    _adminMode = mode;
    notifyListeners();
    return true;
  }

  void setRole(UserRole role) {
    if (isAuthenticated || _hasAdminProfile || role == UserRole.admin) return;
    _selectedRole = role;
    notifyListeners();
  }

  /// Confirma el rol vigente. El cambio persistido requiere una RPC desplegada.
  Future<bool> updateUserRole(UserRole role) async {
    final profile = _profile;
    if (!isAuthenticated ||
        profile == null ||
        profile.id != _supabaseService.currentUser?.id ||
        _hasAdminProfile) {
      return false;
    }
    if (role.value == profile.role) return true;
    _errorMessage = 'El cambio de tipo de cuenta no está disponible.';
    notifyListeners();
    return false;
  }

  /// Inicia sesion y actualiza el estado observable.
  Future<bool> signIn({required String email, required String password}) async {
    _setLoading();
    try {
      final response = await _supabaseService.client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      final user = response.user;
      if (user == null) {
        _setError('No se pudo iniciar la sesion. Intenta nuevamente.');
        return false;
      }
      _currentUser = user;
      await _hydrateAuthenticatedUser(user);
      return isAuthenticated &&
          _profile?.id == user.id &&
          _supabaseService.currentUser?.id == user.id;
    } on AuthException catch (e) {
      _setError(_mapAuthError(e.message));
      return false;
    } catch (_) {
      _setError('Error de conexion. Verifica tu red.');
      return false;
    }
  }

  /// Registra la cuenta con los datos proporcionados.
  Future<bool> signUp({
    required String email,
    required String password,
    required String fullName,
    required UserRole role,
    String? companyName,
    String? administratorReason,
  }) async {
    // El registro público nunca solicita una cuenta administrativa.
    if (role == UserRole.admin) {
      _setError('El rol administrador solo puede ser asignado internamente.');
      return false;
    }
    _setLoading();
    try {
      final response = await _supabaseService.client.auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo: kIsWeb
            ? AppConstants.emailConfirmationUrl
            : AppConstants.mobileAuthCallbackUrl,
        data: {
          'full_name': fullName.trim(),
          'show_device_permissions_tip': true,
          'role': role.value,
          'company_name': companyName?.trim(),
          'administrator_reason': administratorReason?.trim(),
        },
      );
      _currentUser = response.user;
      if (response.user != null && response.session != null) {
        await _hydrateAuthenticatedUser(response.user!);
      } else {
        _setStatus(AuthStatus.unauthenticated);
        _errorMessage = null;
      }
      return true;
    } on AuthException catch (e) {
      _setError(_mapAuthError(e.message));
      return false;
    } catch (_) {
      _setError('Error de conexion. Verifica tu red.');
      return false;
    }
  }

  /// Cierra la sesion y limpia el estado de la cuenta.
  Future<void> signOut() async {
    try {
      await PushNotificationsService.instance.unregisterCurrentDevice();
      await _supabaseService.client.auth.signOut();
      _invalidateProfileRequest();
      _adminMode = AdminNavigationMode.administrator;
      _currentUser = null;
      _profile = null;
      _selectedRole = UserRole.buyer;
      _setStatus(AuthStatus.unauthenticated);
    } on AuthException catch (e) {
      _setError(_mapAuthError(e.message));
    } catch (_) {
      _setError('No se pudo cerrar la sesion. Intenta nuevamente.');
    }
  }

  /// Actualiza la contrasena de la cuenta autenticada.
  Future<bool> updatePassword(String newPassword) async {
    _setLoading();
    try {
      final response = await _supabaseService.client.auth.updateUser(
        UserAttributes(password: newPassword),
      );
      if (response.user != null) {
        _errorMessage = null;
        _setStatus(AuthStatus.unauthenticated);
        return true;
      }
      _setError('No se pudo actualizar la contrasena.');
      return false;
    } on AuthException catch (e) {
      _setError(_mapAuthError(e.message));
      return false;
    } catch (_) {
      _setError('Error al actualizar la contrasena.');
      return false;
    }
  }

  /// Gestiona el cambio de contrasena desde la cuenta.
  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    try {
      final response = await _supabaseService.client.auth.updateUser(
        UserAttributes(password: newPassword, currentPassword: currentPassword),
      );
      if (response.user == null) {
        _errorMessage = 'No se pudo actualizar la contrasena.';
        notifyListeners();
        return false;
      }
      _errorMessage = null;
      notifyListeners();
      return true;
    } on AuthException catch (error) {
      _errorMessage = _mapAuthError(error.message);
      notifyListeners();
      return false;
    } catch (_) {
      _errorMessage = 'No se pudo actualizar la contrasena. Intenta de nuevo.';
      notifyListeners();
      return false;
    }
  }

  /// Actualiza los datos editables del perfil.
  Future<bool> updateProfileData({
    required String firstName,
    required String lastName,
    required String companyName,
  }) async {
    final userId = _supabaseService.currentUser?.id;
    final revision = _sessionRevision;
    if (userId == null ||
        _profile?.id != userId ||
        !isAuthenticated ||
        _hasAdminProfile) {
      return false;
    }
    try {
      final saved = await _profileRepository.updateCurrentData(
        firstName: firstName,
        lastName: lastName,
        companyName: companyName,
      );
      if (!_isSameSession(userId, revision) || saved.id != userId) return false;
      // Solo se sincronizan los datos escritos por esta operación.
      _profile = _profile?.copyWith(
        firstName: saved.firstName,
        lastName: saved.lastName,
        companyName: saved.companyName,
      );
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      if (!_isSameSession(userId, revision)) return false;
      _errorMessage = error is PostgrestException && error.code == '42501'
          ? 'Tu cuenta no tiene permiso para guardar estos datos.'
          : 'No se pudieron guardar tus datos. Intenta de nuevo.';
      notifyListeners();
      return false;
    }
  }

  /// Actualiza el perfil administrativo de la sesión activa.
  Future<bool> updateAdminProfileData({
    required String firstName,
    required String lastName,
    required String? avatarUrl,
  }) async {
    if (!isVerifiedAdministrator || !_adminProfileEditingEnabled) return false;
    final id = _profile!.id;
    final revision = _sessionRevision;
    try {
      final saved = await _profileRepository.updateCurrentAdminData(
        firstName: firstName,
        lastName: lastName,
        avatarUrl: avatarUrl,
      );
      if (!_isSameSession(id, revision) ||
          !isVerifiedAdministrator ||
          saved.id != id ||
          saved.role != UserRole.admin.value) {
        return false;
      }
      _profile = saved;
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (error) {
      if (!_isSameSession(id, revision)) return false;
      _errorMessage = error is PostgrestException && error.code == '42501'
          ? 'Tu cuenta no tiene permiso para guardar estos datos.'
          : 'No se pudieron guardar tus datos. Intenta de nuevo.';
      notifyListeners();
      return false;
    }
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void updateAvatarUrl(String? avatarUrl) {
    final profile = _profile;
    if (profile == null) return;
    _profile = profile.copyWith(avatarUrl: avatarUrl);
    notifyListeners();
  }

  /// Sincroniza el estado local con los cambios de sesion.
  void _onAuthStateChanged(AuthState state) {
    if (state.event == AuthChangeEvent.signedOut || state.session == null) {
      _invalidateProfileRequest();
      _adminMode = AdminNavigationMode.administrator;
      _currentUser = null;
      _profile = null;
      _selectedRole = UserRole.buyer;
      _setStatus(AuthStatus.unauthenticated);
      return;
    }

    // La recuperación de token no vuelve a consultar un perfil ya verificado.
    if ((state.event == AuthChangeEvent.initialSession ||
            state.event == AuthChangeEvent.tokenRefreshed) &&
        isAuthenticated &&
        _profile?.id == state.session!.user.id) {
      return;
    }
    _hydrateAuthenticatedUser(state.session!.user);
  }

  // El formulario y el evento de Auth esperan la misma carga para esta cuenta.
  Future<void> _hydrateAuthenticatedUser(User user) {
    final pending = _pendingProfile;
    if (pending != null && pending.userId == user.id) return pending.future;

    final completion = Completer<void>();
    _pendingProfile = (userId: user.id, future: completion.future);
    completion.complete(
      _loadAuthenticatedProfile(user).whenComplete(() {
        if (identical(_pendingProfile?.future, completion.future)) {
          _pendingProfile = null;
        }
      }),
    );
    return completion.future;
  }

  /// Comparte la recuperación inicial y permite reintentar sin cerrar sesión.
  Future<void> restoreSession() async {
    final user = _supabaseService.currentUser;
    if (user != null && !isAuthenticated) await _hydrateAuthenticatedUser(user);
  }

  Future<void> _loadAvatar(String userId, int request) async {
    final profileAtRequest = _profile;
    try {
      final avatar = await _profileRepository
          .getAvatarUrl(userId)
          .timeout(const Duration(seconds: 4));
      if (request != _profileRequest ||
          !identical(_profile, profileAtRequest) ||
          _profile?.id != userId ||
          avatar == null) {
        return;
      }
      _profile = _profile!.copyWith(avatarUrl: avatar);
      notifyListeners();
    } on Object {
      /* El avatar es opcional y mantiene su espacio reservado. */
    }
  }

  void _invalidateProfileRequest() {
    _profileRequest++;
    _sessionRevision++;
    _pendingProfile = null;
  }

  // Descarta escrituras tardías cuando cambia la sesión o se cierra el ViewModel.
  bool _isSameSession(String userId, int revision) =>
      _sessionRevision == revision &&
      _supabaseService.currentUser?.id == userId;

  /// Carga el perfil correspondiente al usuario autenticado.
  Future<void> _loadAuthenticatedProfile(User user) async {
    final request = ++_profileRequest;
    final keepAdminSession = canSwitchAdminMode && _profile?.id == user.id;
    if (_profile?.id != user.id) {
      _sessionRevision++;
      _profile = null;
      _adminMode = AdminNavigationMode.administrator;
    }
    _currentUser = user;
    if (!keepAdminSession) _setStatus(AuthStatus.loading);

    try {
      final profile = await _profileRepository
          .getCurrentProfile(includeAvatar: false)
          .timeout(const Duration(seconds: 8));
      if (request != _profileRequest ||
          _supabaseService.currentUser?.id != user.id) {
        return;
      }
      if (profile == null || profile.id != user.id) {
        _setError('No se encontro el perfil de esta cuenta.');
        return;
      }

      _profile = profile;
      if (!_hasAdminProfile) _adminMode = AdminNavigationMode.administrator;
      _selectedRole = UserRoleExtension.fromValue(profile.role);
      _setAuthenticated();
      unawaited(_loadAvatar(user.id, request));
    } catch (_) {
      if (request != _profileRequest) return;
      if (keepAdminSession && _hasAdminProfile) return;
      _adminMode = AdminNavigationMode.administrator;
      _setError('No se pudo cargar tu perfil. Verifica tu conexion.');
    }
  }

  void _setLoading() {
    _errorMessage = null;
    _setStatus(AuthStatus.loading);
  }

  void _setAuthenticated() => _setStatus(AuthStatus.authenticated);

  void _setError(String message) {
    _errorMessage = message;
    _setStatus(AuthStatus.error);
  }

  void _setStatus(AuthStatus status) {
    _status = status;
    notifyListeners();
  }

  String _mapAuthError(String message) {
    final m = message.toLowerCase();
    if (m.contains('invalid login credentials')) {
      return 'Correo o contrasena incorrectos.';
    } else if (m.contains('email already registered') ||
        m.contains('user already registered')) {
      return 'Este correo ya esta registrado.';
    } else if (m.contains('email not confirmed')) {
      return 'Confirma tu correo antes de iniciar sesion.';
    } else if (m.contains('password should be')) {
      return 'La contrasena debe tener al menos 6 caracteres.';
    } else if (m.contains('rate limit')) {
      return 'Demasiados intentos. Espera un momento.';
    }
    return 'Error de autenticacion. Intenta de nuevo.';
  }

  @override
  void dispose() {
    _invalidateProfileRequest();
    _authSubscription.cancel();
    super.dispose();
  }
}
