import 'package:material_ui/material_ui.dart';

/// Preferințele locale ale utilizatorului, persistate în `SharedPreferences` prin `AppProvider`.
///
/// La adăugarea unui câmp nou aici, actualizează obligatoriu și:
/// - cheile + `_loadSettings()` + `updateSettings()` din `lib/providers/app_provider.dart`
/// - UI-ul din `lib/screens/settings_screen.dart` (dacă este configurabil de utilizator).
@immutable
class AppSettingsModel {
  const AppSettingsModel({
    this.isAppLockEnabled = true,
    this.lockTimeoutSeconds = 30,
    this.notificationHour = 10,
    this.notificationMinute = 0,
    this.notify30Days = true,
    this.notify7Days = true,
    this.notify1Day = true,
    this.themeMode = ThemeMode.system,
    this.autoMaxBrightness = true,
    this.hasAcceptedTerms = false,
    this.groupByStore = false,
    this.lastBackupAt,
    this.vouchersAddedSinceBackup = 0,
    this.isSyncEnabled = false,
    this.syncServerUrl = defaultSyncServerUrl,
    this.syncServerAccessKey,
    this.lastSyncAt,
    this.lastServerSeq = 0,
  });

  /// Serverul public opțional implicit (dezactivat by default — opt-in).
  static const String defaultSyncServerUrl = 'https://bonuri.duckdns.org';

  /// Activează/dezactivează blocarea aplicației la pornire și la revenirea din background.
  final bool isAppLockEnabled;

  /// După câte secunde în background se cere din nou autentificarea.
  /// `0` = imediat la revenire.
  final int lockTimeoutSeconds;

  /// Ora (0–23) la care sunt programate notificările locale de expirare.
  final int notificationHour;

  /// Minutul (0–59) la care sunt programate notificările locale de expirare.
  final int notificationMinute;

  /// Notificare cu 30 de zile înainte de expirare.
  final bool notify30Days;

  /// Notificare cu 7 zile înainte de expirare.
  final bool notify7Days;

  /// Notificare cu 1 zi înainte de expirare.
  final bool notify1Day;

  /// Tema aplicației (Sistem / Luminos / Întunecat).
  final ThemeMode themeMode;

  /// Crește automat luminozitatea ecranului la 100% în `VoucherDetailScreen` (Mod Casă de Marcat).
  final bool autoMaxBrightness;

  /// `true` după ce utilizatorul a acceptat termenii la prima lansare (`TermsConsentGate`).
  final bool hasAcceptedTerms;

  /// Grupează lista de bonuri din `HomeScreen` pe magazine (carduri expandabile).
  final bool groupByStore;

  /// Data și ora ultimului export de backup ZIP reușit (folosită de reminder-ul de backup).
  final DateTime? lastBackupAt;

  /// Contor de bonuri adăugate de la ultimul backup (declanșează reminder la >= 10 bonuri).
  final int vouchersAddedSinceBackup;

  /// Activează/dezactivează sincronizarea opțională E2EE (implicit `false` — 100% offline).
  final bool isSyncEnabled;

  /// URL-ul serverului de sincronizare (implicit `https://bonuri.duckdns.org` sau server propriu).
  final String syncServerUrl;

  /// Cheie opțională `X-Server-Key` pentru instanțe self-hosted private.
  final String? syncServerAccessKey;

  /// Data și ora ultimei sincronizări E2EE reușite.
  final DateTime? lastSyncAt;

  /// Ultima secvență (`seq`) confirmată de serverul de sincronizare.
  final int lastServerSeq;

  /// Lista pragurilor active de notificare (în zile înainte de expirare), ex. `[30, 7, 1]`.
  ///
  /// Notă: Dacă adaugi praguri noi aici, adaugă-le și în `NotificationService.cancelForVoucher`.
  List<int> get enabledWarningDays {
    final days = <int>[];
    if (notify30Days) days.add(30);
    if (notify7Days) days.add(7);
    if (notify1Day) days.add(1);
    return days;
  }

  AppSettingsModel copyWith({
    bool? isAppLockEnabled,
    int? lockTimeoutSeconds,
    int? notificationHour,
    int? notificationMinute,
    bool? notify30Days,
    bool? notify7Days,
    bool? notify1Day,
    ThemeMode? themeMode,
    bool? autoMaxBrightness,
    bool? hasAcceptedTerms,
    bool? groupByStore,
    DateTime? lastBackupAt,
    bool clearLastBackupAt = false,
    int? vouchersAddedSinceBackup,
    bool? isSyncEnabled,
    String? syncServerUrl,
    String? syncServerAccessKey,
    bool clearSyncServerAccessKey = false,
    DateTime? lastSyncAt,
    bool clearLastSyncAt = false,
    int? lastServerSeq,
  }) {
    return AppSettingsModel(
      isAppLockEnabled: isAppLockEnabled ?? this.isAppLockEnabled,
      lockTimeoutSeconds: lockTimeoutSeconds ?? this.lockTimeoutSeconds,
      notificationHour: notificationHour ?? this.notificationHour,
      notificationMinute: notificationMinute ?? this.notificationMinute,
      notify30Days: notify30Days ?? this.notify30Days,
      notify7Days: notify7Days ?? this.notify7Days,
      notify1Day: notify1Day ?? this.notify1Day,
      themeMode: themeMode ?? this.themeMode,
      autoMaxBrightness: autoMaxBrightness ?? this.autoMaxBrightness,
      hasAcceptedTerms: hasAcceptedTerms ?? this.hasAcceptedTerms,
      groupByStore: groupByStore ?? this.groupByStore,
      lastBackupAt:
          clearLastBackupAt ? null : (lastBackupAt ?? this.lastBackupAt),
      vouchersAddedSinceBackup:
          vouchersAddedSinceBackup ?? this.vouchersAddedSinceBackup,
      isSyncEnabled: isSyncEnabled ?? this.isSyncEnabled,
      syncServerUrl: syncServerUrl ?? this.syncServerUrl,
      syncServerAccessKey: clearSyncServerAccessKey
          ? null
          : (syncServerAccessKey ?? this.syncServerAccessKey),
      lastSyncAt: clearLastSyncAt ? null : (lastSyncAt ?? this.lastSyncAt),
      lastServerSeq: lastServerSeq ?? this.lastServerSeq,
    );
  }
}
