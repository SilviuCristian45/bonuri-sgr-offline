import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'auth_service.dart';
import 'database_service.dart';

class MonthlyScanLimitException implements Exception {
  const MonthlyScanLimitException();
}

class ScanAccessService extends ChangeNotifier with WidgetsBindingObserver {
  ScanAccessService._();
  static final instance = ScanAccessService._();

  static const freeMonthlyScans = 3;
  static const productId = 'unlimited_scans_lifetime';
  static const _entitlementKey = 'unlimited_scans_lifetime_purchased';
  static const _ownerAccessKey = 'unlimited_scans_owner_access';
  static const _ownerPasswordHash = String.fromEnvironment(
    'BONURI_OWNER_PASSWORD_SHA256',
  );
  static const ownerAccessAvailable = _ownerPasswordHash.length == 64;
  static const _pendingMessage = 'Plata așteaptă confirmarea magazinului.';

  final _storage = const FlutterSecureStorage();
  late final Future<void> _initialization = _initialize();

  InAppPurchase? _store;
  ProductDetails? _product;
  bool _isUnlimited = false;
  bool _ownerAccess = false;
  bool _loadingProduct = false;
  bool _storeOperation = false;
  bool _awaitingPurchase = false;
  bool _paymentPending = false;
  bool _recoveringPurchases = false;
  String? _message;

  bool get isUnlimited => _isUnlimited || _ownerAccess;
  bool get hasOwnerAccess => _ownerAccess;
  bool get loadingProduct => _loadingProduct;
  bool get busy => _storeOperation || _awaitingPurchase;
  bool get paymentPending => _paymentPending;
  String? get price => _product?.price;
  String? get message => _message;

  Future<void> initialize() => _initialization;

  Future<void> _initialize() async {
    try {
      _isUnlimited = await _storage.read(key: _entitlementKey) == 'true';
      if (ownerAccessAvailable) {
        _ownerAccess =
            await _storage.read(key: _ownerAccessKey) == _ownerPasswordHash;
      }
    } catch (error) {
      debugPrint('Could not load stored scan access: ${error.runtimeType}');
    }

    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final store = InAppPurchase.instance;
        store.purchaseStream
            .asyncMap(_handlePurchases)
            .listen(null, onError: (Object _) => _showStoreError());
        _store = store;
        if (Platform.isAndroid) {
          WidgetsBinding.instance.addObserver(this);
          // Also detects codes redeemed while the app was closed.
          unawaited(_recoverAndroidPurchases(store));
        }
      } catch (error) {
        debugPrint('Could not start billing: ${error.runtimeType}');
      }
    }
    notifyListeners();
  }

  Future<bool> unlockWithOwnerPassword(String password) async {
    if (!ownerAccessAvailable) return false;
    await initialize();
    final hash = await Sha256().hash(utf8.encode(password.trim()));
    final hex = hash.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    if (hex != _ownerPasswordHash) return false;
    await _storage.write(key: _ownerAccessKey, value: _ownerPasswordHash);
    _ownerAccess = true;
    _message = null;
    notifyListeners();
    return true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final store = _store;
    if (state == AppLifecycleState.resumed && store != null) {
      unawaited(_recoverAndroidPurchases(store));
    }
  }

  Future<void> _recoverAndroidPurchases(InAppPurchase store) async {
    if (_isUnlimited || _recoveringPurchases || busy) return;
    _recoveringPurchases = true;
    try {
      if (await store.isAvailable() && !busy) {
        await store.restorePurchases();
      }
    } catch (error) {
      debugPrint('Could not recover Play purchases: ${error.runtimeType}');
    } finally {
      _recoveringPurchases = false;
    }
  }

  int get _currentMonth {
    final now = DateTime.now();
    return now.year * 100 + now.month;
  }

  Future<void> checkScanAvailable() async {
    await initialize();
    if (isUnlimited) return;
    final count = await DatabaseService.instance.monthlyScanCount(
      _currentMonth,
    );
    if (!isUnlimited && count >= freeMonthlyScans) {
      throw const MonthlyScanLimitException();
    }
  }

  Future<void> recordSuccessfulScan() async {
    await initialize();
    if (isUnlimited) return;
    final recorded = await DatabaseService.instance.tryRecordMonthlyScan(
      _currentMonth,
      freeMonthlyScans,
    );
    if (!recorded && !isUnlimited) throw const MonthlyScanLimitException();
  }

  Future<void> loadProduct() async {
    if (_loadingProduct) return;
    _loadingProduct = true;
    notifyListeners();
    try {
      await initialize();
      final store = _store;
      _product = store != null && await store.isAvailable()
          ? (await store.queryProductDetails({productId}))
                .productDetails
                .firstOrNull
          : null;
    } catch (_) {
      _product = null;
    } finally {
      _loadingProduct = false;
      notifyListeners();
    }
  }

  Future<void> buy() async {
    final store = _store;
    final product = _product;
    if (store == null ||
        product == null ||
        isUnlimited ||
        busy ||
        paymentPending) {
      return;
    }
    _awaitingPurchase = true;
    _message = null;
    notifyListeners();
    try {
      final started = await AuthService.instance.runWithoutRelock(
        () => store.buyNonConsumable(
          purchaseParam: PurchaseParam(productDetails: product),
        ),
      );
      if (!started && _awaitingPurchase) _showStoreError();
    } catch (_) {
      _showStoreError();
    }
  }

  Future<void> restore() async {
    if (busy) return;
    final wasPending = _paymentPending;
    _storeOperation = true;
    _message = null;
    notifyListeners();
    try {
      await initialize();
      final store = _store;
      if (store == null || !await store.isAvailable()) {
        _showStoreError();
        return;
      }
      _paymentPending = false;
      if (Platform.isAndroid) {
        await store.restorePurchases();
      } else {
        await AuthService.instance.runWithoutRelock(store.restorePurchases);
      }
      if (!_isUnlimited && _message == null) {
        _message = 'Verifică dacă folosești același cont de magazin.';
      }
    } catch (_) {
      if (!_isUnlimited) _paymentPending = wasPending;
      _showStoreError();
    } finally {
      _storeOperation = false;
      notifyListeners();
    }
  }

  Future<void> _handlePurchases(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      if (purchase.productID != productId) {
        if (_awaitingPurchase && purchase.productID.isEmpty) {
          if (purchase.status == PurchaseStatus.canceled) {
            _awaitingPurchase = false;
            _message = 'Plata a fost anulată.';
            notifyListeners();
          } else if (purchase.status != PurchaseStatus.pending) {
            _showStoreError();
          }
        }
        continue;
      }

      try {
        final playState = purchase is GooglePlayPurchaseDetails
            ? purchase.billingClientPurchase.purchaseState
            : null;
        // The Play restore API marks pending purchases as restored as well.
        if (purchase.status == PurchaseStatus.pending ||
            playState == PurchaseStateWrapper.pending) {
          _paymentPending = true;
          _message = _pendingMessage;
          continue;
        }
        _paymentPending = false;
        switch (purchase.status) {
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            if (purchase.error != null ||
                (playState != null &&
                    playState != PurchaseStateWrapper.purchased)) {
              _showStoreError();
              continue;
            }
            await _storage.write(key: _entitlementKey, value: 'true');
            _isUnlimited = true;
            _message = null;
          case PurchaseStatus.canceled:
            _message = 'Plata a fost anulată.';
          case PurchaseStatus.error:
            _showStoreError();
          case PurchaseStatus.pending:
            break;
        }
        if (purchase.pendingCompletePurchase &&
            (playState == null ||
                (playState == PurchaseStateWrapper.purchased &&
                    (purchase.status == PurchaseStatus.purchased ||
                        purchase.status == PurchaseStatus.restored)))) {
          await _store!.completePurchase(purchase);
        }
      } catch (_) {
        _showStoreError();
      } finally {
        _awaitingPurchase = false;
        notifyListeners();
      }
    }
  }

  void _showStoreError() {
    _awaitingPurchase = false;
    _message = 'Magazinul nu a putut confirma operațiunea. Încearcă din nou.';
    notifyListeners();
  }
}
