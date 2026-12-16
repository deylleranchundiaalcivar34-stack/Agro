import 'package:flutter_test/flutter_test.dart';
import 'package:proyecto_agro/core/analytics/usage_analytics.dart';

class _Rig {
  _Rig([this.saved]);
  bool? saved;
  bool failToEnable = false;
  final native = <bool>[];
  final events = <UsageEvent>[];
  final screens = <UsageScreen>[];
  late final analytics = UsageAnalytics(
    sdkAvailable: true,
    readPreference: () async => saved,
    writePreference: (value) async => saved = value,
    configureCollection: (enabled) async {
      native.add(enabled);
      if (enabled && failToEnable) throw StateError('SDK unavailable');
    },
    logEvent: (event) async => events.add(event),
    logScreen: (screen) async => screens.add(screen),
  );
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('permanece desactivado hasta aceptar y bloquea al revocar', () async {
    final r = _Rig();
    addTearDown(r.analytics.dispose);
    r.analytics.setMarketplaceSession(true);
    await r.analytics.restore();
    r.analytics.observeRoute(Uri.parse('/products'));
    r.analytics.record(UsageEvent.catalogSearch);
    expect(r.native, [false]);
    expect(r.screens, isEmpty);
    expect(r.events, isEmpty);

    expect(await r.analytics.setConsent(true), isTrue);
    expect(r.saved, isTrue);
    expect(r.screens, [UsageScreen.catalog]);
    r.analytics.record(UsageEvent.catalogSearch);
    r.analytics.record(UsageEvent.mapFilterUsed);

    final revoke = r.analytics.setConsent(false);
    r.analytics.record(UsageEvent.autocompleteSelected);
    expect(await revoke, isTrue);
    r.analytics.observeRoute(Uri.parse('/map'));
    expect(r.saved, isFalse);
    expect(r.native, [false, true, false]);
    expect(r.events, [UsageEvent.catalogSearch, UsageEvent.mapFilterUsed]);
    expect(r.screens, [UsageScreen.catalog]);
  });

  test('envía nombres de pantalla fijos y respeta el cambio de rol', () async {
    final r = _Rig(true);
    addTearDown(r.analytics.dispose);
    await r.analytics.restore();
    r.analytics.record(UsageEvent.productView);
    expect(r.events, isEmpty);
    r.analytics.setMarketplaceSession(true);
    await settle();
    for (final path in [
      '/products',
      '/products?sort=price',
      '/products?mine=true',
      '/map',
      '/map?query=private',
      '/products/private-item-id',
      '/products/private-item-id?detail=true',
      '/products/different-id',
      '/products/create',
      '/products/private-item-id/edit',
    ]) {
      r.analytics.observeRoute(Uri.parse(path));
    }
    expect(r.screens, [
      UsageScreen.catalog,
      UsageScreen.map,
      UsageScreen.product,
      UsageScreen.product,
      UsageScreen.create,
    ]);
    r.analytics.setMarketplaceSession(false);
    r.analytics.record(UsageEvent.publicationCreated);
    await settle();
    expect(r.native, [false, true, false]);
    expect(r.events, isEmpty);
  });

  test('vuelve al estado previo si el SDK no acepta la activación', () async {
    final r = _Rig()..failToEnable = true;
    addTearDown(r.analytics.dispose);
    r.analytics.setMarketplaceSession(true);
    await r.analytics.restore();
    expect(await r.analytics.setConsent(true), isFalse);
    expect(r.saved, isNull);
    expect(r.analytics.consent, isNull);
    expect(r.analytics.canRecord, isFalse);
    r.analytics.record(UsageEvent.autocompleteSelected);
    expect(r.events, isEmpty);
  });
}
