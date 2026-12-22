import '../../../../core/widgets/agro_feedback.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_routes.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/widgets/agro_logo.dart';
import '../viewmodels/auth_viewmodel.dart';

/// Presenta el acceso a una cuenta existente.
class LoginView extends StatefulWidget {
  const LoginView({super.key, this.adminOnly = false});
  final bool adminOnly;

  @override
  State<LoginView> createState() => _LoginViewState();
}

/// Gestiona las credenciales y el estado del acceso.
class _LoginViewState extends State<LoginView> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthViewModel>();
    final signedIn = await auth.signIn(
      email: _email.text,
      password: _password.text,
    );
    if (!mounted) return;

    if (!signedIn) {
      _showMessage(auth.errorMessage ?? 'No se pudo iniciar sesion.');
      return;
    }
    if (widget.adminOnly && auth.selectedRole != UserRole.admin) {
      await auth.signOut();
      if (mounted) {
        _showMessage('Esta cuenta no tiene acceso administrativo.');
      }
      return;
    }
    context.go(AppRoutes.home);
  }

  void _showMessage(String message) =>
      ScaffoldMessenger.of(context).showAgroSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppColors.error,
        ),
      );

  @override
  Widget build(BuildContext context) {
    const headerHeight = 236.0;
    final title = widget.adminOnly ? 'Acceso administrativo' : 'Iniciar sesion';
    final subtitle = widget.adminOnly
        ? 'Ingresa con la cuenta asignada por Agro+'
        : 'Ingresa con tu correo y contrasena';
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                children: [
                  SizedBox(
                    height: headerHeight,
                    child: Stack(
                      children: [
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                padding: const EdgeInsets.all(12),
                                decoration: const BoxDecoration(
                                  color: AppColors.surface,
                                  shape: BoxShape.circle,
                                ),
                                child: const AgroLogo(
                                  size: 48,
                                  cacheWidth: 144,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                widget.adminOnly ? 'AGRO+ ADMIN' : 'Agro+',
                                style: GoogleFonts.plusJakartaSans(
                                  color: AppColors.surface,
                                  fontSize: widget.adminOnly ? 24 : 32,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (!widget.adminOnly) ...[
                                const SizedBox(height: 4),
                                Text(
                                  AppStrings.appTagline,
                                  style: GoogleFonts.inter(
                                    color: AppColors.surface,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Positioned(
                          top: 4,
                          left: 8,
                          child: IconButton(
                            tooltip: 'Volver a Agro+',
                            onPressed: () {
                              if (context.canPop()) {
                                context.pop();
                              } else {
                                context.go(AppRoutes.welcome);
                              }
                            },
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              color: AppColors.surface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(0, -20),
                    child: Container(
                      width: double.infinity,
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight - headerHeight + 20)
                            .clamp(0.0, double.infinity),
                      ),
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Form(
                            key: _formKey,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: Container(
                                    width: 40,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: AppColors.divider,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  subtitle,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                ),
                                const SizedBox(height: 28),
                                _Label('Correo electronico'),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _email,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  decoration: _decoration(
                                    'ejemplo@agro.com',
                                    Icons.mail_outline_rounded,
                                  ),
                                  validator: _emailValidator,
                                ),
                                const SizedBox(height: 16),
                                _Label('Contrasena'),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _password,
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _submit(),
                                  decoration:
                                      _decoration(
                                        '••••••••',
                                        Icons.lock_outline_rounded,
                                      ).copyWith(
                                        suffixIcon: IconButton(
                                          tooltip: _obscurePassword
                                              ? 'Mostrar contrasena'
                                              : 'Ocultar contrasena',
                                          onPressed: () => setState(
                                            () => _obscurePassword =
                                                !_obscurePassword,
                                          ),
                                          icon: Icon(
                                            _obscurePassword
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                          ),
                                        ),
                                      ),
                                  validator: (value) =>
                                      value == null || value.length < 6
                                      ? 'Ingresa una contrasena valida.'
                                      : null,
                                ),
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: () =>
                                        context.push(AppRoutes.forgotPassword),
                                    style: TextButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                      minimumSize: const Size(50, 30),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: Text(
                                      AppStrings.forgotPassword,
                                      style: GoogleFonts.inter(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Consumer<AuthViewModel>(
                                  builder: (context, auth, _) => FilledButton(
                                    onPressed: auth.isLoading ? null : _submit,
                                    child: auth.isLoading
                                        ? const SizedBox.square(
                                            dimension: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.surface,
                                            ),
                                          )
                                        : Text(
                                            widget.adminOnly
                                                ? 'Verificar acceso'
                                                : 'Ingresar',
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                if (!widget.adminOnly) ...[
                                  Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      const Text('¿No tienes cuenta? '),
                                      TextButton(
                                        onPressed: () =>
                                            context.push(AppRoutes.register),
                                        child: const Text('Crear cuenta'),
                                      ),
                                    ],
                                  ),
                                  TextButton.icon(
                                    onPressed: () => context.push(
                                      '${AppRoutes.login}?mode=admin',
                                    ),
                                    icon: const Icon(
                                      Icons.admin_panel_settings_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Acceso administrativo'),
                                  ),
                                ] else
                                  TextButton(
                                    onPressed: () {
                                      if (context.canPop()) {
                                        context.pop();
                                      } else {
                                        context.go(AppRoutes.login);
                                      }
                                    },
                                    child: const Text(
                                      'Volver al inicio de sesion',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(String hint, IconData icon) => InputDecoration(
    hintText: hint,
    prefixIcon: Icon(icon),
    filled: true,
    fillColor: AppColors.background,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.inputBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.inputBorder),
    ),
  );

  String? _emailValidator(String? value) {
    final email = value?.trim() ?? '';
    return RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(email)
        ? null
        : 'Ingresa un correo valido.';
  }
}

/// Presenta una etiqueta reutilizable del formulario.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w700),
  );
}
