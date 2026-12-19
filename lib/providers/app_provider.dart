import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings_model.dart';
import '../models/sgr_voucher.dart';
import '../services/database_service.dart';
import '../services/home_widget_service.dart';
import '../services/notification_service.dart';
import '../services/sgr_receipt_parser.dart';
import '../services/sync_service.dart';

/// Filtrul principal de stare din `HomeScreen` (SegmentedButton).
enum VoucherStatusFilter {
  active,
  used,
  expired,
}

/// Modul de sortare a listei de bonuri din `HomeScreen`.
enum VoucherSortMode {
  expiryAsc,
  amountDesc,
  newestFirst,
}

/// Statistici agregate pe magazin, afișate în `StatsScreen` („Top magazine”).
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

/// Sursa unică de adevăr (ChangeNotifier) pentru întreaga aplicație.
///
/// Coordonează:
/// - lista de bonuri active/folosite/expirate (`_vouchers`) și coșul de gunoi (`_deletedVouchers`);
/// - magazinele personalizate (`_customStores`) pentru autocomplete și OCR;
/// - setările utilizatorului (`_settings`, persistate în `SharedPreferences`);
/// - filtrele, căutarea, sortarea și statisticile calculate în memorie;
/// - efectele secundare la mutații: SQLite (`DatabaseService`), notificări (`NotificationService`),
///   ștergerea imaginilor de pe disc și actualizarea widget-ului Android (`HomeWidgetService`).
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
  static const _kSyncEnabled = 'is_sync_enabled';
  static const _kSyncServerUrl = 'sync_server_url';
  static const _kSyncServerAccessKey = 'sync_server_access_key';
  static const _kLastSyncAt = 'last_sync_at';
  static const _kLastServerSeq = 'last_server_seq';

  List<SgrVoucher> _vouchers = [];
  List<SgrVoucher> _deletedVouchers = [];
  List<String> _customStores = [];
  AppSettingsModel _settings = const AppSettingsModel();
  bool _isLoading = true;
  bool _isSyncing = false;
  bool _resyncRequested = false;

  VoucherStatusFilter _statusFilter = VoucherStatusFilter.active;
  String? _selectedStore;
  VoucherSortMode _sortMode = VoucherSortMode.expiryAsc;
  String _searchQuery = '';
  bool _backupReminderDismissed = false;

  List<SgrVoucher> get allVouchers => List.unmodifiable(_vouchers);
  List<SgrVoucher> get deletedVouchers => List.unmodifiable(_deletedVouchers);
  int get deletedCount => _deletedVouchers.length;
  List<String> get customStores => List.unmodifiable(_customStores);

  @visibleForTesting
  void seedForTesting({
    required List<SgrVoucher> vouchers,
    List<SgrVoucher> deletedVouchers = const [],
    AppSettingsModel? settings,
  }) {
    _vouchers = [...vouchers];
    _deletedVouchers = [...deletedVouchers];
    if (settings != null) _settings = settings;
    _isLoading = false;
    notifyListeners();
  }
  AppSettingsModel get settings => _settings;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;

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

  /// Căutare tolerantă la diacritice și majuscule pe magazin, filială, notițe,
  /// cod de bare și sumă (atât cu punct `9.50`, cât și cu virgulă `9,50`).
  static bool matchesSearchQuery(SgrVoucher v, String query) {
    final q = _normalizeForSearch(query);
    if (q.isEmpty) return true;

    final store = _normalizeForSearch(v.storeName);
    if (store.contains(q)) return true;

    final branch = _normalizeForSearch(v.branchLocation ?? '');
    if (branch.contains(q)) return true;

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

  /// Lista bonurilor vizibile în `HomeScreen`, după aplicarea filtrului de stare,
  /// a magazinului selectat, a căutării și a modului de sortare curent.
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

  /// Încarcă setările din `SharedPreferences` și datele inițiale din SQLite la pornirea aplicației.
  Future<void> initialize() async {
    _isLoading = true;
    notifyListeners();

    await _loadSettings();
    await reloadData();

    _isLoading = false;
    notifyListeners();
  }

  /// Returnează ultimele filiale/locații folosite, prioritizând magazinul curent.
  List<String> recentBranchesForStore(String? storeName, {int limit = 8}) {
    final normalizedStore = storeName?.trim().toLowerCase();
    final sorted = [..._vouchers]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final storeSpecific = <String>[];
    final otherBranches = <String>[];
    final seen = <String>{};

    for (final v in sorted) {
      final raw = v.branchLocation?.trim() ?? '';
      if (raw.isEmpty) continue;
      final key = raw.toLowerCase();
      if (!seen.add(key)) continue;

      if (normalizedStore != null &&
          normalizedStore.isNotEmpty &&
          v.storeName.trim().toLowerCase() == normalizedStore) {
        storeSpecific.add(raw);
      } else {
        otherBranches.add(raw);
      }
    }

    return [...storeSpecific, ...otherBranches].take(limit).toList();
  }

  /// Selectează combinația optimă de bonuri active cu suma totală <= [targetAmount],
  /// maximizând suma acoperită și prioritizând bonurile care expiră cel mai curând.
  static List<SgrVoucher> selectOptimalVouchersForTarget(
    List<SgrVoucher> activeVouchers,
    double targetAmount,
  ) {
    final targetBani = (targetAmount * 100).round();
    if (targetBani <= 0 || activeVouchers.isEmpty) return [];

    // Sortăm după expirare (cel mai urgent primul), apoi sumă descrescătoare.
    final candidates = activeVouchers
        .where((v) => v.isActive && (v.amount * 100).round() <= targetBani)
        .toList()
      ..sort((a, b) {
        final cmp = a.expiryDate.compareTo(b.expiryDate);
        if (cmp != 0) return cmp;
        return b.amount.compareTo(a.amount);
      });

    if (candidates.isEmpty) return [];

    final totalBani = candidates.fold<int>(
      0,
      (sum, v) => sum + (v.amount * 100).round(),
    );
    if (totalBani <= targetBani) {
      return candidates;
    }

    // Programare dinamică (0/1 Knapsack) pe sume exacte în bani.
    // Iterăm în ordinea expirării și păstrăm prima combinație care atinge o sumă,
    // astfel bonurile care expiră mai devreme au prioritate la egalitate.
    final dp = <int, List<int>>{0: <int>[]};
    const maxStates = 6000;

    for (var i = 0; i < candidates.length; i++) {
      final val = (candidates[i].amount * 100).round();
      if (val <= 0 || val > targetBani) continue;

      final entries = dp.entries.toList();
      for (final entry in entries) {
        final nextSum = entry.key + val;
        if (nextSum <= targetBani && !dp.containsKey(nextSum)) {
          if (dp.length >= maxStates) break;
          dp[nextSum] = [...entry.value, i];
        }
      }
      if (dp.containsKey(targetBani)) {
        // Sumă exactă atinsă cu cele mai urgente bonuri!
        break;
      }
    }

    var bestSum = 0;
    for (final sum in dp.keys) {
      if (sum > bestSum) bestSum = sum;
    }
    if (bestSum == 0) return [];

    final indices = dp[bestSum]!;
    final result = indices.map((idx) => candidates[idx]).toList()
      ..sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
    return result;
  }

  /// Reîncarcă bonurile, coșul de gunoi și magazinele din SQLite.
  ///
  /// Efecte secundare importante:
  /// 1. Purjează definitiv bonurile din coș mai vechi de [SgrVoucher.trashRetentionDays] zile
  ///    împreună cu fișierele lor imagine de pe disc.
  /// 2. Resetează `_selectedStore` dacă magazinul filtrat nu mai are niciun bon.
  /// 3. Sincronizează asincron widget-ul nativ Android (`HomeWidgetService`).
  Future<void> reloadData() async {
    final cutoff = DateTime.now().subtract(
      const Duration(days: SgrVoucher.trashRetentionDays),
    );
    final purged =
        await DatabaseService.instance.purgeExpiredDeletedVouchers(cutoff);
    for (final v in purged) {
      await _deleteImageFileIfPresent(v.imagePath);
    }
    if (purged.isNotEmpty && _settings.isSyncEnabled) {
      unawaited(
        SyncService.instance
            .purgeDeletedVouchersOnServer(
              serverUrl: _settings.syncServerUrl,
              serverAccessKey: _settings.syncServerAccessKey,
              vouchers: purged,
            )
            .catchError((_) {}),
      );
    }

    _vouchers = await DatabaseService.instance.getAllVouchers();
    _deletedVouchers = await DatabaseService.instance.getDeletedVouchers();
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
    final lastSyncRaw = prefs.getString(_kLastSyncAt);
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
      isSyncEnabled: prefs.getBool(_kSyncEnabled) ?? false,
      syncServerUrl: prefs.getString(_kSyncServerUrl) ??
          AppSettingsModel.defaultSyncServerUrl,
      syncServerAccessKey: prefs.getString(_kSyncServerAccessKey),
      lastSyncAt: lastSyncRaw != null ? DateTime.tryParse(lastSyncRaw) : null,
      lastServerSeq: prefs.getInt(_kLastServerSeq) ?? 0,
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
    await prefs.setBool(_kSyncEnabled, updated.isSyncEnabled);
    await prefs.setString(_kSyncServerUrl, updated.syncServerUrl);
    if (updated.syncServerAccessKey != null &&
        updated.syncServerAccessKey!.trim().isNotEmpty) {
      await prefs.setString(
        _kSyncServerAccessKey,
        updated.syncServerAccessKey!.trim(),
      );
    } else {
      await prefs.remove(_kSyncServerAccessKey);
    }
    if (updated.lastSyncAt != null) {
      await prefs.setString(
        _kLastSyncAt,
        updated.lastSyncAt!.toIso8601String(),
      );
    } else {
      await prefs.remove(_kLastSyncAt);
    }
    await prefs.setInt(_kLastServerSeq, updated.lastServerSeq);

    if (rescheduleNotifications) {
      await NotificationService.instance.rescheduleAll(_vouchers, _settings);
    }
  }

  /// Activează sincronizarea opțională E2EE cu un secret 256-bit (nou sau importat)
  /// și rulează imediat prima sincronizare.
  Future<SyncRunResult> enableSync({
    required String serverUrl,
    String? serverAccessKey,
    required Uint8List syncSecret,
  }) async {
    final normalizedUrl = SyncService.normalizeServerUrl(serverUrl);
    await SyncService.instance.createOrConnectVault(
      serverUrl: normalizedUrl,
      serverAccessKey: serverAccessKey,
      syncSecret: syncSecret,
    );

    await updateSettings(
      _settings.copyWith(
        isSyncEnabled: true,
        syncServerUrl: normalizedUrl,
        syncServerAccessKey: serverAccessKey,
        clearSyncServerAccessKey:
            serverAccessKey == null || serverAccessKey.trim().isEmpty,
        lastServerSeq: 0,
      ),
    );

    return runSyncNow();
  }

  /// Dezactivează sincronizarea (aplicația revine 100% offline). Datele locale rămân intacte.
  Future<void> disableSync({bool clearLocalKey = false}) async {
    if (clearLocalKey) {
      await SyncService.instance.clearSyncSecret();
    }
    await updateSettings(
      _settings.copyWith(
        isSyncEnabled: false,
        lastServerSeq: 0,
        clearLastSyncAt: true,
      ),
    );
  }

  /// Rulează sincronizarea E2EE cu serverul configurat.
  Future<SyncRunResult> runSyncNow() async {
    if (_isSyncing) {
      throw const SyncException('O sincronizare este deja în curs.');
    }
    _isSyncing = true;
    notifyListeners();
    try {
      final res = await SyncService.instance.syncNow(
        serverUrl: _settings.syncServerUrl,
        serverAccessKey: _settings.syncServerAccessKey,
        lastServerSeq: _settings.lastServerSeq,
      );
      await updateSettings(
        _settings.copyWith(
          lastSyncAt: DateTime.now(),
          lastServerSeq: res.latestSeq,
        ),
      );
      await reloadData();
      await NotificationService.instance.rescheduleAll(_vouchers, _settings);
      return res;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Șterge definitiv toate datele criptate de pe server și dezactivează sincronizarea.
  Future<void> deleteRemoteSyncVault() async {
    await SyncService.instance.deleteRemoteVault(
      serverUrl: _settings.syncServerUrl,
      serverAccessKey: _settings.syncServerAccessKey,
    );
    await disableSync(clearLocalKey: true);
  }

  void _triggerBackgroundSyncIfEnabled() {
    if (!_settings.isSyncEnabled) return;
    if (_isSyncing) {
      // O sincronizare rulează deja și poate să fi citit baza de date înainte de această
      // modificare (ex. ștergerea unui bon) -> programăm încă o rundă imediat după ea.
      _resyncRequested = true;
      return;
    }
    unawaited(_runBackgroundSyncLoop());
  }

  Future<void> _runBackgroundSyncLoop() async {
    do {
      _resyncRequested = false;
      try {
        await runSyncNow();
      } catch (_) {
        // Offline / eroare server: modificările locale rămân marcate prin `updatedAt`
        // și vor fi trimise la următoarea sincronizare.
        _resyncRequested = false;
      }
    } while (_resyncRequested && _settings.isSyncEnabled);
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

  /// Caută un bon cu același cod de bare aflat în coșul de gunoi („Șterse recent”).
  Future<SgrVoucher?> findDeletedDuplicateByBarcode(
    String barcodeValue, {
    String? excludeId,
  }) {
    return DatabaseService.instance.findVoucherByBarcode(
      barcodeValue,
      excludeId: excludeId,
      onlyDeleted: true,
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

  /// Salvează un bon nou în SQLite, îi programează notificările, incrementează
  /// contorul de backup și reîncarcă starea (inclusiv widget-ul Android).
  Future<void> addVoucher(SgrVoucher voucher) async {
    final stamped = voucher.copyWith(updatedAt: DateTime.now().toUtc());
    await DatabaseService.instance.insertVoucher(stamped);
    await _ensureCustomStoreSaved(stamped.storeName);
    await NotificationService.instance.scheduleForVoucher(stamped, _settings);
    await updateSettings(
      _settings.copyWith(
        vouchersAddedSinceBackup: _settings.vouchersAddedSinceBackup + 1,
      ),
    );
    await reloadData();
    _triggerBackgroundSyncIfEnabled();
  }

  /// Actualizează un bon existent în SQLite și reprogramează sau anulează notificările.
  Future<void> updateVoucher(SgrVoucher voucher) async {
    final stamped = voucher.copyWith(updatedAt: DateTime.now().toUtc());
    await DatabaseService.instance.updateVoucher(stamped);
    await _ensureCustomStoreSaved(stamped.storeName);
    if (stamped.isUsed || stamped.isExpired) {
      await NotificationService.instance.cancelForVoucher(stamped.id);
    } else {
      await NotificationService.instance.scheduleForVoucher(stamped, _settings);
    }
    await reloadData();
    _triggerBackgroundSyncIfEnabled();
  }

  /// Marchează un bon ca folosit (setând `usedAt`) sau îl reactivează.
  Future<void> markVoucherUsed(SgrVoucher voucher, {required bool used}) async {
    final updated = voucher.copyWith(
      isUsed: used,
      usedAt: used ? DateTime.now() : null,
      clearUsedAt: !used,
      updatedAt: DateTime.now().toUtc(),
    );
    await updateVoucher(updated);
  }

  /// Mută bonul în coșul de gunoi ("Șterse recent") pentru 7 zile.
  Future<void> deleteVoucher(SgrVoucher voucher) async {
    await NotificationService.instance.cancelForVoucher(voucher.id);
    await DatabaseService.instance.softDeleteVoucher(
      voucher.id,
      DateTime.now(),
    );
    await reloadData();
    _triggerBackgroundSyncIfEnabled();
  }

  /// Restaurează un bon din coșul de gunoi ("Șterse recent").
  Future<void> restoreVoucher(SgrVoucher voucher) async {
    await DatabaseService.instance.restoreVoucher(voucher.id);
    final restored = voucher.copyWith(clearDeletedAt: true);
    if (restored.isActive) {
      await NotificationService.instance.scheduleForVoucher(
        restored,
        _settings,
      );
    }
    await reloadData();
    _triggerBackgroundSyncIfEnabled();
  }

  /// Șterge definitiv un bon din coșul de gunoi împreună cu imaginea de pe disc
  /// și eliberează blob-ul + datele bonului de pe server (dacă sync-ul este activ).
  Future<void> permanentlyDeleteVoucher(SgrVoucher voucher) async {
    await NotificationService.instance.cancelForVoucher(voucher.id);
    await DatabaseService.instance.deleteVoucher(voucher.id);
    await _deleteImageFileIfPresent(voucher.imagePath);
    await reloadData();
    if (_settings.isSyncEnabled) {
      unawaited(
        SyncService.instance
            .purgeDeletedVouchersOnServer(
              serverUrl: _settings.syncServerUrl,
              serverAccessKey: _settings.syncServerAccessKey,
              vouchers: [voucher],
            )
            .catchError((_) {}),
      );
    }
  }

  /// Golește complet coșul de gunoi ("Șterse recent") și curăță imaginile/datele de pe server.
  Future<int> emptyTrash() async {
    final targets = [..._deletedVouchers];
    for (final voucher in targets) {
      await NotificationService.instance.cancelForVoucher(voucher.id);
      await DatabaseService.instance.deleteVoucher(voucher.id);
      await _deleteImageFileIfPresent(voucher.imagePath);
    }
    if (targets.isNotEmpty) {
      await reloadData();
      if (_settings.isSyncEnabled) {
        unawaited(
          SyncService.instance
              .purgeDeletedVouchersOnServer(
                serverUrl: _settings.syncServerUrl,
                serverAccessKey: _settings.syncServerAccessKey,
                vouchers: targets,
              )
              .catchError((_) {}),
        );
      }
    }
    return targets.length;
  }

  /// Mută în coșul de gunoi toate bonurile marcate ca folosite (opțional filtrate după un magazin).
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

    final now = DateTime.now();
    for (final voucher in targets) {
      await NotificationService.instance.cancelForVoucher(voucher.id);
      await DatabaseService.instance.softDeleteVoucher(voucher.id, now);
    }

    if (targets.isNotEmpty) {
      await reloadData();
      _triggerBackgroundSyncIfEnabled();
    }
    return targets.length;
  }

  Future<void> _deleteImageFileIfPresent(String? imagePath) async {
    if (imagePath == null || imagePath.isEmpty) return;
    final file = File(imagePath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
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
