import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/supabase_service.dart';
import '../../../../core/network/agro_image_source.dart';
import '../../../../core/widgets/agro_page_app_bar.dart';
import '../../../auth/presentation/viewmodels/auth_viewmodel.dart';
import '../../../chat/data/models/contact_request.dart';
import '../../../chat/data/repositories/contact_requests_repository.dart';
import '../../../chat/presentation/widgets/contact_request_form_sheet.dart';
import '../../data/models/agricultural_product.dart';
import '../../data/models/direct_purchase.dart';
import '../viewmodels/direct_purchase_viewmodel.dart';
import '../widgets/product_scaffold.dart';

bool isDirectPurchaseAccount(AuthViewModel auth, String account) =>
    auth.currentUser?.id == account &&
    !auth.isVerifiedAdministrator &&
    (auth.selectedRole == UserRole.buyer ||
        auth.selectedRole == UserRole.producer);

/// Confirma la solicitud y muestra las condiciones congeladas por PostgreSQL.
class DirectPurchaseView extends StatefulWidget {
  const DirectPurchaseView({super.key, required this.model, this.openContact});

  final DirectPurchaseViewModel model;
  final Future<bool> Function(AgriculturalProduct)? openContact;

  @override
  State<DirectPurchaseView> createState() => _DirectPurchaseViewState();
}

class _DirectPurchaseViewState extends State<DirectPurchaseView> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _observation = TextEditingController();
  final _price = TextEditingController();
  late final AuthViewModel _auth;
  bool _contacting = false;
  String? _contactError;

  bool _authorized(AuthViewModel auth) =>
      isDirectPurchaseAccount(auth, widget.model.account);

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthViewModel>()..addListener(_checkSession);
    _checkSession();
    widget.model.load();
  }

  void _checkSession() {
    if (!_authorized(_auth)) widget.model.invalidateSession();
  }

  @override
  void dispose() {
    _auth.removeListener(_checkSession);
    _quantity.dispose();
    _observation.dispose();
    _price.dispose();
    widget.model.dispose();
    super.dispose();
  }

  // Abre el formulario legado de contacto, sin crear propuesta ni chat.
  Future<void> _requestContact(AgriculturalProduct product) async {
    if (_contacting || !widget.model.active || !_authorized(_auth)) return;
    setState(() {
      _contacting = true;
      _contactError = null;
    });
    try {
      final open = widget.openContact;
      final sent = open != null
          ? await open(product)
          : await showModalBottomSheet<ContactRequest>(
                  context: context,
                  isScrollControlled: true,
                  builder: (context) {
                    final authorized = context.select<AuthViewModel, bool>(
                      _authorized,
                    );
                    if (!authorized) {
                      return const SafeArea(
                        child: ListTile(
                          title: Text('La sesión comercial cambió.'),
                        ),
                      );
                    }
                    return ContactRequestFormSheet(
                      product: product,
                      repository: ContactRequestsRepository(
                        supabaseService: SupabaseService(),
                      ),
                    );
                  },
                ) !=
                null;
      if (sent && mounted && _authorized(_auth)) await widget.model.load();
    } catch (_) {
      if (mounted && _authorized(_auth)) {
        setState(() => _contactError = 'No se pudo consultar al productor.');
      }
    } finally {
      if (mounted) setState(() => _contacting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authorized = context.select<AuthViewModel, bool>(_authorized);
    return ProductScaffold(
      appBar: AgroPageAppBar(
        title: widget.model.negotiated ? 'Negociar precio' : 'Solicitar compra',
      ),
      body: !authorized || !widget.model.active
          ? const Center(child: Text('Solicitud comercial no disponible.'))
          : ListenableBuilder(
              listenable: widget.model,
              builder: (context, _) => _content(),
            ),
    );
  }

  Widget _content() {
    final model = widget.model;
    final product = model.product;
    final pending = model.pending;
    final receipt = model.receipt;
    final proposal = model.proposal;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (model.busy)
          const LinearProgressIndicator(semanticsLabel: 'Procesando solicitud'),
        if (model.error case final error?) Text(error),
        if (_contactError case final error?) Text(error),
        if (receipt != null) ...[
          Text(
            model.negotiated ? 'Propuesta confirmada' : 'Solicitud confirmada',
          ),
          if (model.confirmedProductName case final name?) Text(name),
          Text('Negociación: ${receipt.negotiationId}'),
          if (proposal != null) ...[
            Text(
              'Cantidad: ${_decimal(proposal.quantity)} ${proposal.unit.symbol}',
            ),
            Text(
              'Precio congelado: ${proposal.currency} ${_decimal(proposal.price)}',
            ),
            Text('Importe: ${proposal.currency} ${_decimal(proposal.total)}'),
            Text('Estado: ${_status(proposal.status)}'),
          ],
        ],
        if (pending != null) ...[
          if (receipt == null) ...[
            const Text('Solicitud pendiente de recuperación'),
            Text(
              '${pending.productName} · ${_decimal(pending.quantity)} ${pending.unit.symbol}',
            ),
            Text('Precio del intento: USD ${_decimal(pending.expectedPrice)}'),
            Text(
              pending.usesV2
                  ? 'Puedes consultar el recibo y reintentar con la misma clave.'
                  : 'Se puede consultar el recibo de este intento legado.',
            ),
          ],
          if (pending.observation.isNotEmpty && receipt == null)
            Text('Observación: ${pending.observation}'),
          OutlinedButton(
            onPressed: model.busy ? null : _recover,
            child: Text(
              receipt == null
                  ? (pending.usesV2
                        ? 'Reintentar solicitud original'
                        : 'Consultar recibo legado')
                  : 'Consultar comprobante',
            ),
          ),
        ] else if (receipt == null) ...[
          if (product != null && model.eligible(product)) ...[
            _productSummary(product, model.producer),
            if (model.contact?.pending == true)
              const Text(
                'Contacto pendiente de autorización. Todavía no hay una solicitud de compra.',
              ),
            if (!model.busy &&
                model.contact?.chatId == null &&
                model.contact?.pending != true) ...[
              const Text(
                'Primero solicita autorización de contacto al productor.',
              ),
              OutlinedButton(
                onPressed: _contacting ? null : () => _requestContact(product),
                child: const Text('Consultar al productor'),
              ),
            ],
            if (model.contact?.chatId != null) _purchaseForm(product),
          ] else if (!model.busy)
            const Text('El producto ya no admite solicitudes de compra.'),
          TextButton(
            onPressed: model.busy || _contacting ? null : model.load,
            child: const Text('Actualizar condiciones y contacto'),
          ),
        ],
        const Text(
          'La solicitud no reserva stock. La disponibilidad se verifica al confirmar el pedido.',
        ),
      ],
    );
  }

  Widget _productSummary(AgriculturalProduct product, String? producer) {
    final photo = product.imagenUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (photo != null && photo.isNotEmpty)
          CachedNetworkImage(
            imageUrl: AgroImageSource.thumbnail(
              photo,
              AgroImageSource.pixels(
                120,
                MediaQuery.devicePixelRatioOf(context),
              ),
            ),
            height: 96,
            width: 120,
            fit: BoxFit.cover,
            memCacheWidth: AgroImageSource.pixels(
              120,
              MediaQuery.devicePixelRatioOf(context),
            ),
            errorWidget: (_, _, _) => const Icon(Icons.eco_outlined),
          )
        else
          const Icon(Icons.eco_outlined, size: 40),
        Text(product.name, style: Theme.of(context).textTheme.titleLarge),
        Text(
          'Productor: ${producer == null || producer.isEmpty ? 'Productor de Agro+' : producer}',
        ),
        Text(product.phaseName),
        Text(
          '${product.isPresale ? 'Cantidad proyectada' : 'Stock disponible'}: ${product.quantityWithUnit}',
        ),
        Text(
          'Precio publicado: USD ${_decimal(product.unitPrice.toStringAsFixed(4))}',
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _purchaseForm(AgriculturalProduct reviewed) {
    final model = widget.model;
    final quantity = _quantity.text.trim();
    final proposed = _price.text.trim().replaceAll(',', '.');
    final price = model.negotiated
        ? proposed
        : reviewed.unitPrice.toStringAsFixed(4);
    final cents =
        isCommercialPrice(price) &&
            model.validateQuantity(quantity, reviewed, price: price) == null
        ? estimatePurchaseCents(quantity, price)
        : null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: _quantity,
            enabled: !model.busy,
            keyboardType: TextInputType.numberWithOptions(
              decimal: reviewed.unit?.value != 'unidad',
            ),
            decoration: InputDecoration(
              labelText: 'Cantidad solicitada (${reviewed.unit?.symbol})',
            ),
            validator: (value) => model.validateQuantity(
              value,
              reviewed,
              price: isCommercialPrice(price) ? price : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (model.negotiated)
            TextFormField(
              controller: _price,
              enabled: !model.busy,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Precio propuesto (USD)',
              ),
              validator: (_) => isCommercialPrice(proposed)
                  ? null
                  : 'Ingresa un precio positivo con hasta cuatro decimales.',
              onChanged: (_) => setState(() {}),
            ),
          TextFormField(
            controller: _observation,
            enabled: !model.busy,
            decoration: const InputDecoration(
              labelText: 'Observaciones (opcional)',
            ),
            maxLength: 500,
            validator: (value) => (value ?? '').trim().runes.length > 500
                ? 'Ingresa hasta 500 caracteres.'
                : null,
          ),
          if (cents != null)
            Text(
              'Importe estimado: USD ${cents ~/ BigInt.from(100)},${(cents % BigInt.from(100)).toString().padLeft(2, '0')}',
            ),
          FilledButton(
            onPressed: !model.canSubmit
                ? null
                : () {
                    if (_authorized(_auth) && _form.currentState!.validate()) {
                      model.submit(
                        reviewed,
                        _quantity.text,
                        _observation.text,
                        proposedPrice: model.negotiated ? proposed : null,
                      );
                    }
                  },
            child: Text(
              model.negotiated ? 'Confirmar propuesta' : 'Confirmar solicitud',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _recover() async {
    if (!_authorized(_auth) || !widget.model.active) return;
    // Tras confirmar solo se repite la lectura del comprobante.
    if (widget.model.receipt != null || widget.model.pending?.usesV2 == false) {
      await widget.model.recover();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reintentar solicitud original'),
        content: const Text(
          'Se usarán los mismos datos y el mismo identificador guardado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmar reintento'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted && _authorized(_auth)) {
      await widget.model.recover();
    }
  }

  static String _decimal(String value) => value.replaceFirst('.', ',');

  static String _status(String status) => switch (status) {
    'pendiente' => 'Pendiente de respuesta',
    'aceptada' => 'Acuerdo alcanzado',
    'sustituida' => 'Sustituida por una contraoferta',
    'rechazada' => 'Rechazada',
    'cancelada' => 'Cancelada',
    _ => status,
  };
}
