import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import 'sync_settings_screen.dart';
import 'terms_screen.dart';
import 'trash_screen.dart';

/// Ecranul de configurare al aplicației: Aspect, Securitate, Notificări, Backup ZIP și Informații.
///
/// Include dialogurile locale pentru:
/// - export backup ZIP necriptat sau protejat cu parolă AES-256 (`_ExportBackupDialog`);
/// - decriptarea și verificarea parolei la import (`_DecryptBackupDialog`);
/// - acces către coșul de gunoi (`TrashScreen`) și Termeni și condiții (`TermsScreen`).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isBusyBackup = false;
  late final _packageInfo = PackageInfo.fromPlatform();

  static const _timeoutOptions = <int, String>{
    0: 'Imediat la revenirea în aplicație',
    30: 'După 30 de secunde',
    60: 'După 1 minut',
    300: 'După 5 minute',
  };

  Future<void> _pickNotificationTime() async {
    final provider = context.read<AppProvider>();
    final current = TimeOfDay(
      hour: provider.settings.notificationHour,
      minute: provider.settings.notificationMinute,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
    );
    if (picked == null || !mounted) return;

    await provider.updateSettings(
      provider.settings.copyWith(
        notificationHour: picked.hour,
        notificationMinute: picked.minute,
      ),
      rescheduleNotifications: true,
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ora notificărilor a fost actualizată și reprogramată.'),
        ),
      );
    }
  }

  Future<void> _exportBackup() async {
    final choice = await showDialog<_ExportBackupChoice>(
      context: context,
      builder: (_) => const _ExportBackupDialog(),
    );
    if (choice == null || !mounted) return;

    setState(() => _isBusyBackup = true);
    try {
      final file = await BackupService.instance.exportBackupZip(
        password: choice.password,
      );
      if (!mounted) return;
      await context.read<AppProvider>().recordBackupCompleted();
      if (!mounted) return;
      final isEncrypted =
          choice.password != null && choice.password!.isNotEmpty;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEncrypted
                ? 'Backup criptat creat: ${file.uri.pathSegments.last}'
                : 'Backup creat: ${file.uri.pathSegments.last}',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nu s-a putut crea arhiva de backup. Încearcă din nou.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isBusyBackup = false);
    }
  }

  Future<void> _importBackup() async {
    final zipPath = await BackupService.instance.pickBackupZipPath();
    if (zipPath == null || !mounted) return;

    bool isEncrypted;
    try {
      isEncrypted = await BackupService.instance.isBackupFileEncrypted(zipPath);
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
      return;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Fișierul selectat nu este o arhivă ZIP validă.'),
        ),
      );
      return;
    }

    if (!mounted) return;

    String? password;
    if (isEncrypted) {
      password = await showDialog<String>(
        context: context,
        builder: (_) => _DecryptBackupDialog(zipPath: zipPath),
      );
      if (password == null || !mounted) return;
    }

    final mode = await showDialog<BackupRestoreMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mod restaurare backup'),
        content: const Text(
          'Alege cum dorești să imporți bonurile din arhiva ZIP selectată:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Anulează'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(BackupRestoreMode.replace),
            child: const Text('Suprascriere completă'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(BackupRestoreMode.merge),
            child: const Text('Îmbinare fără duplicate'),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;

    setState(() => _isBusyBackup = true);
    try {
      final provider = context.read<AppProvider>();
      final result = await BackupService.instance.importBackupZip(
        zipPath: zipPath,
        mode: mode,
        settings: provider.settings,
        password: password,
      );
      await provider.reloadData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restaurare reușită: ${result.importedCount} bonuri importate, '
            '${result.skippedDuplicates} duplicate omise, '
            '${result.restoredImagesCount} imagini restaurate.',
          ),
        ),
      );
    } on BackupPasswordException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.userMessage)),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fișierul selectat nu este un backup valid.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isBusyBackup = false);
    }
  }

  Future<void> _toggleAppLock(bool enable) async {
    final provider = context.read<AppProvider>();
    if (!enable) {
      await provider.setAppLockEnabled(false);
      return;
    }

    final status = await AuthService.instance.checkDeviceSecurity();
    if (!mounted) return;

    if (status == DeviceSecurityStatus.unsecured) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Securitate telefon neconfigurată'),
          content: const Text(
            'Pentru a activa blocarea aplicației, configurează mai întâi un PIN, un model, o parolă, amprentă sau Face ID în setările telefonului.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Mai târziu'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                AuthService.instance.openSecuritySettings();
              },
              icon: const Icon(Icons.security_outlined, size: 18),
              label: const Text('Deschide setările'),
            ),
          ],
        ),
      );
      return;
    }

    await provider.setAppLockEnabled(true);
  }

  void _quickToggleTheme(AppProvider provider) {
    final isCurrentlyDark = Theme.of(context).brightness == Brightness.dark;
    provider.setThemeMode(isCurrentlyDark ? ThemeMode.light : ThemeMode.dark);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final s = provider.settings;
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final timeFormatted =
        '${s.notificationHour.toString().padLeft(2, '0')}:${s.notificationMinute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setări'),
        actions: [
          IconButton(
            tooltip: isDark ? 'Comută la tema luminoasă' : 'Comută la tema întunecată',
            onPressed: () => _quickToggleTheme(provider),
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const _SectionHeader('ASPECT'),
          Card(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text('Sistem'),
                          icon: Icon(Icons.brightness_auto_outlined, size: 17),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Luminos'),
                          icon: Icon(Icons.light_mode_outlined, size: 17),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Întunecat'),
                          icon: Icon(Icons.dark_mode_outlined, size: 17),
                        ),
                      ],
                      selected: {s.themeMode},
                      onSelectionChanged: (sel) {
                        provider.setThemeMode(sel.first);
                      },
                    ),
                  ),
                ),
                Divider(color: p.border, height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.brightness_high_outlined),
                  title: const Text('Luminozitate maximă la casă'),
                  subtitle: const Text(
                    'Crește automat luminozitatea la afișarea codului de bare',
                  ),
                  value: s.autoMaxBrightness,
                  onChanged: (v) =>
                      provider.updateSettings(s.copyWith(autoMaxBrightness: v)),
                ),
              ],
            ),
          ),

          const _SectionHeader('SECURITATE'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: const Text('Blocare aplicație'),
                  subtitle: Text(
                    s.isAppLockEnabled
                        ? 'Amprentă, Face ID sau PIN-ul telefonului'
                        : 'Dezactivată — deschidere directă',
                  ),
                  value: s.isAppLockEnabled,
                  onChanged: _toggleAppLock,
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  enabled: s.isAppLockEnabled,
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Re-blocare după background'),
                  subtitle: Text(
                    _timeoutOptions[s.lockTimeoutSeconds] ??
                        'După 30 de secunde',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () async {
                    final selected = await showDialog<int>(
                      context: context,
                      builder: (ctx) => SimpleDialog(
                        title: const Text('Timp de re-blocare'),
                        children: _timeoutOptions.entries
                            .map(
                              (e) => SimpleDialogOption(
                                onPressed: () => Navigator.of(ctx).pop(e.key),
                                child: Row(
                                  children: [
                                    Icon(
                                      s.lockTimeoutSeconds == e.key
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_off,
                                      size: 20,
                                      color: s.lockTimeoutSeconds == e.key
                                          ? p.accent
                                          : p.textSecondary,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(child: Text(e.value)),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    );
                    if (selected != null) {
                      await provider.updateSettings(
                        s.copyWith(lockTimeoutSeconds: selected),
                      );
                    }
                  },
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: const Icon(Icons.security_outlined),
                  title: const Text('Setări securitate telefon'),
                  subtitle: const Text('Configurează PIN, amprentă sau Face ID'),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 17),
                  onTap: () => AuthService.instance.openSecuritySettings(),
                ),
              ],
            ),
          ),

          const _SectionHeader('NOTIFICĂRI'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.access_time_rounded),
                  title: const Text('Ora notificărilor'),
                  subtitle: Text(
                    'Livrare la ora $timeFormatted',
                    style: const TextStyle(
                      fontFeatures: AppTheme.tabularFigures,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: _pickNotificationTime,
                ),
                Divider(color: p.border, height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_none_rounded),
                  title: const Text('Cu 30 de zile înainte'),
                  value: s.notify30Days,
                  onChanged: (v) => provider.updateSettings(
                    s.copyWith(notify30Days: v),
                    rescheduleNotifications: true,
                  ),
                ),
                Divider(color: p.border, height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_none_rounded),
                  title: const Text('Cu 7 zile înainte'),
                  value: s.notify7Days,
                  onChanged: (v) => provider.updateSettings(
                    s.copyWith(notify7Days: v),
                    rescheduleNotifications: true,
                  ),
                ),
                Divider(color: p.border, height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_none_rounded),
                  title: const Text('Cu 1 zi înainte'),
                  value: s.notify1Day,
                  onChanged: (v) => provider.updateSettings(
                    s.copyWith(notify1Day: v),
                    rescheduleNotifications: true,
                  ),
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: Icon(Icons.send_outlined, color: p.accent),
                  title: Text(
                    'Testează notificarea',
                    style: TextStyle(
                      color: p.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    await NotificationService.instance.showTestNotification();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Notificarea de test a fost trimisă.'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const _SectionHeader('SINCRONIZARE (OPȚIONAL)'),
          Card(
            child: ListTile(
              leading: Icon(
                s.isSyncEnabled
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                color: s.isSyncEnabled ? p.accent : p.textSecondary,
              ),
              title: const Text('Sincronizare criptată (E2EE)'),
              subtitle: Text(
                s.isSyncEnabled
                    ? 'Activă · ${s.syncServerUrl.replaceFirst('https://', '')}'
                    : 'Dezactivată implicit (100% offline) · opțional bonuri.duckdns.org',
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SyncSettingsScreen(),
                  ),
                );
              },
            ),
          ),

          const _SectionHeader('BACKUP'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(
                    s.lastBackupAt != null
                        ? Icons.verified_user_outlined
                        : Icons.info_outline_rounded,
                    color: provider.shouldRemindBackup ? p.warning : p.accent,
                  ),
                  title: Text(
                    s.lastBackupAt != null
                        ? 'Ultimul backup: ${DateFormat('dd.MM.yyyy, HH:mm').format(s.lastBackupAt!)}'
                        : 'Niciun backup exportat încă',
                  ),
                  subtitle: Text(
                    s.vouchersAddedSinceBackup > 0
                        ? '${s.vouchersAddedSinceBackup} ${s.vouchersAddedSinceBackup == 1 ? 'bon nou adăugat' : 'bonuri noi adăugate'} de la ultimul backup'
                        : 'Toate bonurile tale sunt sincronizate în ultimul backup.',
                  ),
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: const Text('Exportă Backup (ZIP)'),
                  subtitle: const Text(
                    'Salvează bonurile, magazinele și pozele (.zip, opțional cu parolă)',
                  ),
                  trailing: _isBusyBackup
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share_rounded, size: 19),
                  enabled: !_isBusyBackup,
                  onTap: _exportBackup,
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: const Icon(Icons.unarchive_outlined),
                  title: const Text('Importă / Restaurează (ZIP)'),
                  subtitle: const Text(
                    'Îmbină fără duplicate sau suprascrie complet datele',
                  ),
                  trailing: const Icon(Icons.folder_open_outlined, size: 19),
                  enabled: !_isBusyBackup,
                  onTap: _importBackup,
                ),
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded),
                  title: const Text('Șterse recent'),
                  subtitle: Text(
                    provider.deletedCount == 0
                        ? 'Niciun bon în coșul de gunoi (păstrare 7 zile)'
                        : '${provider.deletedCount} ${provider.deletedCount == 1 ? 'bon' : 'bonuri'} recuperabile (7 zile)',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TrashScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const _SectionHeader('INFORMAȚII'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Termeni și condiții'),
                  subtitle: const Text(
                    'Aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale.',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TermsScreen(),
                      ),
                    );
                  },
                ),
                Divider(color: p.border, height: 1),
                const ListTile(
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('Despre Bonuri Garanție'),
                  subtitle: Text(
                    'Aplicație independentă, 100% locală (offline), fără conturi și fără reclame.',
                  ),
                ),
                Divider(color: p.border, height: 1),
                FutureBuilder<PackageInfo>(
                  future: _packageInfo,
                  builder: (context, snapshot) {
                    final info = snapshot.data;
                    final String label;
                    if (info == null) {
                      label = snapshot.hasError ? 'Indisponibilă' : 'Se încarcă…';
                    } else if (info.buildNumber.isEmpty) {
                      label = info.version;
                    } else {
                      label = '${info.version} (build ${info.buildNumber})';
                    }
                    return ListTile(
                      leading: const Icon(Icons.tag_rounded),
                      title: const Text('Versiunea aplicației'),
                      subtitle: Text(label),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Text(
        title,
        style: TextStyle(
          color: p.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.9,
        ),
      ),
    );
  }
}

class _ExportBackupChoice {
  const _ExportBackupChoice({this.password});

  final String? password;
}

class _ExportBackupDialog extends StatefulWidget {
  const _ExportBackupDialog();

  @override
  State<_ExportBackupDialog> createState() => _ExportBackupDialogState();
}

class _ExportBackupDialogState extends State<_ExportBackupDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  bool _encryptWithPassword = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_encryptWithPassword && !_formKey.currentState!.validate()) {
      return;
    }
    Navigator.of(context).pop(
      _ExportBackupChoice(
        password: _encryptWithPassword ? _passwordController.text : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      title: const Text('Exportă Backup (ZIP)'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Poți exporta arhiva direct sau o poți proteja opțional cu o parolă (criptare AES-256).',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Protejează cu parolă'),
                subtitle: const Text('Criptare standard ZIP AES-256'),
                value: _encryptWithPassword,
                onChanged: (v) {
                  setState(() => _encryptWithPassword = v);
                },
              ),
              if (_encryptWithPassword) ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Parolă backup',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (val) {
                    if (val == null || val.length < 4) {
                      return 'Introdu cel puțin 4 caractere';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmController,
                  obscureText: _obscureConfirm,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: 'Confirmă parola',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscureConfirm = !_obscureConfirm),
                      icon: Icon(
                        _obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (val) {
                    if (val != _passwordController.text) {
                      return 'Parolele nu coincid';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
                Text(
                  'Reține parola! Aplicația este 100% offline și nu o poate recupera dacă o uiți.',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anulează'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: Icon(
            _encryptWithPassword
                ? Icons.enhanced_encryption_outlined
                : Icons.archive_outlined,
            size: 18,
          ),
          label: Text(_encryptWithPassword ? 'Exportă criptat' : 'Exportă'),
        ),
      ],
    );
  }
}

class _DecryptBackupDialog extends StatefulWidget {
  const _DecryptBackupDialog({required this.zipPath});

  final String zipPath;

  @override
  State<_DecryptBackupDialog> createState() => _DecryptBackupDialogState();
}

class _DecryptBackupDialogState extends State<_DecryptBackupDialog> {
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isChecking = false;
  String? _errorText;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _verifyAndContinue() async {
    final password = _passwordController.text;
    if (password.isEmpty) {
      setState(() => _errorText = 'Introdu parola backup-ului.');
      return;
    }

    setState(() {
      _isChecking = true;
      _errorText = null;
    });

    try {
      await BackupService.instance.verifyBackupPassword(
        zipPath: widget.zipPath,
        password: password,
      );
      if (!mounted) return;
      Navigator.of(context).pop(password);
    } on BackupPasswordException catch (e) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _errorText = e.userMessage;
      });
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isChecking = false;
        _errorText = 'Nu s-a putut decripta arhiva. Încearcă din nou.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      title: const Text('Backup protejat cu parolă'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Introdu parola folosită la crearea acestei arhive pentru a o decripta.',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            autofocus: true,
            enabled: !_isChecking,
            onSubmitted: (_) => _verifyAndContinue(),
            decoration: InputDecoration(
              labelText: 'Parolă',
              errorText: _errorText,
              prefixIcon: const Icon(Icons.lock_open_rounded),
              suffixIcon: IconButton(
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isChecking ? null : () => Navigator.of(context).pop(),
          child: const Text('Anulează'),
        ),
        FilledButton.icon(
          onPressed: _isChecking ? null : _verifyAndContinue,
          icon: _isChecking
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.lock_open_rounded, size: 18),
          label: const Text('Deblochează'),
        ),
      ],
    );
  }
}
