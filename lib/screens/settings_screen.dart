import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/auth_service.dart';
import '../services/backup_service.dart';
import '../services/notification_service.dart';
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
          behavior: SnackBarBehavior.floating,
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
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(e.message),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            'Fișierul selectat nu este un backup valid Bonuri SGR.',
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
              icon: const Icon(Icons.security_rounded, size: 18),
              label: const Text('Deschide setările'),
            ),
          ],
        ),
      );
      return;
    }

    await provider.setAppLockEnabled(true);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final s = provider.settings;
    final timeFormatted =
        '${s.notificationHour.toString().padLeft(2, '0')}:${s.notificationMinute.toString().padLeft(2, '0')}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setări'),
      ),
      body: ListView(
        children: [
          const _SectionHeader('Securitate'),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint_rounded),
            title: const Text('Blocare aplicație (Amprentă / PIN telefon)'),
            subtitle: Text(
              s.isAppLockEnabled
                  ? 'Solicită autentificare la deschidere și revenire'
                  : 'Dezactivată — aplicația se deschide direct',
            ),
            value: s.isAppLockEnabled,
            onChanged: _toggleAppLock,
          ),
          ListTile(
            enabled: s.isAppLockEnabled,
            leading: const Icon(Icons.timer_rounded),
            title: const Text('Re-blocare după ieșirea în background'),
            subtitle: Text(_timeoutOptions[s.lockTimeoutSeconds] ?? 'După 30 de secunde'),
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
          ListTile(
            leading: const Icon(Icons.security_rounded),
            title: const Text('Setări securitate telefon'),
            subtitle: const Text('Deschide setările PIN / amprentă / Face ID'),
            trailing: const Icon(Icons.open_in_new_rounded, size: 18),
            onTap: () => AuthService.instance.openSecuritySettings(),
          ),
          const Divider(),

          const _SectionHeader('Notificări expirare'),
          ListTile(
            leading: const Icon(Icons.access_time_rounded),
            title: const Text('Ora notificărilor'),
            subtitle: Text('Notificările vor fi livrate la ora $timeFormatted'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _pickNotificationTime,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('Cu 30 de zile înainte de expirare'),
            value: s.notify30Days,
            onChanged: (v) => provider.updateSettings(
              s.copyWith(notify30Days: v),
              rescheduleNotifications: true,
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('Cu 7 zile înainte de expirare'),
            value: s.notify7Days,
            onChanged: (v) => provider.updateSettings(
              s.copyWith(notify7Days: v),
              rescheduleNotifications: true,
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: const Text('Cu 1 zi înainte de expirare'),
            value: s.notify1Day,
            onChanged: (v) => provider.updateSettings(
              s.copyWith(notify1Day: v),
              rescheduleNotifications: true,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: OutlinedButton.icon(
              onPressed: () async {
                await NotificationService.instance.showTestNotification();
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Notificarea de test a fost trimisă.'),
                  ),
                );
              },
              icon: const Icon(Icons.send_rounded),
              label: const Text('Testează notificarea'),
            ),
          ),
          const Divider(),

          const _SectionHeader('Backup & Restaurare (Local ZIP)'),
          ListTile(
            leading: const Icon(Icons.archive_rounded),
            title: const Text('Exportă Backup (ZIP)'),
            subtitle: const Text(
              'Salvează toate bonurile, magazinele și imaginile într-o arhivă .zip',
            ),
            trailing: _isBusyBackup
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded),
            enabled: !_isBusyBackup,
            onTap: _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.unarchive_rounded),
            title: const Text('Importă / Restaurează Backup (ZIP)'),
            subtitle: const Text(
              'Îmbină fără duplicate sau suprascrie complet datele din backup',
            ),
            trailing: const Icon(Icons.folder_open_rounded),
            enabled: !_isBusyBackup,
            onTap: _importBackup,
          ),
          const Divider(),

          const _SectionHeader('Casă de marcat & Aspect'),
          SwitchListTile(
            secondary: const Icon(Icons.brightness_high_rounded),
            title: const Text('Luminozitate maximă automată la casă'),
            subtitle: const Text(
              'Crește automat luminozitatea când deschizi codul de bare al unui bon',
            ),
            value: s.autoMaxBrightness,
            onChanged: (v) =>
                provider.updateSettings(s.copyWith(autoMaxBrightness: v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('Sistem'),
                  icon: Icon(Icons.brightness_auto_rounded),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('Luminos'),
                  icon: Icon(Icons.light_mode_rounded),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('Întunecat'),
                  icon: Icon(Icons.dark_mode_rounded),
                ),
              ],
              selected: {s.themeMode},
              onSelectionChanged: (sel) {
                provider.updateSettings(s.copyWith(themeMode: sel.first));
              },
            ),
          ),
          const Divider(),

          const _SectionHeader('Informații & Legal'),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Termeni și condiții'),
            subtitle: const Text(
              'Aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale.',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TermsScreen(),
                ),
              );
            },
          ),
          const ListTile(
            leading: Icon(Icons.info_outline_rounded),
            title: Text('Despre Bonuri Garanție'),
            subtitle: Text(
              'Aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale. 100% locală (offline).',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
