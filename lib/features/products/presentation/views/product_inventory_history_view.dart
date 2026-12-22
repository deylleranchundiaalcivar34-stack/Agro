import '../../../../core/widgets/agro_feedback.dart';
import '../../../../core/widgets/agro_select_field.dart';
import '../../../../core/widgets/agro_ui.dart';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../data/models/product_inventory.dart';
import '../../data/models/product_inventory_history.dart';
import '../../data/models/product_quantity.dart';
import '../viewmodels/product_inventory_history_viewmodel.dart';
import '../viewmodels/product_inventory_viewmodel.dart';
import '../widgets/external_inventory_dialog.dart';
import '../widgets/product_scaffold.dart';

/// Consulta de solo lectura desde el inventario de la publicación propia.
class ProductInventoryHistoryView extends StatefulWidget {
  const ProductInventoryHistoryView({
    super.key,
    required this.productName,
    required this.phaseName,
    required this.ownerId,
    required this.createModel,
    this.inventory,
    this.initialFilter = InventoryHistoryFilter.all,
    this.enabled = inventoryEnabled,
  });

  final String productName;
  final String phaseName;
  final String ownerId;
  final ProductInventoryHistoryViewModel Function() createModel;
  final ProductInventoryViewModel? inventory;
  final InventoryHistoryFilter initialFilter;
  final bool enabled;

  @override
  State<ProductInventoryHistoryView> createState() =>
      _ProductInventoryHistoryViewState();
}

class _ProductInventoryHistoryViewState
    extends State<ProductInventoryHistoryView> {
  static const _locale = Locale('es', 'EC');
  ProductInventoryHistoryViewModel? _model;
  late final AuthViewModel _auth;
  DateTimeRange? _dates;
  bool _correcting = false;
  bool _checkingCorrection = false;

  bool _authorized(AuthViewModel auth) =>
      widget.enabled &&
      auth.currentUser?.id == widget.ownerId &&
      auth.selectedRole == UserRole.producer &&
      !auth.isAdminProducerMode;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthViewModel>();
    _auth.addListener(_discardOnSessionChange);
    if (_authorized(_auth)) {
      _model = widget.createModel()..selectFilter(widget.initialFilter);
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_discardOnSessionChange);
    _model?.dispose();
    super.dispose();
  }

  // Una sesión que pierde acceso debe volver a abrir el historial.
  void _discardOnSessionChange() {
    if (_authorized(_auth)) return;
    _model?.dispose();
    _model = null;
    _dates = null;
  }

  // El último día incluye todas sus horas también en cambios de horario local.
  Future<void> _pickDates(
    BuildContext historyContext,
    ProductInventoryHistoryViewModel model,
  ) async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      // El diálogo se abre en otra ruta y necesita los delegados del historial.
      context: historyContext,
      locale: _locale,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: _dates,
    );
    if (!mounted ||
        range == null ||
        !identical(_model, model) ||
        !_authorized(_auth)) {
      return;
    }
    setState(() => _dates = range);
    final end = range.end;
    await model.selectDates(
      range.start,
      DateTime(end.year, end.month, end.day + 1),
    );
  }

  // El límite viene de la lectura paginada autorizada, no de la lista visible.
  Future<void> _correct(InventoryHistoryItem original) async {
    final inventory = widget.inventory;
    final history = _model;
    if (_correcting ||
        inventory == null ||
        history == null ||
        !inventory.externalActionsAvailable ||
        !_authorized(_auth)) {
      return;
    }
    setState(() {
      _correcting = true;
      _checkingCorrection = true;
    });
    try {
      final corrected = await inventory.correctedHundredths(original.id);
      if (!mounted ||
          !_authorized(_auth) ||
          !identical(_model, history) ||
          !inventory.externalActionsAvailable) {
        return;
      }
      setState(() => _checkingCorrection = false);
      if (corrected >= (original.quantity * 100).round()) {
        ScaffoldMessenger.of(context).showAgroSnackBar(
          const SnackBar(
            content: Text(
              'Esta venta ya no tiene cantidad pendiente de restituir.',
            ),
          ),
        );
        return;
      }
      final stock = inventory.stock!;
      if (stock.unit != original.unit) return;
      final draft = await showDialog<ExternalInventoryDraft>(
        context: context,
        builder: (_) => ExternalInventoryDialog(
          productName: widget.productName,
          stock: stock,
          original: original,
          correctedHundredths: corrected,
          isAuthorized: _authorized,
        ),
      );
      if (draft == null ||
          !mounted ||
          !_authorized(_auth) ||
          !identical(_model, history)) {
        return;
      }
      final confirmed = await inventory.submit(
        InventoryAction.externalCorrection,
        draft.$1,
        draft.$2,
        external: draft.$3,
      );
      if (!mounted || !_authorized(_auth) || !identical(_model, history)) {
        return;
      }
      final message = confirmed
          ? 'Corrección confirmada.'
          : inventory.storageError ??
                inventory.error ??
                inventory.recoveryMessage ??
                'No se envió la corrección. Actualiza el inventario.';
      ScaffoldMessenger.of(context)
          .showAgroSnackBar(SnackBar(content: Text(message)));
      if (confirmed) {
        setState(() => _dates = null);
        await history.showNewCorrection();
      }
    } catch (_) {
      if (!mounted || !_authorized(_auth) || !identical(_model, history)) {
        return;
      }
      ScaffoldMessenger.of(context).showAgroSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo comprobar el límite de corrección. Intenta de nuevo.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _correcting = false;
          _checkingCorrection = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authorized = context.select<AuthViewModel, bool>(_authorized);
    final model = _model;
    // Limitar el español de Ecuador a esta pantalla, sin cambiar MaterialApp.
    return Localizations.override(
      context: context,
      locale: _locale,
      delegates: GlobalMaterialLocalizations.delegates,
      child: ProductScaffold(
        appBar: const AgroPageAppBar(title: 'Historial de inventario'),
        body: !authorized || model == null
            ? const Center(child: Text('Historial no disponible.'))
            : ListenableBuilder(
                listenable: Listenable.merge([model, widget.inventory]),
                builder: (context, _) => _history(context, model),
              ),
      ),
    );
  }

  Widget _history(
    BuildContext context,
    ProductInventoryHistoryViewModel model,
  ) {
    final stock = model.stock;
    final dates = _dates;
    final format = MaterialLocalizations.of(context);
    final unit = stock?.unit?.symbol;
    return RefreshIndicator(
      onRefresh: model.refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.list(
              children: [
                Text(
                  widget.productName,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(widget.phaseName),
                if (stock != null)
                  Text(
                    'Saldo actual: ${ProductQuantity.format(stock.quantity)}'
                    '${unit == null ? '' : ' $unit'}',
                  ),
                if (stock?.depleted == true) const Text('Agotado'),
                if (stock?.organicQuantity case final quantity?)
                  Text(
                    'Destinado a orgánico: ${ProductQuantity.format(quantity)} $unit',
                  ),
                const SizedBox(height: 16),
                if (stock?.incorporated != false) ...[
                  AgroSelectField<InventoryHistoryFilter>(
                    initialValue: model.filter,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de movimiento',
                    ),
                    options: [
                      for (final filter in InventoryHistoryFilter.values)
                        AgroSelectOption(filter, filter.label),
                    ],
                    onChanged: (filter) {
                      if (filter != null) model.selectFilter(filter);
                    },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _pickDates(context, model),
                    icon: const Icon(Icons.date_range_outlined),
                    label: Text(
                      dates == null
                          ? 'Intervalo de fechas'
                          : '${format.formatCompactDate(dates.start)} – ${format.formatCompactDate(dates.end)}',
                    ),
                  ),
                  if (dates != null)
                    TextButton(
                      onPressed: () {
                        setState(() => _dates = null);
                        model.selectDates(null, null);
                      },
                      child: const Text('Quitar intervalo'),
                    ),
                ],
                TextButton.icon(
                  onPressed: model.loading ? null : model.refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualizar historial'),
                ),
                if (model.loading) const LinearProgressIndicator(),
                if (_checkingCorrection || widget.inventory?.submitting == true)
                  const LinearProgressIndicator(
                    semanticsLabel: 'Procesando corrección',
                  ),
                if (widget.inventory?.pending?.action.isExternal == true)
                  const Text(
                    'Hay una operación externa pendiente. Vuelve a Inventario para verificarla o reintentarla.',
                  ),
                if (widget.inventory?.storageError case final failure?)
                  Text(failure),
                if (stock?.incorporated == false)
                  const Text('Producto pendiente de incorporación.'),
                if (model.error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (stock?.incorporated == true &&
                    model.items.isEmpty &&
                    !model.loading &&
                    model.error == null)
                  const Text('No hay movimientos para estos filtros.'),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: model.items.length,
              itemBuilder: (context, index) => _MovementTile(
                key: ValueKey(model.items[index].id),
                item: model.items[index],
                onCorrect:
                    !_correcting &&
                        model.items[index].type ==
                            InventoryMovementType.externalSale &&
                        widget.inventory?.externalActionsAvailable == true
                    ? () => _correct(model.items[index])
                    : null,
              ),
            ),
          ),
          if (model.cursor != null)
            SliverToBoxAdapter(
              child: TextButton(
                onPressed: model.loadingMore ? null : model.more,
                child: Text(model.loadingMore ? 'Cargando…' : 'Cargar más'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Muestra el efecto firmado y el contexto del asiento sin redefinir su tipo.
class _MovementTile extends StatelessWidget {
  const _MovementTile({super.key, required this.item, this.onCorrect});
  final InventoryHistoryItem item;
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    // Solo el instante de registro se convierte. La fecha efectiva conserva su día.
    final date = item.date.toLocal();
    final format = MaterialLocalizations.of(context);
    String amount(double value) =>
        '${ProductQuantity.format(value)} ${item.unit.symbol}';
    final timestamp =
        '${format.formatMediumDate(date)} '
        '${format.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
    final external = item.external;
    final unknown = item.type == InventoryMovementType.unknown;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: AgroUi.panelShape,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey(item.id),
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(
          '${item.type.label} · ${item.type.sign}${amount(item.quantity)}',
        ),
        subtitle: Text(
          '$timestamp\nSaldo posterior: ${amount(item.balance)}'
          '${unknown ? '\nActualiza Agro+ para interpretar este movimiento.' : ''}',
        ),
        children: [
          ListTile(
            title: Text(item.reason),
            subtitle: Text(
              'Saldo anterior: ${amount(item.previousBalance)}\n'
              'Saldo posterior: ${amount(item.balance)}',
            ),
          ),
          if (unknown)
            ListTile(title: Text('Tipo registrado: ${item.typeCode}')),
          if (external != null)
            ListTile(
              title: Text(
                item.type == InventoryMovementType.externalSale
                    ? 'Datos de la venta declarada'
                    : 'Datos de la corrección',
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (external.channel case final channel?)
                    Text('Canal: ${_channelLabel(channel)}'),
                  if (external.effectiveDate case final effective?)
                    Text(
                      'Fecha efectiva: ${format.formatMediumDate(effective)}',
                    ),
                  if (external.unitPrice case final price?)
                    Text('Precio unitario: USD ${_money(price)}'),
                  if (external.amount case final total?)
                    Text(
                      '${_amountLabel(external.amountSource)}: USD ${_money(total)}',
                    )
                  else
                    const Text('Importe no informado'),
                  if (external.observation case final observation?)
                    Text('Observación: $observation'),
                  if (external.originalId case final original?)
                    Text('Venta original: #$original'),
                ],
              ),
            ),
          if (onCorrect != null)
            TextButton(
              onPressed: onCorrect,
              child: const Text('Corregir venta'),
            ),
        ],
      ),
    );
  }

  // Los códigos se presentan sin reinterpretar canales o importes nuevos.
  static String _channelLabel(String channel) => switch (channel) {
    'mercado' => 'Mercado',
    'feria' => 'Feria',
    'terreno' => 'Terreno',
    'intermediario' => 'Intermediario',
    'otro' => 'Otro',
    _ => channel,
  };

  static String _amountLabel(String? source) => switch (source) {
    'calculado' => 'Importe calculado',
    'declarado' => 'Importe declarado',
    'reversion' => 'Importe revertido',
    _ => 'Importe',
  };

  static String _money(String decimal) => decimal.replaceFirst('.', ',');
}
