import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings_model.dart';
import '../models/sgr_voucher.dart';
import '../services/database_service.dart';
import '../services/home_widget_service.dart';
import '../services/notification_service.dart';
import '../services/sgr_receipt_parser.dart';

enum VoucherStatusFilter {
  active,
  used,
  expired,
}

enum VoucherSortMode {
  expiryAsc,
  amountDesc,
  newestFirst,
}

@immutable
class StoreStatEntry {
  const StoreStatEntry({
    required this.storeName,
    required this.totalAmount,
    required this.activeAmount,
    required this.recoveredAmount,
    required this.totalCount,
    required this.activeCount,
    required this.usedCount,
  });

  final String storeName;
  final double totalAmount;
  final double activeAmount;
  final double recoveredAmount;
  final int totalCount;
  final int activeCount;
  final int usedCount;
}

class AppProvider extends ChangeNotifier {
  static const _kAppLockEnabled = 'is_app_lock_enabled';
  static const _kLockTimeout = 'lock_timeout_seconds';
  static const _kNotifHour = 'notif_hour';
  static const _kNotifMinute = 'notif_minute';
  static const _kNotif30 = 'notif_30_days';
  static const _kNotif7 = 'notif_7_days';
  static const _kNotif1 = 'notif_1_day';
  static const _kThemeMode = 'theme_mode';
  static const _kAutoBrightness = 'auto_max_brightness';
  static const _kHasAcceptedTerms = 'has_accepted_terms';
  static const _kGroupByStore = 'group_by_store';
  static const _kLastBackupAt = 'last_backup_at';
  static const _kVouchersSinceBackup = 'vouchers_added_since_backup';

  List<SgrVoucher> _vouchers = [];
  List<String> _customStores = [];
  AppSettingsModel _settings = const AppSettingsModel();
  bool _isLoading = true;

  VoucherStatusFilter _statusFilter = VoucherStatusFilter.active;
  String? _selectedStore;
  VoucherSortMode _sortMode = VoucherSortMode.expiryAsc;
  String _searchQuery = '';
  bool _backupReminderDismissed = false;

  List<SgrVoucher> get allVouchers => List.unmodifiable(_vouchers);
  List<String> get customStores => List.unmodifiable(_customStores);
  AppSettingsModel get settings => _settings;
  bool get isLoading => _isLoading;

  VoucherStatusFilter get statusFilter => _statusFilter;
  String? get selectedStore => _selectedStore;
  VoucherSortMode get sortMode => _sortMode;
  String get searchQuery => _searchQuery;
  bool get groupByStore => _settings.groupByStore;

  /// Toate magazinele disponibile pentru autocomplete (cunoscute + personalizate).
  List<String> get allAvailableStores {
    final set = <String>{...SgrReceiptParser.knownStores, ..._customStores};
    final list = set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  /// Magazinele prezente în bonurile curente (pentru chips de filtrare).
  List<String> get presentStores {
    final set = <String>{};
    for (final v in _vouchers) {
      if (v.storeName.trim().isNotEmpty) {
        set.add(v.storeName.trim());
      }
    }
    final list = set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  double get totalActiveAmount => _vouchers
      .where((v) => v.isActive)
      .fold(0.0, (sum, v) => sum + v.amount);

  int get activeCount => _vouchers.where((v) => v.isActive).length;

  double get totalRecoveredAmount => _vouchers
      .where((v) => v.isUsed)
      .fold(0.0, (sum, v) => sum + v.amount);

  int get usedCount => _vouchers.where((v) => v.isUsed).length;

  int get expiredCount => _vouchers.where((v) => v.isExpired).length;

  int get expiringSoonCount => _vouchers
      .where(
        (v) =>
            v.isActive &&
            (v.urgency == VoucherExpiryUrgency.critical ||
                v.urgency == VoucherExpiryUrgency.warning),
      )
      .length;

  /// Suma activă disponibilă pentru un magazin anume (folosită pe chips și în modul La Casă).
  double activeAmountForStore(String storeName) {
    final normalized = storeName.trim().toLowerCase();
    return _vouchers
        .where(
          (v) => v.isActive && v.storeName.trim().toLowerCase() == normalized,
        )
        .fold(0.0, (sum, v) => sum + v.amount);
  }

  /// Numărul de bonuri active pentru un magazin anume.
  int activeCountForStore(String storeName) {
    final normalized = storeName.trim().toLowerCase();
    return _vouchers
        .where(
          (v) => v.isActive && v.storeName.trim().toLowerCase() == normalized,
        )
        .length;
  }

  /// Bonurile active care expiră în următoarele [days] zile, sortate de la cel mai urgent.
  List<SgrVoucher> expiringWithinDays(int days) {
    final list = _vouchers
        .where((v) => v.isActive && v.daysUntilExpiry <= days)
        .toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
    return list;
  }

  /// Cel mai urgent bon activ (cel care expiră cel mai curând).
  SgrVoucher? get mostUrgentActiveVoucher {
    final active = _vouchers.where((v) => v.isActive).toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
    return active.firstOrNull;
  }

  /// Estimare ambalaje reciclate (1 ambalaj SGR = 0,50 RON).
  int get estimatedRecoveredPackages => (totalRecoveredAmount / 0.50).round();

  int get estimatedActivePackages => (totalActiveAmount / 0.50).round();

  int get estimatedTotalPackages =>
      ((totalActiveAmount + totalRecoveredAmount) / 0.50).round();

  double recoveredAmountInMonth(int year, int month) {
    return _vouchers.where((v) {
      if (!v.isUsed) return false;
      final dt = v.usedAt ?? v.createdAt;
      return dt.year == year && dt.month == month;
    }).fold(0.0, (sum, v) => sum + v.amount);
  }

  double addedAmountInMonth(int year, int month) {
    return _vouchers.where((v) {
      return v.issueDate.year == year && v.issueDate.month == month;
    }).fold(0.0, (sum, v) => sum + v.amount);
  }

  List<StoreStatEntry> get storeStats => computeStoreStats(_vouchers);

  static List<StoreStatEntry> computeStoreStats(List<SgrVoucher> vouchers) {
    final map = <String, List<SgrVoucher>>{};
    for (final v in vouchers) {
      final key = v.storeName.trim().isEmpty ? 'Necunoscut' : v.storeName.trim();
      map.putIfAbsent(key, () => []).add(v);
    }
    final entries = map.entries.map((e) {
      final items = e.value;
      final activeAmt = items
          .where((v) => v.isActive)
          .fold(0.0, (sum, v) => sum + v.amount);
      final recoveredAmt = items
          .where((v) => v.isUsed)
          .fold(0.0, (sum, v) => sum + v.amount);
      final totalAmt = items.fold(0.0, (sum, v) => sum + v.amount);
      return StoreStatEntry(
        storeName: e.key,
        totalAmount: totalAmt,
        activeAmount: activeAmt,
        recoveredAmount: recoveredAmt,
        totalCount: items.length,
        activeCount: items.where((v) => v.isActive).length,
        usedCount: items.where((v) => v.isUsed).length,
      );
    }).toList()
      ..sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
    return entries;
  }

  int? get daysSinceLastBackup {
    final last = _settings.lastBackupAt;
    if (last == null) return null;
    return DateTime.now().difference(last).inDays;
  }

  /// Indică dacă merită afișat un reminder discret de backup local.
  bool get shouldRemindBackup => evaluateBackupReminder(
        totalVoucherCount: _vouchers.length,
        lastBackupAt: _settings.lastBackupAt,
        vouchersAddedSinceBackup: _settings.vouchersAddedSinceBackup,
        dismissedInSession: _backupReminderDismissed,
      );

  static bool evaluateBackupReminder({
    required int totalVoucherCount,
    required DateTime? lastBackupAt,
    required int vouchersAddedSinceBackup,
    required bool dismissedInSession,
    DateTime? now,
  }) {
    if (dismissedInSession) return false;
    if (totalVoucherCount < 5) return false;
    if (lastBackupAt == null) return true;
    final ref = now ?? DateTime.now();
    if (ref.difference(lastBackupAt).inDays >= 30) return true;
    if (vouchersAddedSinceBackup >= 10) return true;
    return false;
  }

  void dismissBackupReminderForSession() {
    if (_backupReminderDismissed) return;
    _backupReminderDismissed = true;
    notifyListeners();
  }

  Future<void> recordBackupCompleted() async {
    _backupReminderDismissed = false;
    await updateSettings(
      _settings.copyWith(
        lastBackupAt: DateTime.now(),
        vouchersAddedSinceBackup: 0,
      ),
    );
  }

  static bool matchesSearchQuery(SgrVoucher v, String query) {
    final q = _normalizeForSearch(query);
    if (q.isEmpty) return true;

    final store = _normalizeForSearch(v.storeName);
    if (store.contains(q)) return true;

    final notes = _normalizeForSearch(v.notes ?? '');
    if (notes.contains(q)) return true;

    final barcode = v.barcodeValue.trim().toLowerCase();
    if (barcode.contains(q)) return true;

    final amountDot = v.amount.toStringAsFixed(2);
    final amountComma = amountDot.replaceAll('.', ',');
    if (amountDot.contains(q) || amountComma.contains(q)) return true;

    return false;
  }

  static String _normalizeForSearch(String raw) {
    const map = {
      'ă': 'a',
      'â': 'a',
      'î': 'i',
      'ș': 's',
      'ş': 's',
      'ț': 't',
      'ţ': 't',
    };
    final lower = raw.trim().toLowerCase();
    final buf = StringBuffer();
    for (final ch in lower.split('')) {
      buf.write(map[ch] ?? ch);
    }
    return buf.toString();
  }

  List<SgrVoucher> get filteredVouchers {
    final filtered = _vouchers.where((v) {
      switch (_statusFilter) {
        case VoucherStatusFilter.active:
          if (!v.isActive) return false;
          break;
        case VoucherStatusFilter.used:
          if (!v.isUsed) return false;
          break;
        case VoucherStatusFilter.expired:
          if (!v.isExpired) return false;
          break;
      }

      if (_selectedStore != null &&
          v.storeName.toLowerCase() != _selectedStore!.toLowerCase()) {
        return false;
      }

      if (_searchQuery.trim().isNotEmpty &&
          !matchesSearchQuery(v, _searchQuery)) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (_sortMode) {
        case VoucherSortMode.expiryAsc:
          final cmp = a.expiryDate.compareTo(b.expiryDate);
          if (cmp != 0) return cmp;
          return b.amount.compareTo(a.amount);
        case VoucherSortMode.amountDesc:
          final cmp = b.amount.compareTo(a.amount);
          if (cmp != 0) return cmp;
          return a.expiryDate.compareTo(b.expiryDate);
        case VoucherSortMode.newestFirst:
          return b.createdAt.compareTo(a.createdAt);
      }
    });

    return filtered;
  }

  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    await _loadSettings();
    await reloadData();

    _isLoading = false;
    notifyListeners();
  }

  Future<void> reloadData() async {
    _vouchers = await DatabaseService.instance.getAllVouchers();
    _customStores = await DatabaseService.instance.getCustomStores();
    if (_selectedStore != null &&
        !presentStores.any(
          (s) => s.toLowerCase() == _selectedStore!.toLowerCase(),
        )) {
      _selectedStore = null;
    }
    unawaited(HomeWidgetService.instance.updateFromVouchers(_vouchers));
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final themeIdx = prefs.getInt(_kThemeMode) ?? ThemeMode.system.index;
    final lastBackupRaw = prefs.getString(_kLastBackupAt);
    _settings = AppSettingsModel(
      isAppLockEnabled: prefs.getBool(_kAppLockEnabled) ?? true,
      lockTimeoutSeconds: prefs.getInt(_kLockTimeout) ?? 30,
      notificationHour: prefs.getInt(_kNotifHour) ?? 10,
      notificationMinute: prefs.getInt(_kNotifMinute) ?? 0,
      notify30Days: prefs.getBool(_kNotif30) ?? true,
      notify7Days: prefs.getBool(_kNotif7) ?? true,
      notify1Day: prefs.getBool(_kNotif1) ?? true,
      themeMode: ThemeMode.values[themeIdx.clamp(0, ThemeMode.values.length - 1)],
      autoMaxBrightness: prefs.getBool(_kAutoBrightness) ?? true,
      hasAcceptedTerms: prefs.getBool(_kHasAcceptedTerms) ?? false,
      groupByStore: prefs.getBool(_kGroupByStore) ?? false,
      lastBackupAt:
          lastBackupRaw != null ? DateTime.tryParse(lastBackupRaw) : null,
      vouchersAddedSinceBackup: prefs.getInt(_kVouchersSinceBackup) ?? 0,
    );
  }

  Future<void> acceptTerms() async {
    await updateSettings(_settings.copyWith(hasAcceptedTerms: true));
  }

  Future<void> setAppLockEnabled(bool enabled) async {
    await updateSettings(_settings.copyWith(isAppLockEnabled: enabled));
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await updateSettings(_settings.copyWith(themeMode: mode));
  }

  Future<void> setGroupByStore(bool grouped) async {
    await updateSettings(_settings.copyWith(groupByStore: grouped));
  }

  Future<void> updateSettings(
    AppSettingsModel updated, {
    bool rescheduleNotifications = false,
  }) async {
    _settings = updated;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kAppLockEnabled, updated.isAppLockEnabled);
    await prefs.setInt(_kLockTimeout, updated.lockTimeoutSeconds);
    await prefs.setInt(_kNotifHour, updated.notificationHour);
    await prefs.setInt(_kNotifMinute, updated.notificationMinute);
    await prefs.setBool(_kNotif30, updated.notify30Days);
    await prefs.setBool(_kNotif7, updated.notify7Days);
    await prefs.setBool(_kNotif1, updated.notify1Day);
    await prefs.setInt(_kThemeMode, updated.themeMode.index);
    await prefs.setBool(_kAutoBrightness, updated.autoMaxBrightness);
    await prefs.setBool(_kHasAcceptedTerms, updated.hasAcceptedTerms);
    await prefs.setBool(_kGroupByStore, updated.groupByStore);
    if (updated.lastBackupAt != null) {
      await prefs.setString(
        _kLastBackupAt,
        updated.lastBackupAt!.toIso8601String(),
      );
    } else {
      await prefs.remove(_kLastBackupAt);
    }
    await prefs.setInt(_kVouchersSinceBackup, updated.vouchersAddedSinceBackup);

    if (rescheduleNotifications) {
      await NotificationService.instance.rescheduleAll(_vouchers, _settings);
    }
  }

  void setStatusFilter(VoucherStatusFilter filter) {
    if (_statusFilter == filter) return;
    _statusFilter = filter;
    notifyListeners();
  }

  void setSelectedStore(String? store) {
    if (_selectedStore == store) return;
    _selectedStore = store;
    notifyListeners();
  }

  void setSortMode(VoucherSortMode mode) {
    if (_sortMode == mode) return;
    _sortMode = mode;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  Future<SgrVoucher?> findDuplicateByBarcode(
    String barcodeValue, {
    String? excludeId,
  }) {
    return DatabaseService.instance.findVoucherByBarcode(
      barcodeValue,
      excludeId: excludeId,
    );
  }

  /// Returnează toate bonurile active pentru un magazin dat, sortate după data expirării.
  List<SgrVoucher> activeVouchersForStore(String storeName) {
    final normalized = storeName.trim().toLowerCase();
    final list = _vouchers
        .where(
          (v) => v.isActive && v.storeName.trim().toLowerCase() == normalized,
        )
        .toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
    return list;
  }

  Future<void> addVoucher(SgrVoucher voucher) async {
    await DatabaseService.instance.insertVoucher(voucher);
    await _ensureCustomStoreSaved(voucher.storeName);
    await NotificationService.instance.scheduleForVoucher(voucher, _settings);
    await updateSettings(
      _settings.copyWith(
        vouchersAddedSinceBackup: _settings.vouchersAddedSinceBackup + 1,
      ),
    );
    await reloadData();
  }

  Future<void> updateVoucher(SgrVoucher voucher) async {
    await DatabaseService.instance.updateVoucher(voucher);
    await _ensureCustomStoreSaved(voucher.storeName);
    if (voucher.isUsed || voucher.isExpired) {
      await NotificationService.instance.cancelForVoucher(voucher.id);
    } else {
      await NotificationService.instance.scheduleForVoucher(voucher, _settings);
    }
    await reloadData();
  }

  Future<void> markVoucherUsed(SgrVoucher voucher, {required bool used}) async {
    final updated = voucher.copyWith(
      isUsed: used,
      usedAt: used ? DateTime.now() : null,
      clearUsedAt: !used,
    );
    await updateVoucher(updated);
  }

  Future<void> deleteVoucher(SgrVoucher voucher) async {
    await NotificationService.instance.cancelForVoucher(voucher.id);
    await DatabaseService.instance.deleteVoucher(voucher.id);
    if (voucher.imagePath != null && voucher.imagePath!.isNotEmpty) {
      final file = File(voucher.imagePath!);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    await reloadData();
  }

  /// Șterge toate bonurile marcate ca folosite (opțional filtrate după un magazin),
  /// împreună cu imaginile lor salvate local și notificările asociate.
  Future<int> deleteUsedVouchers({String? storeName}) async {
    final normalizedStore = storeName?.trim().toLowerCase();
    final targets = _vouchers.where((v) {
      if (!v.isUsed) return false;
      if (normalizedStore != null &&
          v.storeName.trim().toLowerCase() != normalizedStore) {
        return false;
      }
      return true;
    }).toList();

    for (final voucher in targets) {
      await NotificationService.instance.cancelForVoucher(voucher.id);
      await DatabaseService.instance.deleteVoucher(voucher.id);
      if (voucher.imagePath != null && voucher.imagePath!.isNotEmpty) {
        final file = File(voucher.imagePath!);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }

    if (targets.isNotEmpty) {
      await reloadData();
    }
    return targets.length;
  }

  Future<void> _ensureCustomStoreSaved(String storeName) async {
    final trimmed = storeName.trim();
    if (trimmed.isEmpty) return;
    final isKnown = SgrReceiptParser.knownStores.any(
      (s) => s.toLowerCase() == trimmed.toLowerCase(),
    );
    if (!isKnown) {
      await DatabaseService.instance.addCustomStore(trimmed);
    }
  }
}
