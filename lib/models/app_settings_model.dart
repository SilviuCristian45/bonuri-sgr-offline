import 'package:material_ui/material_ui.dart';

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
  });

  /// Activează/dezactivează blocarea aplicației la pornire și la revenirea din background.
  final bool isAppLockEnabled;

  /// După câte secunde în background se cere din nou autentificarea.
  /// 0 = imediat la revenire.
  final int lockTimeoutSeconds;
  final int notificationHour;
  final int notificationMinute;
  final bool notify30Days;
  final bool notify7Days;
  final bool notify1Day;
  final ThemeMode themeMode;
  final bool autoMaxBrightness;
  final bool hasAcceptedTerms;
  final bool groupByStore;
  final DateTime? lastBackupAt;
  final int vouchersAddedSinceBackup;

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
    );
  }
}
