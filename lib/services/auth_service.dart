import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

enum DeviceSecurityStatus {
  /// Telefonul are metodă de securitate activă (PIN, model, parolă sau biometrie).
  secured,

  /// Telefonul NU are nicio metodă de blocare a ecranului configurată.
  unsecured,
}

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _securityChannel = MethodChannel('ro.sgr.bonuri/device_security');
  final LocalAuthentication _localAuth = LocalAuthentication();

  int _activeSystemFlowCount = 0;
  bool _suppressNextLock = false;

  /// Indică dacă re-blocarea la revenirea din background trebuie suprimată
  /// (ex. cât timp utilizatorul se află în cameră, galerie, file picker sau share sheet).
  bool get isLockSuppressed => _activeSystemFlowCount > 0 || _suppressNextLock;

  /// Marchează începerea unui flux extern de sistem (cameră / galerie / selector fișiere).
  void beginSystemFlow() {
    _activeSystemFlowCount++;
    _suppressNextLock = true;
  }

  /// Marchează finalizarea fluxului extern de sistem.
  /// Flag-ul `_suppressNextLock` rămâne activ până la consumarea lui în `AuthGate` la `resumed`.
  void endSystemFlow() {
    if (_activeSystemFlowCount > 0) {
      _activeSystemFlowCount--;
    }
  }

  /// Execută o acțiune de sistem (cameră, galerie, file picker, share) fără a declanșa
  /// re-autentificarea în `AuthGate` la revenirea în aplicație.
  Future<T> runWithoutRelock<T>(Future<T> Function() action) async {
    beginSystemFlow();
    try {
      return await action();
    } finally {
      endSystemFlow();
    }
  }

  /// Consumă flag-ul de suprimare la `AppLifecycleState.resumed`.
  bool consumeLockSuppression() {
    if (_activeSystemFlowCount > 0) {
      return true;
    }
    if (_suppressNextLock) {
      _suppressNextLock = false;
      return true;
    }
    return false;
  }

  /// Verifică strict dacă dispozitivul are activă o metodă de blocare a ecranului
  /// (PIN, model, parolă, amprentă sau Face ID).
  Future<DeviceSecurityStatus> checkDeviceSecurity() async {
    try {
      if (Platform.isAndroid) {
        final keyguardSecure =
            await _securityChannel.invokeMethod<bool>('isDeviceSecure') ?? false;
        if (!keyguardSecure) {
          return DeviceSecurityStatus.unsecured;
        }
      }

      final isSupported = await _localAuth.isDeviceSupported();
      final canCheckBiometrics = await _localAuth.canCheckBiometrics;

      if (isSupported || canCheckBiometrics) {
        return DeviceSecurityStatus.secured;
      }
      return DeviceSecurityStatus.unsecured;
    } catch (_) {
      // Fail-closed: dacă nu putem confirma securitatea dispozitivului, blocăm accesul.
      return DeviceSecurityStatus.unsecured;
    }
  }

  /// Solicită autentificarea cu biometrie SAU PIN/model/parolă a dispozitivului.
  Future<bool> authenticate({
    String reason = 'Autentifică-te pentru a accesa bonurile tale SGR',
  }) async {
    final status = await checkDeviceSecurity();
    if (status == DeviceSecurityStatus.unsecured) {
      return false;
    }

    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        sensitiveTransaction: true,
        persistAcrossBackgrounding: true,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Autentificare Bonuri SGR',
            signInHint: 'Folosește amprenta, PIN-ul, modelul sau parola telefonului',
            cancelButton: 'Anulează',
          ),
        ],
      );
    } on LocalAuthException catch (e) {
      if (e.code == LocalAuthExceptionCode.noCredentialsSet ||
          e.code == LocalAuthExceptionCode.noBiometricsEnrolled ||
          e.code == LocalAuthExceptionCode.noBiometricHardware) {
        return false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Deschide direct ecranul de setări de securitate al dispozitivului.
  Future<void> openSecuritySettings() async {
    try {
      await AppSettings.openAppSettings(type: AppSettingsType.security);
    } catch (_) {
      try {
        await AppSettings.openAppSettings(type: AppSettingsType.lockAndPassword);
      } catch (_) {
        await AppSettings.openAppSettings();
      }
    }
  }
}
