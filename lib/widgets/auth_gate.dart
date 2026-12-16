import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';

enum _GateStatus {
  checking,
  offerSecuritySetup,
  locked,
  unlocked,
}

/// Poartă de autentificare la pornire și la revenirea din background.
///
/// Mașină de stări (`_GateStatus`):
/// - `checking`: verifică `AppSettingsModel.isAppLockEnabled` și `AuthService.checkDeviceSecurity()`;
/// - `offerSecuritySetup`: telefon fără PIN/biometrie — recomandă setarea sau permite continuarea fără blocare;
/// - `locked`: solicită deblocarea prin biometrie / PIN telefon (`local_auth`);
/// - `unlocked`: randează [child] (`TermsConsentGate` -> `HomeScreen`).
///
/// Re-blocarea după background respectă `lockTimeoutSeconds` și este suprimată automat
/// în timpul fluxurilor externe de sistem protejate prin `AuthService.runWithoutRelock`.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> with WidgetsBindingObserver {
  _GateStatus _state = _GateStatus.checking;
  bool _isAuthenticating = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkSecurityAndAuthenticate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final settings = context.read<AppProvider>().settings;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_state == _GateStatus.unlocked &&
          settings.isAppLockEnabled &&
          !AuthService.instance.isLockSuppressed) {
        _backgroundedAt = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_isAuthenticating) return;

      if (AuthService.instance.consumeLockSuppression()) {
        _backgroundedAt = null;
        return;
      }

      if (_state == _GateStatus.offerSecuritySetup) {
        _checkSecurityAndAuthenticate();
        return;
      }

      if (!settings.isAppLockEnabled) {
        _backgroundedAt = null;
        return;
      }

      if (_state == _GateStatus.unlocked && _backgroundedAt != null) {
        final elapsed = DateTime.now().difference(_backgroundedAt!).inSeconds;
        _backgroundedAt = null;
        if (elapsed >= settings.lockTimeoutSeconds) {
          _checkSecurityAndAuthenticate();
        }
      }
    }
  }

  Future<void> _checkSecurityAndAuthenticate() async {
    if (_isAuthenticating) return;

    final isLockEnabled = context.read<AppProvider>().settings.isAppLockEnabled;
    if (!isLockEnabled) {
      if (mounted) {
        setState(() => _state = _GateStatus.unlocked);
      }
      return;
    }

    setState(() => _state = _GateStatus.checking);

    final status = await AuthService.instance.checkDeviceSecurity();
    if (!mounted) return;

    final decision = AuthService.resolveStartupDecision(
      securityStatus: status,
      isAppLockEnabled: isLockEnabled,
    );

    switch (decision) {
      case StartupAuthDecision.allowImmediateAccess:
        setState(() => _state = _GateStatus.unlocked);
        return;
      case StartupAuthDecision.offerContinueWithoutLock:
        setState(() => _state = _GateStatus.offerSecuritySetup);
        return;
      case StartupAuthDecision.requireUnlock:
        setState(() => _state = _GateStatus.locked);
        await _triggerAuthenticate();
        return;
    }
  }

  Future<void> _continueWithoutLock() async {
    await context.read<AppProvider>().setAppLockEnabled(false);
    if (!mounted) return;
    setState(() => _state = _GateStatus.unlocked);
  }

  Future<void> _triggerAuthenticate() async {
    if (_isAuthenticating) return;
    _isAuthenticating = true;

    try {
      final isLockEnabled =
          context.read<AppProvider>().settings.isAppLockEnabled;
      final status = await AuthService.instance.checkDeviceSecurity();
      if (!mounted) return;

      final decision = AuthService.resolveStartupDecision(
        securityStatus: status,
        isAppLockEnabled: isLockEnabled,
      );
      if (decision == StartupAuthDecision.allowImmediateAccess) {
        setState(() => _state = _GateStatus.unlocked);
        return;
      }
      if (decision == StartupAuthDecision.offerContinueWithoutLock) {
        setState(() => _state = _GateStatus.offerSecuritySetup);
        return;
      }

      final success = await AuthService.instance.authenticate();
      if (!mounted) return;
      setState(() {
        _state = success ? _GateStatus.unlocked : _GateStatus.locked;
      });
    } finally {
      _isAuthenticating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    switch (_state) {
      case _GateStatus.unlocked:
        return widget.child;

      case _GateStatus.checking:
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(height: 16),
                Text(
                  'Se verifică securitatea...',
                  style: TextStyle(color: p.textSecondary, fontSize: 14),
                ),
              ],
            ),
          ),
        );

      case _GateStatus.offerSecuritySetup:
        return _SecurityRecommendationScreen(
          onOpenSettings: () => AuthService.instance.openSecuritySettings(),
          onContinueWithoutLock: _continueWithoutLock,
          onRecheck: _checkSecurityAndAuthenticate,
        );

      case _GateStatus.locked:
        return _LockedScreen(
          onUnlock: _triggerAuthenticate,
        );
    }
  }
}

class _AppBrandIcon extends StatelessWidget {
  const _AppBrandIcon();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/icon/app_icon.png',
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          color: p.accentSoft,
          child: Icon(Icons.lock_outline_rounded, size: 32, color: p.accent),
        ),
      ),
    );
  }
}

class _SecurityRecommendationScreen extends StatelessWidget {
  const _SecurityRecommendationScreen({
    required this.onOpenSettings,
    required this.onContinueWithoutLock,
    required this.onRecheck,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onContinueWithoutLock;
  final VoidCallback onRecheck;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _AppBrandIcon(),
              const SizedBox(height: 24),
              Text(
                'Protejează-ți bonurile',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Dispozitivul tău nu are configurată o metodă de blocare a ecranului (PIN, model, parolă, amprentă sau Face ID). Îți recomandăm să o activezi, dar poți continua și fără blocare — o poți schimba oricând din Setări.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.security_outlined, size: 19),
                  label: const Text('Deschide setările de securitate'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onContinueWithoutLock,
                  child: const Text('Continuă fără blocare'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onRecheck,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Reverifică'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockedScreen extends StatelessWidget {
  const _LockedScreen({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _AppBrandIcon(),
              const SizedBox(height: 24),
              Text(
                'Bonuri Garanție este blocată',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Confirmă identitatea cu amprenta, Face ID, PIN-ul, modelul sau parola telefonului.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onUnlock,
                  icon: const Icon(Icons.fingerprint_rounded, size: 20),
                  label: const Text('Deblochează'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
