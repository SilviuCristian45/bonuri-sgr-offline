import 'dart:io';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/sgr_voucher.dart';
import '../providers/app_provider.dart';
import 'voucher_form_screen.dart';

class VoucherDetailScreen extends StatefulWidget {
  const VoucherDetailScreen({super.key, required this.voucherId});

  final String voucherId;

  @override
  State<VoucherDetailScreen> createState() => _VoucherDetailScreenState();
}

class _VoucherDetailScreenState extends State<VoucherDetailScreen> {
  bool _maxBrightnessActive = false;
  late List<String> _sessionVoucherIds;
  late PageController _pageController;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();

    final provider = context.read<AppProvider>();
    final initialVoucher = provider.allVouchers
        .where((v) => v.id == widget.voucherId)
        .firstOrNull;

    if (initialVoucher != null && initialVoucher.isActive) {
      final sameStoreActive =
          provider.activeVouchersForStore(initialVoucher.storeName);
      _sessionVoucherIds = sameStoreActive.map((v) => v.id).toList();
      if (!_sessionVoucherIds.contains(widget.voucherId)) {
        _sessionVoucherIds.insert(0, widget.voucherId);
      }
      _currentIndex = _sessionVoucherIds.indexOf(widget.voucherId);
      if (_currentIndex < 0) _currentIndex = 0;
    } else {
      _sessionVoucherIds = [widget.voucherId];
      _currentIndex = 0;
    }

    _pageController = PageController(initialPage: _currentIndex);

    _enableWakelock();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final autoMax = context.read<AppProvider>().settings.autoMaxBrightness;
      if (autoMax) {
        _setMaxBrightness(true);
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _disableWakelock();
    if (_maxBrightnessActive) {
      ScreenBrightness.instance.resetApplicationScreenBrightness();
    }
    super.dispose();
  }

  Future<void> _enableWakelock() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  Future<void> _disableWakelock() async {
    try {
      await WakelockPlus.disable();
    } catch (_) {}
  }

  Future<void> _setMaxBrightness(bool enable) async {
    try {
      if (enable) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(1.0);
      } else {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
      }
      if (mounted) {
        setState(() => _maxBrightnessActive = enable);
      }
    } catch (_) {}
  }

  Barcode _resolveBarcode(String type, String value) {
    switch (type.toLowerCase()) {
      case 'ean13':
        if (RegExp(r'^\d{13}$').hasMatch(value)) return Barcode.ean13();
        return Barcode.code128();
      case 'ean8':
        if (RegExp(r'^\d{8}$').hasMatch(value)) return Barcode.ean8();
        return Barcode.code128();
      case 'itf':
        if (RegExp(r'^\d+$').hasMatch(value) && value.length.isEven) {
          return Barcode.itf();
        }
        return Barcode.code128();
      case 'code39':
        return Barcode.code39();
      case 'qr':
        return Barcode.qrCode();
      default:
        return Barcode.code128();
    }
  }

  void _openFullImage(String path) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5.0,
                child: Image.file(File(path)),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: IconButton.filled(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(SgrVoucher voucher) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Șterge bonul SGR?'),
        content: Text(
          'Bonul de ${voucher.amount.toStringAsFixed(2).replaceAll('.', ',')} RON de la ${voucher.storeName} și imaginea asociată vor fi șterse definitiv.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Anulează'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Șterge'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await context.read<AppProvider>().deleteVoucher(voucher);
    if (!mounted) return;

    setState(() {
      _sessionVoucherIds.remove(voucher.id);
      if (_currentIndex >= _sessionVoucherIds.length &&
          _sessionVoucherIds.isNotEmpty) {
        _currentIndex = _sessionVoucherIds.length - 1;
      }
    });

    if (_sessionVoucherIds.isEmpty) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _toggleUsed(AppProvider provider, SgrVoucher voucher) async {
    final markAsUsed = !voucher.isUsed;
    await provider.markVoucherUsed(voucher, used: markAsUsed);
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        content: Text(
          markAsUsed
              ? 'Bon marcat ca folosit. Notificările au fost anulate.'
              : 'Bon reactivat.',
        ),
        action: markAsUsed
            ? SnackBarAction(
                label: 'Anulează',
                onPressed: () {
                  provider.markVoucherUsed(voucher, used: false);
                },
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final voucherMap = {for (final v in provider.allVouchers) v.id: v};
    final visibleVouchers = _sessionVoucherIds
        .map((id) => voucherMap[id])
        .whereType<SgrVoucher>()
        .toList();

    if (visibleVouchers.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalii bon')),
        body: const Center(child: Text('Bonul nu a fost găsit.')),
      );
    }

    final safeIndex = _currentIndex.clamp(0, visibleVouchers.length - 1);
    final currentVoucher = visibleVouchers[safeIndex];
    final hasMultiple = visibleVouchers.length > 1;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Flexible(
              child: Text(
                currentVoucher.storeName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hasMultiple) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${safeIndex + 1} / ${visibleVouchers.length}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Editează',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      VoucherFormScreen(existingVoucher: currentVoucher),
                ),
              );
            },
            icon: const Icon(Icons.edit_rounded),
          ),
          IconButton(
            tooltip: 'Șterge',
            onPressed: () => _confirmDelete(currentVoucher),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          if (hasMultiple)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: safeIndex > 0
                        ? () => _pageController.previousPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOut,
                            )
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    'Glisează între bonurile ${currentVoucher.storeName}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: safeIndex < visibleVouchers.length - 1
                        ? () => _pageController.nextPage(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOut,
                            )
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: visibleVouchers.length,
              onPageChanged: (index) {
                setState(() => _currentIndex = index);
              },
              itemBuilder: (ctx, idx) =>
                  _buildVoucherPage(ctx, provider, visibleVouchers[idx]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherPage(
    BuildContext context,
    AppProvider provider,
    SgrVoucher voucher,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');
    final hasImage =
        voucher.imagePath != null && File(voucher.imagePath!).existsSync();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Card principal Mod Casă de Marcat
        Card(
          color: Colors.white,
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            voucher.storeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.black87,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            voucher.isUsed
                                ? 'Bon deja folosit'
                                : (voucher.isExpired
                                    ? 'Bon expirat'
                                    : 'Mod Casă de Marcat • Ecran activ'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '$amountStr RON',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                if (voucher.barcodeValue.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 20,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.black12),
                    ),
                    child: BarcodeWidget(
                      barcode: _resolveBarcode(
                        voucher.barcodeType,
                        voucher.barcodeValue,
                      ),
                      data: voucher.barcodeValue,
                      width: double.infinity,
                      height: voucher.barcodeType == 'qr' ? 180 : 110,
                      color: Colors.black,
                      backgroundColor: Colors.white,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.5,
                      ),
                      errorBuilder: (_, _) => Center(
                        child: SelectableText(
                          voucher.barcodeValue,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: voucher.barcodeValue),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          behavior: SnackBarBehavior.floating,
                          content: Text('Codul de bare a fost copiat.'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copiază codul'),
                  ),
                ] else ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Column(
                      children: [
                        Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 36,
                          color: Colors.black45,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Fără cod de bare salvat.\nPoți arăta poza originală a bonului mai jos.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Comutator luminozitate maximă
        Card(
          child: SwitchListTile(
            secondary: Icon(
              _maxBrightnessActive
                  ? Icons.brightness_high_rounded
                  : Icons.brightness_medium_rounded,
              color: colors.primary,
            ),
            title: const Text('Luminozitate maximă la casă'),
            subtitle: const Text(
              'Ecranul rămâne aprins și revine la normal la ieșire',
            ),
            value: _maxBrightnessActive,
            onChanged: _setMaxBrightness,
          ),
        ),
        const SizedBox(height: 12),

        // Buton principal Marchează ca folosit / Reactivează
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            onPressed: () => _toggleUsed(provider, voucher),
            style: FilledButton.styleFrom(
              backgroundColor:
                  voucher.isUsed ? colors.secondary : colors.primary,
            ),
            icon: Icon(
              voucher.isUsed
                  ? Icons.undo_rounded
                  : Icons.check_circle_rounded,
            ),
            label: Text(
              voucher.isUsed
                  ? 'Reactivează bonul (nefolosit)'
                  : 'Marchează ca folosit',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Detalii bon
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _DetailRow(
                  icon: Icons.calendar_today_rounded,
                  label: 'Data emiterii',
                  value: dateFmt.format(voucher.issueDate),
                ),
                const Divider(height: 20),
                _DetailRow(
                  icon: Icons.event_available_rounded,
                  label: 'Data expirării',
                  value: dateFmt.format(voucher.expiryDate),
                ),
                if (voucher.isUsed && voucher.usedAt != null) ...[
                  const Divider(height: 20),
                  _DetailRow(
                    icon: Icons.check_circle_outline_rounded,
                    label: 'Folosit la',
                    value: dateFmt.format(voucher.usedAt!),
                  ),
                ],
                if (voucher.notes != null && voucher.notes!.isNotEmpty) ...[
                  const Divider(height: 20),
                  _DetailRow(
                    icon: Icons.notes_rounded,
                    label: 'Notițe',
                    value: voucher.notes!,
                  ),
                ],
              ],
            ),
          ),
        ),

        if (hasImage) ...[
          const SizedBox(height: 16),
          Text(
            'Poza originală a bonului (apasă pentru zoom)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => _openFullImage(voucher.imagePath!),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Image.file(
                    File(voucher.imagePath!),
                    width: double.infinity,
                    height: 220,
                    fit: BoxFit.cover,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.zoom_in_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'Mărește',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Icon(icon, size: 20, color: colors.primary),
        const SizedBox(width: 12),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}
