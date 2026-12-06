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
  late final StreamSubscription<AuthState> _authSubscription;
  late final Future<void> initialLoad;

  AuthViewModel({
    required SupabaseService supabaseService,
    required ProfileRepository profileRepository,
  }) : this._(supabaseService, profileRepository);

  AuthViewModel._(this._supabaseService, this._profileRepository) {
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

  AuthStatus get status => _status;
  String? get errorMessage => _errorMessage;
  UserRole get selectedRole => _selectedRole;
  User? get currentUser => _currentUser ?? _supabaseService.currentUser;
  UserProfile? get profile => _profile;
  String get displayName => _profile?.fullName ?? 'Usuario Agro+';
  String get userInitial => _profile?.initial ?? 'A';
  bool get isLoading => _status == AuthStatus.loading;
  bool get isAuthenticated => _status == AuthStatus.authenticated;

  void setRole(UserRole role) {
    _selectedRole = role;
    notifyListeners();
  }

  /// Actualiza el rol de la cuenta y rechaza la asignacion de administrador.
  Future<bool> updateUserRole(UserRole role) async {
    if (role == UserRole.admin) {
      _setError('El rol administrador solo puede ser asignado internamente.');
      return false;
    }

    _setLoading();
    try {
      _profile = (await _profileRepository.updateCurrentRole(role.value))
          .copyWith(avatarUrl: _profile?.avatarUrl);
      _selectedRole = role;
      _setAuthenticated();
      return true;
    } on AuthException catch (e) {
      _setError(_mapAuthError(e.message));
      return false;
    } catch (_) {
      _setError('Error al actualizar el tipo de cuenta.');
      return false;
    }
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
      return isAuthenticated;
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
    try {
      _profile = (await _profileRepository.updateCurrentData(
        firstName: firstName,
        lastName: lastName,
        companyName: companyName,
      )).copyWith(avatarUrl: _profile?.avatarUrl);
      _errorMessage = null;
      notifyListeners();
      return true;
    } catch (_) {
      _errorMessage = 'No se pudieron guardar tus datos. Intenta de nuevo.';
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
      _currentUser = null;
      _profile = null;
      _selectedRole = UserRole.buyer;
      _setStatus(AuthStatus.unauthenticated);
      return;
    }

    _hydrateAuthenticatedUser(state.session!.user);
  }

  /// Carga el perfil correspondiente al usuario autenticado.
  Future<void> _hydrateAuthenticatedUser(User user) async {
    _currentUser = user;
    _setStatus(AuthStatus.loading);

    try {
      final profile = await _profileRepository.getCurrentProfile(
        includeAvatar: true,
      );
      if (profile == null) {
        _setError('No se encontro el perfil de esta cuenta.');
        return;
      }

      _profile = profile;
      _selectedRole = UserRoleExtension.fromValue(profile.role);
      _setAuthenticated();
    } catch (_) {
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
    _authSubscription.cancel();
    super.dispose();
  }
}
