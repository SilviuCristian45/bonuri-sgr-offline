import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/auth_service.dart';

enum _GateStatus {
  checking,
  deviceUnsecured,
  locked,
  unlocked,
}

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
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_state == _GateStatus.unlocked &&
          !AuthService.instance.isLockSuppressed) {
        _backgroundedAt = DateTime.now();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_isAuthenticating) return;

      if (AuthService.instance.consumeLockSuppression()) {
        _backgroundedAt = null;
        return;
      }

      if (_state == _GateStatus.deviceUnsecured) {
        _checkSecurityAndAuthenticate();
        return;
      }

      if (_state == _GateStatus.unlocked && _backgroundedAt != null) {
        final timeoutSeconds =
            context.read<AppProvider>().settings.lockTimeoutSeconds;
        final elapsed = DateTime.now().difference(_backgroundedAt!).inSeconds;
        _backgroundedAt = null;
        if (elapsed >= timeoutSeconds) {
          _checkSecurityAndAuthenticate();
        }
      }
    }
  }

  Future<void> _checkSecurityAndAuthenticate() async {
    if (_isAuthenticating) return;

    setState(() {
      _state = _GateStatus.checking;
    });

    final status = await AuthService.instance.checkDeviceSecurity();
    if (!mounted) return;

    if (status == DeviceSecurityStatus.unsecured) {
      setState(() {
        _state = _GateStatus.deviceUnsecured;
      });
      return;
    }

    setState(() {
      _state = _GateStatus.locked;
    });

    await _triggerAuthenticate();
  }

  Future<void> _triggerAuthenticate() async {
    if (_isAuthenticating) return;
    _isAuthenticating = true;

    try {
      final status = await AuthService.instance.checkDeviceSecurity();
      if (!mounted) return;
      if (status == DeviceSecurityStatus.unsecured) {
        setState(() {
          _state = _GateStatus.deviceUnsecured;
        });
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
    switch (_state) {
      case _GateStatus.unlocked:
        return widget.child;

      case _GateStatus.checking:
        return const Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Se verifică securitatea dispozitivului...'),
              ],
            ),
          ),
        );

      case _GateStatus.deviceUnsecured:
        return _DeviceUnsecuredScreen(
          onOpenSettings: () => AuthService.instance.openSecuritySettings(),
          onRecheck: _checkSecurityAndAuthenticate,
        );

      case _GateStatus.locked:
        return _LockedScreen(
          onUnlock: _triggerAuthenticate,
        );
    }
  }
}

class _DeviceUnsecuredScreen extends StatelessWidget {
  const _DeviceUnsecuredScreen({
    required this.onOpenSettings,
    required this.onRecheck,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onRecheck;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.gpp_bad_rounded,
                  size: 64,
                  color: colors.onErrorContainer,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Securitate obligatorie neconfigurată',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Bonurile tale SGR au valoare financiară reală. Pentru a-ți proteja datele, aplicația necesită o metodă de blocare a ecranului activă pe telefon (PIN, model, parolă, amprentă sau Face ID).',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.security_rounded),
                  label: const Text('Deschide setările de securitate'),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: onRecheck,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reverifică'),
                ),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_rounded,
                  size: 56,
                  color: colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Bonuri SGR este blocată',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Confirmă identitatea cu amprenta, Face ID, PIN-ul, modelul sau parola telefonului.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onUnlock,
                  icon: const Icon(Icons.fingerprint_rounded),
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
