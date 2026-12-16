import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/sgr_voucher.dart';

/// Acțiuni lansate din Android App Shortcuts sau Home Screen Widget.
enum QuickLaunchAction {
  scanCamera,
  openCheckout,
  addManual,
}

class HomeWidgetService {
  HomeWidgetService._();
  static final HomeWidgetService instance = HomeWidgetService._();

  static const _channel = MethodChannel('ro.sgr.bonuri/ux_bridge');

  final StreamController<QuickLaunchAction> _actionController =
      StreamController<QuickLaunchAction>.broadcast();
  final StreamController<List<String>> _sharedImagesController =
      StreamController<List<String>>.broadcast();

  bool _handlerRegistered = false;

  Stream<QuickLaunchAction> get actions => _actionController.stream;
  Stream<List<String>> get sharedImages => _sharedImagesController.stream;

  void ensureInitialized() {
    if (_handlerRegistered || !Platform.isAndroid) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLaunchAction') {
        final raw = call.arguments as String?;
        final parsed = _parseAction(raw);
        if (parsed != null) {
          _actionController.add(parsed);
        }
      } else if (call.method == 'onSharedImages') {
        final rawList = call.arguments as List<dynamic>?;
        final paths = rawList?.whereType<String>().toList() ?? const [];
        if (paths.isNotEmpty) {
          _sharedImagesController.add(paths);
        }
      }
    });
  }

  Future<QuickLaunchAction?> consumePendingLaunchAction() async {
    if (!Platform.isAndroid) return null;
    ensureInitialized();
    try {
      final raw = await _channel.invokeMethod<String>('consumeLaunchAction');
      return _parseAction(raw);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> consumePendingSharedImages() async {
    if (!Platform.isAndroid) return const [];
    ensureInitialized();
    try {
      final rawList =
          await _channel.invokeMethod<List<dynamic>>('consumeSharedImages');
      return rawList?.whereType<String>().toList() ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// Sincronizează sumarul bonurilor active cu widget-ul nativ de pe Home Screen (Android).
  Future<void> updateFromVouchers(List<SgrVoucher> vouchers) async {
    if (!Platform.isAndroid) return;
    final active = vouchers.where((v) => v.isActive).toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));

    final totalActive = active.fold<double>(0.0, (sum, v) => sum + v.amount);
    final totalFormatted =
        '${totalActive.toStringAsFixed(2).replaceAll('.', ',')} RON';

    String urgentText;
    bool hasUrgent = false;

    if (active.isEmpty) {
      urgentText = 'Niciun bon activ momentan';
    } else {
      final soonest = active.first;
      final days = soonest.daysUntilExpiry;
      final amt = soonest.amount.toStringAsFixed(2).replaceAll('.', ',');
      if (days <= 0) {
        hasUrgent = true;
        urgentText = 'Expiră azi: ${soonest.storeName} · $amt RON';
      } else if (days == 1) {
        hasUrgent = true;
        urgentText = 'Expiră mâine: ${soonest.storeName} · $amt RON';
      } else if (days <= 14) {
        hasUrgent = true;
        urgentText =
            'Expiră în $days zile: ${soonest.storeName} · $amt RON';
      } else {
        urgentText = 'Următorul: ${soonest.storeName} · $amt RON ($days zile)';
      }
    }

    try {
      await _channel.invokeMethod<void>('updateHomeWidget', {
        'totalActive': totalFormatted,
        'activeCount': active.length,
        'urgentText': urgentText,
        'hasUrgent': hasUrgent,
      });
    } catch (_) {
      // Sigur în teste unitare sau pe dispozitive fără suport widget.
    }
  }

  static QuickLaunchAction? _parseAction(String? raw) {
    switch (raw) {
      case 'scan_camera':
        return QuickLaunchAction.scanCamera;
      case 'open_checkout':
        return QuickLaunchAction.openCheckout;
      case 'add_manual':
        return QuickLaunchAction.addManual;
      default:
        return null;
    }
  }
}
