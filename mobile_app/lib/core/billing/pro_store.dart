import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owner builds (your own phone) are built with --dart-define=SCENA_OWNER=true: Pro is always on, nothing to buy.
const bool kOwnerBuild = bool.fromEnvironment('SCENA_OWNER');

/// What the free version allows (phone mode).
class FreeLimits {
  static const series = 1;
  static const episodesPerSeries = 3;
}

/// ScenaAI Pro: Google Play / App Store subscriptions (pro_monthly, pro_yearly).
/// The last known state is cached, and checked again with the store on every start.
class ProStore extends ChangeNotifier {
  static const monthlyId = 'pro_monthly';
  static const yearlyId = 'pro_yearly';
  static const _cacheKey = 'scena_pro_active';

  final SharedPreferences _prefs;
  final InAppPurchase _iap;
  StreamSubscription<List<PurchaseDetails>>? _sub;

  bool _available = false;
  bool _busy = false;
  String? _error;
  Map<String, ProductDetails> _products = const {};
  bool _sawActivePurchase = false;

  ProStore(this._prefs, {InAppPurchase? iap}) : _iap = iap ?? InAppPurchase.instance;

  bool get isOwner => kOwnerBuild;
  bool get isPro => kOwnerBuild || (_prefs.getBool(_cacheKey) ?? false);
  bool get storeAvailable => _available;
  bool get busy => _busy;
  String? get error => _error;
  ProductDetails? get monthly => _products[monthlyId];
  ProductDetails? get yearly => _products[yearlyId];

  Future<void> init() async {
    if (kOwnerBuild) return;
    try {
      _available = await _iap.isAvailable();
    } catch (_) {
      _available = false;
    }
    if (!_available) return;
    _sub = _iap.purchaseStream.listen(_onPurchases, onError: (Object e) {
      _error = e.toString();
      _setBusy(false);
    });
    await loadProducts();
    await _recheck();
  }

  Future<void> loadProducts() async {
    if (!_available) return;
    try {
      final res = await _iap.queryProductDetails({monthlyId, yearlyId});
      final map = <String, ProductDetails>{};
      for (final p in res.productDetails) {
        map.putIfAbsent(p.id, () => p);
      }
      _products = map;
      if (res.notFoundIDs.isNotEmpty && map.isEmpty) {
        _error = 'Plans are not set up in the store yet (${res.notFoundIDs.join(', ')}).';
      }
    } catch (e) {
      _error = e.toString();
    }
    notifyListeners();
  }

  /// Asks the store which subscriptions are active. No active one after the restore finishes = not Pro.
  Future<void> _recheck() async {
    _sawActivePurchase = false;
    try {
      await _iap.restorePurchases();
    } catch (_) {
      return; // offline: keep the cached state
    }
    // Restored purchases arrive on the stream shortly after; give them time.
    await Future<void>.delayed(const Duration(seconds: 6));
    if (!_sawActivePurchase && isPro) {
      await _prefs.setBool(_cacheKey, false);
      notifyListeners();
    }
  }

  Future<void> buy(ProductDetails product) async {
    if (!_available || _busy) return;
    _error = null;
    _setBusy(true);
    try {
      await _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));
    } catch (e) {
      _error = e.toString();
      _setBusy(false);
    }
  }

  Future<void> restore() async {
    if (!_available) return;
    _error = null;
    _setBusy(true);
    await _recheck();
    _setBusy(false);
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    for (final p in purchases) {
      switch (p.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (p.productID == monthlyId || p.productID == yearlyId) {
            _sawActivePurchase = true;
            await _prefs.setBool(_cacheKey, true);
          }
          _setBusy(false);
        case PurchaseStatus.error:
          _error = p.error?.message ?? 'Purchase failed';
          _setBusy(false);
        case PurchaseStatus.canceled:
          _setBusy(false);
        case PurchaseStatus.pending:
          break;
      }
      if (p.pendingCompletePurchase) await _iap.completePurchase(p);
    }
    notifyListeners();
  }

  void _setBusy(bool v) {
    _busy = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
