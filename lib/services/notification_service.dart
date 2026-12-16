import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/app_settings_model.dart';
import '../models/sgr_voucher.dart';

/// Serviciu pentru programarea și anularea notificărilor locale de expirare a bonurilor.
///
/// Detalii importante de implementare:
/// - Fusul orar este setat explicit la `Europe/Bucharest` (cu fallback `UTC`).
/// - Pe Android folosește `AndroidScheduleMode.inexactAllowWhileIdle` (rezistent la refuzul
///   permisiunii `SCHEDULE_EXACT_ALARM`) și `ScheduledNotificationBootReceiver` din manifest.
/// - Fiecare pereche `(voucherId, daysBefore)` are un ID determinist pe 31 biți ([_notificationId]).
/// - Atenție: [cancelForVoucher] iterează lista `[30, 7, 1]` — dacă adaugi un nou prag de zile
///   în `AppSettingsModel`, adaugă-l obligatoriu și acolo.
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const _channelId = 'sgr_voucher_expiry';
  static const _channelName = 'Expirare bonuri reciclare';
  static const _channelDescription =
      'Notificări locale înainte ca bonurile tale de reciclare să expire.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  /// Inițializează timezone-urile, canalul de notificări și solicită permisiunile OS (idempotent).
  Future<void> initialize() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Europe/Bucharest'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    await _plugin.initialize(settings: initSettings);
    await requestPermissions();
    _initialized = true;
  }

  Future<void> requestPermissions() async {
    if (Platform.isAndroid) {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.requestNotificationsPermission();
      await androidPlugin?.requestExactAlarmsPermission();
    } else if (Platform.isIOS) {
      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      await iosPlugin?.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
    }
  }

  NotificationDetails _details() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  /// Generează un ID determinist pe 31 biți pentru perechea (voucherId, daysBefore).
  int _notificationId(String voucherId, int daysBefore) {
    final hash = voucherId.codeUnits.fold<int>(
      17,
      (acc, c) => (acc * 31 + c) & 0x0FFFFFFF,
    );
    return (hash % 20000000) * 100 + daysBefore;
  }

  /// Programează notificările pentru un bon activ (30, 7, 1 zile înainte de expirare).
  Future<void> scheduleForVoucher(
    SgrVoucher voucher,
    AppSettingsModel settings,
  ) async {
    await initialize();
    await cancelForVoucher(voucher.id);

    if (voucher.isUsed || voucher.isExpired) return;

    final now = tz.TZDateTime.now(tz.local);
    final dateFmt = DateFormat('dd.MM.yyyy');
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');

    for (final daysBefore in settings.enabledWarningDays) {
      final targetDate = voucher.expiryDate.subtract(Duration(days: daysBefore));
      final scheduled = tz.TZDateTime(
        tz.local,
        targetDate.year,
        targetDate.month,
        targetDate.day,
        settings.notificationHour,
        settings.notificationMinute,
      );

      if (!scheduled.isAfter(now)) continue;

      final dayLabel = daysBefore == 1 ? 'mâine' : 'în $daysBefore zile';
      final title = 'Bon SGR ${voucher.storeName} expiră $dayLabel!';
      final body =
          'Valoare $amountStr RON • Expiră pe ${dateFmt.format(voucher.expiryDate)}. Folosește-l la casa de marcat.';

      try {
        await _plugin.zonedSchedule(
          id: _notificationId(voucher.id, daysBefore),
          title: title,
          body: body,
          scheduledDate: scheduled,
          notificationDetails: _details(),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: voucher.id,
        );
      } catch (_) {
        // Ignoră erorile punctuale de programare (ex. restricții OS) fără a bloca fluxul.
      }
    }
  }

  /// Anulează toate notificările asociate unui bon.
  Future<void> cancelForVoucher(String voucherId) async {
    await initialize();
    for (final days in const [30, 7, 1]) {
      await _plugin.cancel(id: _notificationId(voucherId, days));
    }
  }

  /// Reprogramează notificările pentru toate bonurile active (ex. după schimbarea setărilor sau restaurare backup).
  Future<void> rescheduleAll(
    List<SgrVoucher> vouchers,
    AppSettingsModel settings,
  ) async {
    await initialize();
    await _plugin.cancelAll();
    for (final v in vouchers) {
      if (v.isActive) {
        await scheduleForVoucher(v, settings);
      }
    }
  }

  /// Trimite o notificare de test imediată.
  Future<void> showTestNotification() async {
    await initialize();
    await _plugin.show(
      id: 999999,
      title: 'Test notificare Bonuri Garanție',
      body:
          'Notificările locale funcționează! Vei fi anunțat înainte de expirarea bonurilor tale.',
      notificationDetails: _details(),
    );
  }
}
