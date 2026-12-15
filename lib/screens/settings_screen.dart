import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import 'terms_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isBusyBackup = false;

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
    setState(() => _isBusyBackup = true);
    try {
      final file = await BackupService.instance.exportBackupZip();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Backup creat: ${file.uri.pathSegments.last}'),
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

          const _SectionHeader('BACKUP'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: const Text('Exportă Backup (ZIP)'),
                  subtitle: const Text(
                    'Salvează bonurile, magazinele și pozele într-o arhivă .zip',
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
