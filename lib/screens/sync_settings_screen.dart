import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/app_settings_model.dart';
import '../providers/app_provider.dart';
import '../services/sync_crypto.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';

/// Ecran dedicat configurării sincronizării opționale E2EE (Zero-Knowledge).
///
/// Implicit sincronizarea este dezactivată (aplicația rămâne 100% offline).
/// Utilizatorul poate alege serverul public `bonuri.duckdns.org` sau o instanță
/// proprie self-hosted, poate genera o cheie nouă de seif sau conecta un alt telefon.
class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  late bool _useCustomServer;
  late TextEditingController _serverUrlController;
  late TextEditingController _serverKeyController;

  bool _isBusy = false;
  SyncHealthInfo? _healthInfo;
  SyncVaultStatus? _vaultStatus;

  late final AppProvider _provider;
  bool _wasSyncing = false;

  @override
  void initState() {
    super.initState();
    _provider = context.read<AppProvider>();
    final s = _provider.settings;
    _useCustomServer = s.syncServerUrl != AppSettingsModel.defaultSyncServerUrl;
    _serverUrlController = TextEditingController(text: s.syncServerUrl);
    _serverKeyController =
        TextEditingController(text: s.syncServerAccessKey ?? '');

    _wasSyncing = _provider.isSyncing;
    _provider.addListener(_onProviderChanged);

    if (s.isSyncEnabled) {
      _refreshVaultStatus();
    }
  }

  /// Reîmprospătează contorul „Pe server” când se termină o sincronizare din fundal
  /// (ex. după ștergerea / adăugarea unui bon), ca să nu rămână afișat un număr vechi.
  void _onProviderChanged() {
    final syncing = _provider.isSyncing;
    if (_wasSyncing && !syncing && mounted) {
      _refreshVaultStatus();
    }
    _wasSyncing = syncing;
  }

  @override
  void dispose() {
    _provider.removeListener(_onProviderChanged);
    _serverUrlController.dispose();
    _serverKeyController.dispose();
    super.dispose();
  }

  String get _effectiveServerUrl => _useCustomServer
      ? SyncService.normalizeServerUrl(_serverUrlController.text)
      : AppSettingsModel.defaultSyncServerUrl;

  String? get _effectiveServerKey {
    if (!_useCustomServer) return null;
    final trimmed = _serverKeyController.text.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refreshVaultStatus() async {
    final s = _provider.settings;
    if (!s.isSyncEnabled) return;
    try {
      final status = await SyncService.instance.getVaultStatus(
        serverUrl: s.syncServerUrl,
        serverAccessKey: s.syncServerAccessKey,
      );
      if (mounted) setState(() => _vaultStatus = status);
    } catch (_) {}
  }

  Future<void> _testServerConnection() async {
    final url = _effectiveServerUrl;
    if (url.isEmpty) {
      _showSnack('Introdu adresa serverului.');
      return;
    }
    setState(() => _isBusy = true);
    try {
      final info = await SyncService.instance.checkHealth(url);
      if (!mounted) return;
      setState(() => _healthInfo = info);
      _showSnack(
        'Conexiune OK (v${info.version} · limită ${info.maxVaultMb > 0 ? '${info.maxVaultMb} MB' : 'nelimitat'}).',
      );
    } on SyncException catch (e) {
      _showSnack(e.userMessage);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _createNewVault() async {
    final url = _effectiveServerUrl;
    if (url.isEmpty) {
      _showSnack('Introdu adresa serverului.');
      return;
    }

    setState(() => _isBusy = true);
    try {
      final secret = SyncCrypto.generateSyncSecret();
      final recoveryKey = SyncCrypto.encodeRecoveryKey(secret);
      final provider = context.read<AppProvider>();
      final res = await provider.enableSync(
        serverUrl: url,
        serverAccessKey: _effectiveServerKey,
        syncSecret: secret,
      );
      await _refreshVaultStatus();
      if (!mounted) return;
      await _showRecoveryKeyDialog(
        recoveryKey: recoveryKey,
        isNewlyCreated: true,
        syncSummary:
            'Sincronizare activată (${res.pushedCount} trimise, ${res.pulledCount} descărcate).',
      );
    } on SyncException catch (e) {
      _showSnack(e.userMessage);
    } catch (_) {
      _showSnack('Nu s-a putut activa sincronizarea. Verifică conexiunea.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _connectExistingVault() async {
    final url = _effectiveServerUrl;
    if (url.isEmpty) {
      _showSnack('Introdu adresa serverului.');
      return;
    }

    final keyController = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Conectează un seif existent'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Introdu cheia de sincronizare (SGR-XXXX-...) copiată de pe celălalt telefon:',
              style: TextStyle(fontSize: 13.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyController,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Cheie de sincronizare',
                hintText: 'SGR-XXXX-XXXX-...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Anulează'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(keyController.text.trim()),
            child: const Text('Conectează'),
          ),
        ],
      ),
    );
    keyController.dispose();

    if (entered == null || entered.isEmpty || !mounted) return;

    Uint8List secret;
    try {
      secret = SyncCrypto.decodeRecoveryKey(entered);
    } on FormatException catch (e) {
      _showSnack(e.message);
      return;
    }

    setState(() => _isBusy = true);
    try {
      final res = await context.read<AppProvider>().enableSync(
            serverUrl: url,
            serverAccessKey: _effectiveServerKey,
            syncSecret: secret,
          );
      await _refreshVaultStatus();
      _showSnack(
        'Seif conectat! ${res.pulledCount} bonuri descărcate, ${res.pushedCount} trimise.',
      );
    } on SyncException catch (e) {
      _showSnack(e.userMessage);
    } catch (_) {
      _showSnack('Nu s-a putut conecta seiful. Verifică cheia și conexiunea.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _syncNow() async {
    setState(() => _isBusy = true);
    try {
      final res = await context.read<AppProvider>().runSyncNow();
      await _refreshVaultStatus();
      _showSnack(
        'Sincronizare completă: ${res.pulledCount} descărcate, ${res.pushedCount} trimise.',
      );
    } on SyncException catch (e) {
      _showSnack(e.userMessage);
    } catch (_) {
      _showSnack('Sincronizarea a eșuat. Verifică conexiunea la internet.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _showMyRecoveryKey() async {
    final key = await SyncService.instance.loadRecoveryKey();
    if (!mounted) return;
    if (key == null) {
      _showSnack('Nu a fost găsită cheia locală de sincronizare.');
      return;
    }
    await _showRecoveryKeyDialog(recoveryKey: key, isNewlyCreated: false);
  }

  Future<void> _showRecoveryKeyDialog({
    required String recoveryKey,
    required bool isNewlyCreated,
    String? syncSummary,
  }) async {
    final p = context.palette;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isNewlyCreated
              ? 'Salvează cheia ta de seif'
              : 'Cheia ta de sincronizare',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncSummary != null) ...[
                Text(
                  syncSummary,
                  style: TextStyle(
                    color: p.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                'Păstrează această cheie într-un loc sigur (ex. password manager). '
                'Serverul nu are acces la ea și nu poate recupera datele dacă o pierzi.',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: BarcodeWidget(
                  barcode: Barcode.qrCode(),
                  data: recoveryKey,
                  width: 170,
                  height: 170,
                  color: Colors.black,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  recoveryKey,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: recoveryKey));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Cheia de sincronizare a fost copiată.'),
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 17),
            label: const Text('Copiază cheia'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Am salvat-o'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDisableSync() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dezactivează sincronizarea?'),
        content: const Text(
          'Aplicația va reveni la modul 100% offline. Bonurile tale locale rămân intacte pe telefon.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anulează'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Dezactivează'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AppProvider>().disableSync();
    if (mounted) {
      setState(() => _vaultStatus = null);
      _showSnack('Sincronizarea a fost dezactivată (mod 100% offline).');
    }
  }

  Future<void> _confirmDeleteRemoteVault() async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Șterge definitiv datele de pe server?'),
        content: const Text(
          'Seiful tău criptat și toate pozele criptate stocate pe server vor fi șterse definitiv, iar sincronizarea va fi dezactivată. Bonurile de pe telefon rămân intacte.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anulează'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: p.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Șterge de pe server'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await context.read<AppProvider>().deleteRemoteSyncVault();
      if (mounted) {
        setState(() => _vaultStatus = null);
        _showSnack('Datele de pe server au fost șterse definitiv.');
      }
    } on SyncException catch (e) {
      _showSnack(e.userMessage);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final s = provider.settings;
    final p = context.palette;
    final busy = _isBusy || provider.isSyncing;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sincronizare (opțional)'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // Card status & garanție Zero-Knowledge
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: s.isSyncEnabled ? p.accentSoft : p.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: s.isSyncEnabled
                      ? p.accent.withValues(alpha: 0.4)
                      : p.border,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        s.isSyncEnabled
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_off_outlined,
                        color: s.isSyncEnabled ? p.accent : p.textSecondary,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          s.isSyncEnabled
                              ? 'Sincronizare E2EE activă'
                              : 'Dezactivată (100% offline)',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s.isSyncEnabled
                        ? 'Server: ${s.syncServerUrl}\n'
                            '${s.lastSyncAt != null ? 'Ultima sincronizare: ${DateFormat('dd.MM.yyyy, HH:mm').format(s.lastSyncAt!)}' : 'Încă nesincronizat'}'
                        : 'Implicit, aplicația nu trimite niciun fel de date pe internet. '
                            'Opțional, poți activa sincronizarea criptată end-to-end (AES-256-GCM) '
                            'pentru a-ți păstra bonurile între telefoane, fără cont și fără email.',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  if (s.isSyncEnabled && _vaultStatus != null) ...[
                    const SizedBox(height: 10),
                    Divider(color: p.border, height: 1),
                    const SizedBox(height: 10),
                    Text(
                      'Pe server: ${_vaultStatus!.voucherCount} bonuri'
                      '${(_vaultStatus!.deletedCount ?? 0) > 0 ? ' (+${_vaultStatus!.deletedCount} șterse)' : ''} · '
                      '${_vaultStatus!.blobCount} poze · '
                      '${_formatBytes(_vaultStatus!.usedBytes)}'
                      '${_vaultStatus!.maxBytes > 0 ? ' / ${_formatBytes(_vaultStatus!.maxBytes)}' : ''}',
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            if (s.isSyncEnabled) ...[
              SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed: busy ? null : _syncNow,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 20),
                  label: Text(busy ? 'Se sincronizează...' : 'Sincronizează acum'),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.qr_code_2_rounded),
                      title: const Text('Arată cheia mea de seif (QR & Text)'),
                      subtitle: const Text(
                        'Folosește cheia pentru a conecta un al doilea telefon',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                      onTap: busy ? null : _showMyRecoveryKey,
                    ),
                    Divider(color: p.border, height: 1),
                    ListTile(
                      leading: const Icon(Icons.cloud_off_outlined),
                      title: const Text('Dezactivează sincronizarea'),
                      subtitle: const Text(
                        'Revine la modul 100% offline (datele locale rămân)',
                      ),
                      onTap: busy ? null : _confirmDisableSync,
                    ),
                    Divider(color: p.border, height: 1),
                    ListTile(
                      leading: Icon(Icons.delete_forever_outlined, color: p.danger),
                      title: Text(
                        'Șterge definitiv datele de pe server',
                        style: TextStyle(
                          color: p.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Elimină complet seiful criptat de pe server',
                      ),
                      onTap: busy ? null : _confirmDeleteRemoteVault,
                    ),
                  ],
                ),
              ),
            ] else ...[
              Text(
                'SERVER DE SINCRONIZARE',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: false,
                            label: Text('bonuri.duckdns.org'),
                            icon: Icon(Icons.public_rounded, size: 16),
                          ),
                          ButtonSegment(
                            value: true,
                            label: Text('Server propriu'),
                            icon: Icon(Icons.dns_outlined, size: 16),
                          ),
                        ],
                        selected: {_useCustomServer},
                        onSelectionChanged: (sel) {
                          setState(() {
                            _useCustomServer = sel.first;
                            _healthInfo = null;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      if (!_useCustomServer)
                        Text(
                          'Server comunitar gratuit găzduit la https://bonuri.duckdns.org '
                          '(zero-knowledge E2EE: datele sunt criptate pe telefon cu cheia ta).',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        )
                      else ...[
                        TextField(
                          controller: _serverUrlController,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'URL server propriu',
                            hintText: 'https://sync.domeniul-tau.ro',
                            prefixIcon: Icon(Icons.link_rounded),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _serverKeyController,
                          decoration: const InputDecoration(
                            labelText: 'X-Server-Key (opțional)',
                            hintText: 'Doar dacă serverul tău cere cheie de acces',
                            prefixIcon: Icon(Icons.vpn_key_outlined),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: busy ? null : _testServerConnection,
                            icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                            label: const Text('Testează conexiunea'),
                          ),
                          if (_healthInfo != null) ...[
                            const SizedBox(width: 8),
                            Icon(Icons.check_circle_rounded,
                                size: 16, color: p.accent),
                            const SizedBox(width: 4),
                            Text(
                              'Online',
                              style: TextStyle(
                                color: p.accent,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: FilledButton.icon(
                  onPressed: busy ? null : _createNewVault,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.enhanced_encryption_outlined, size: 19),
                  label: const Text('Activează & creează seif nou'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: busy ? null : _connectExistingVault,
                  icon: const Icon(Icons.key_outlined, size: 19),
                  label: const Text('Am deja o cheie — conectează seif'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
