import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/supabase_service.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../../core/widgets/agro_ui.dart';
import '../../data/models/admin_user.dart';
import '../../data/repositories/admin_users_repository.dart';
import '../../data/services/admin_users_service.dart';
import '../viewmodels/admin_users_viewmodel.dart';

/// Consulta usuarios reales mediante la sesión administrativa activa.
class AdminUsersView extends StatefulWidget {
  const AdminUsersView({super.key, this.viewModel});
  final AdminUsersViewModel? viewModel;
  @override
  State<AdminUsersView> createState() => _AdminUsersViewState();
}

class _AdminUsersViewState extends State<AdminUsersView> {
  late final AdminUsersViewModel model;
  final searchController = TextEditingController();
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    model =
        widget.viewModel ??
        AdminUsersViewModel(
          AdminUsersRepository(AdminUsersService(SupabaseService())),
        );
    model.addListener(_changed);
    model.load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    debounce?.cancel();
    searchController.dispose();
    model.removeListener(_changed);
    if (widget.viewModel == null) model.dispose();
    super.dispose();
  }

  String _date(DateTime? value) => value == null
      ? 'No disponible'
      : '${value.toLocal().day.toString().padLeft(2, '0')}/${value.toLocal().month.toString().padLeft(2, '0')}/${value.toLocal().year}';

  // Usa una inicial por campo disponible y conserva caracteres compuestos.
  String _initials(AdminUser user) {
    final parts = [user.firstName.trim(), user.lastName.trim()];
    final initials = parts
        .where((part) => part.isNotEmpty)
        .map((part) => part.characters.first.toUpperCase());
    final result = initials.join();
    return result.isEmpty ? 'U' : result;
  }

  void _details(AdminUser user) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Detalle del usuario'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nombre: ${user.name}'),
            const SizedBox(height: 8),
            Text(
              'Correo: ${user.email.isEmpty ? 'No disponible' : user.email}',
            ),
            const SizedBox(height: 8),
            Text('Tipo: ${user.roleLabel}'),
            const SizedBox(height: 8),
            Text('Registro: ${_date(user.registeredAt)}'),
            const SizedBox(height: 8),
            SelectableText('Identificador: ${user.id}'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final page = model.page;
    return RefreshIndicator(
      onRefresh: () => model.load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Usuarios registrados',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          // Los totales corresponden a la búsqueda completa, antes del filtro de tipo.
          if (page != null && !model.loading && !model.error)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AgroTag(
                  'Total: ${page.counts.values.fold(0, (sum, value) => sum + value)}',
                ),
                for (final entry in [
                  ('Productores', 'producer'),
                  ('Compradores', 'buyer'),
                  ('Administradores', 'admin'),
                ])
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      '${entry.$1}: ${page.counts[entry.$2]}',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          TextField(
            controller: searchController,
            maxLength: 200,
            decoration: const InputDecoration(
              labelText: 'Buscar por nombre o correo',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onChanged: (value) {
              debounce?.cancel();
              debounce = Timer(
                const Duration(milliseconds: 400),
                () => model.search(value),
              );
            },
          ),
          const SizedBox(height: 12),
          AgroSelectField<String>(
            initialValue: model.role ?? 'all',
            decoration: const InputDecoration(labelText: 'Tipo de usuario'),
            options: const [
              AgroSelectOption('all', 'Todos'),
              AgroSelectOption('producer', 'Productores'),
              AgroSelectOption('buyer', 'Compradores'),
              AgroSelectOption('admin', 'Administradores'),
            ],
            onChanged: (value) {
              debounce?.cancel();
              model.query = searchController.text.trim();
              model.filter(value == 'all' ? null : value);
            },
          ),
          const SizedBox(height: 16),
          if (model.loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            )
          else if (model.error)
            Column(
              children: [
                const Text('No se pudieron cargar los usuarios.'),
                TextButton.icon(
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            )
          else if (page == null || page.users.isEmpty)
            Column(
              children: [
                const Text('No se encontraron usuarios.'),
                TextButton.icon(
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar'),
                ),
              ],
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${page.total} resultados · Más recientes primero',
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar',
                  onPressed: () => model.load(),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            for (final user in page.users)
              Card(
                child: ListTile(
                  // Identifica visualmente al usuario sin depender de una foto.
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primarySurface,
                    foregroundColor: AppColors.primaryDark,
                    child: Text(
                      _initials(user),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  title: Text(user.name),
                  // Separa el rol del correo para facilitar la lectura en móvil.
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.roleLabel,
                        style: const TextStyle(color: AppColors.primaryDark),
                      ),
                      if (user.email.isNotEmpty)
                        Text(user.email, softWrap: true),
                      Text('Registro: ${_date(user.registeredAt)}'),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _details(user),
                ),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: model.offset > 0 ? () => model.previous() : null,
                  child: const Text('Anterior'),
                ),
                Text(
                  '${model.offset + 1}–${model.offset + page.users.length} de ${page.total}',
                ),
                TextButton(
                  onPressed: model.offset + page.users.length < page.total
                      ? () => model.next()
                      : null,
                  child: const Text('Siguiente'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
