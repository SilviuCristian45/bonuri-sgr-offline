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
import '../services/voucher_share_service.dart';
import '../theme/app_theme.dart';
import 'voucher_form_screen.dart';

/// Ecranul „Mod Casă de Marcat” (Wallet Pass) pentru prezentarea codurilor de bare la scanare.
///
/// Funcționalități cheie:
/// - **Sesiune multi-bon (`PageView`)**: încarcă automat toate bonurile active ale aceluiași magazin
///   sau o selecție personalizată venită din Calculatorul de sumă ([customSessionVoucherIds]);
/// - **Avans automat**: la „Marchează ca folosit”, trece automat la următorul bon activ și
///   afișează progresul sesiunii (sumă scăzută + bonuri rămase) cu acțiune Undo;
/// - **Hardware la casă**: activează `WakelockPlus` pe toată durata ecranului și crește luminozitatea
///   la 100% (dacă `autoMaxBrightness` este activ), resetând ambele în `dispose()`;
/// - **Contrast maxim**: zona codului de bare este mereu pe fundal `#FFFFFF` (inclusiv în Dark Mode),
///   cu toggle spre poza originală a bonului, mod fullscreen Landscape (`_FullscreenBarcodeScreen`)
///   și partajare ca imagine PNG curată (`VoucherShareService`).
class VoucherDetailScreen extends StatefulWidget {
  const VoucherDetailScreen({
    super.key,
    required this.voucherId,
    this.customSessionVoucherIds,
    this.sessionBannerLabel,
  });

  final String voucherId;
  final List<String>? customSessionVoucherIds;
  final String? sessionBannerLabel;

  @override
  State<VoucherDetailScreen> createState() => _VoucherDetailScreenState();
}

class _VoucherDetailScreenState extends State<VoucherDetailScreen> {
  bool _maxBrightnessActive = false;
  bool _isSharing = false;
  final Map<String, bool> _showOriginalPhotoById = {};
  late List<String> _sessionVoucherIds;
  late PageController _pageController;
  int _currentIndex = 0;
  double _sessionRecoveredAmount = 0.0;
  int _sessionUsedCount = 0;

  @override
  void initState() {
    super.initState();

    final provider = context.read<AppProvider>();
    final initialVoucher = provider.allVouchers
        .where((v) => v.id == widget.voucherId)
        .firstOrNull;

    if (widget.customSessionVoucherIds != null &&
        widget.customSessionVoucherIds!.isNotEmpty) {
      _sessionVoucherIds = [...widget.customSessionVoucherIds!];
      _currentIndex = _sessionVoucherIds.indexOf(widget.voucherId);
      if (_currentIndex < 0) _currentIndex = 0;
    } else if (initialVoucher != null && initialVoucher.isActive) {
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

  Future<void> _shareCurrentVoucher(SgrVoucher voucher) async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      await VoucherShareService.instance.shareVouchers([voucher]);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nu s-a putut genera imaginea pentru partajare.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _openFullscreenBarcode(SgrVoucher voucher) async {
    if (voucher.barcodeValue.trim().isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => _FullscreenBarcodeScreen(voucher: voucher),
      ),
    );
  }

  Future<void> _confirmDelete(SgrVoucher voucher) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mută bonul în coșul de gunoi?'),
        content: Text(
          'Bonul de ${voucher.amount.toStringAsFixed(2).replaceAll('.', ',')} RON de la ${voucher.storeName} va fi mutat în „Șterse recent” și poate fi recuperat timp de ${SgrVoucher.trashRetentionDays} zile.',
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
            child: const Text('Mută în coș'),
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

  Future<void> _toggleUsed(
    AppProvider provider,
    SgrVoucher voucher,
    List<SgrVoucher> visibleVouchers,
  ) async {
    final markAsUsed = !voucher.isUsed;
    await provider.markVoucherUsed(voucher, used: markAsUsed);
    if (!mounted) return;

    setState(() {
      if (markAsUsed) {
        _sessionRecoveredAmount += voucher.amount;
        _sessionUsedCount++;
      } else {
        _sessionRecoveredAmount =
            (_sessionRecoveredAmount - voucher.amount).clamp(0.0, double.infinity);
        if (_sessionUsedCount > 0) _sessionUsedCount--;
      }
    });

    // Avans automat la următorul bon activ al aceluiași magazin în sesiunea de casă.
    int? nextActiveIdx;
    if (markAsUsed && visibleVouchers.length > 1) {
      for (var i = _currentIndex + 1; i < visibleVouchers.length; i++) {
        if (visibleVouchers[i].id != voucher.id && visibleVouchers[i].isActive) {
          nextActiveIdx = i;
          break;
        }
      }
      if (nextActiveIdx == null) {
        for (var i = 0; i < _currentIndex; i++) {
          if (visibleVouchers[i].id != voucher.id && visibleVouchers[i].isActive) {
            nextActiveIdx = i;
            break;
          }
        }
      }
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        persist: false,
        content: Text(
          markAsUsed
              ? (nextActiveIdx != null
                  ? 'Bon folosit! Trecem la următorul bon...'
                  : 'Bon marcat ca folosit. Notificările au fost anulate.')
              : 'Bon reactivat.',
        ),
        action: markAsUsed
            ? SnackBarAction(
                label: 'Anulează',
                onPressed: () {
                  provider.markVoucherUsed(voucher, used: false);
                  if (mounted) {
                    setState(() {
                      _sessionRecoveredAmount =
                          (_sessionRecoveredAmount - voucher.amount)
                              .clamp(0.0, double.infinity);
                      if (_sessionUsedCount > 0) _sessionUsedCount--;
                    });
                    final originalIdx = visibleVouchers
                        .indexWhere((v) => v.id == voucher.id);
                    if (originalIdx >= 0 && _pageController.hasClients) {
                      _pageController.animateToPage(
                        originalIdx,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOut,
                      );
                    }
                  }
                },
              )
            : null,
      ),
    );

    if (nextActiveIdx != null) {
      final targetIndex = nextActiveIdx;
      Future<void>.delayed(const Duration(milliseconds: 320), () {
        if (!mounted || !_pageController.hasClients) return;
        _pageController.animateToPage(
          targetIndex,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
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
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border, width: 1),
                ),
                child: Text(
                  '${safeIndex + 1} / ${visibleVouchers.length}',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Trimite bonul (imagine)',
            onPressed: _isSharing
                ? null
                : () => _shareCurrentVoucher(currentVoucher),
            icon: _isSharing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.share_outlined),
          ),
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
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Șterge',
            onPressed: () => _confirmDelete(currentVoucher),
            icon: const Icon(Icons.delete_outline_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
          if (widget.sessionBannerLabel != null &&
              widget.sessionBannerLabel!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.calculate_outlined,
                      size: 16,
                      color: p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.sessionBannerLabel!,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_sessionUsedCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accent.withValues(alpha: 0.35)),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 17,
                      color: p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Scăzut acum: ${_sessionRecoveredAmount.toStringAsFixed(2).replaceAll('.', ',')} RON • '
                        'Rămase: ${visibleVouchers.where((v) => v.isActive).length}',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hasMultiple)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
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
                    icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  ),
                  Text(
                    'Glisează între bonuri',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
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
                    icon: const Icon(Icons.chevron_right_rounded, size: 20),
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
              itemBuilder: (ctx, idx) => _buildWalletPassPage(
                ctx,
                provider,
                visibleVouchers[idx],
                visibleVouchers,
              ),
            ),
          ),
          ],
        ),
      ),
    );
  }

  Widget _buildWalletPassPage(
    BuildContext context,
    AppProvider provider,
    SgrVoucher voucher,
    List<SgrVoucher> visibleVouchers,
  ) {
    final p = context.palette;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');
    final hasImage =
        voucher.imagePath != null && File(voucher.imagePath!).existsSync();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        // Card Wallet Pass (cu zonă cod de bare mereu alb pur #FFFFFF)
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Antet Pass: Magazin + Sumă mare tabulară
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            voucher.isUsed
                                ? 'FOLOSIT'
                                : (voucher.isExpired
                                    ? 'EXPIRAT'
                                    : 'MOD CASĂ DE MARCAT'),
                            style: TextStyle(
                              color: voucher.isUsed || voucher.isExpired
                                  ? p.textSecondary
                                  : p.accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            voucher.storeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (voucher.branchLocation != null &&
                              voucher.branchLocation!.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Icon(
                                  Icons.place_outlined,
                                  size: 13.5,
                                  color: p.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    voucher.branchLocation!.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.textSecondary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 4),
                          Text(
                            'Expiră ${dateFmt.format(voucher.expiryDate)}',
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 13,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          amountStr,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.05,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                        ),
                        Text(
                          'RON',
                          style: TextStyle(
                            color: p.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(color: p.border, height: 1),

              // Toggle rapid Cod generat <-> Poză bon (când există poză salvată)
              if (hasImage && voucher.barcodeValue.isNotEmpty)
                Container(
                  color: p.surfaceSubtle,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: SegmentedButton<bool>(
                          showSelectedIcon: false,
                          style: const ButtonStyle(
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          segments: const [
                            ButtonSegment(
                              value: false,
                              icon: Icon(Icons.qr_code_rounded, size: 16),
                              label: Text('Cod generat'),
                            ),
                            ButtonSegment(
                              value: true,
                              icon: Icon(Icons.receipt_long_outlined, size: 16),
                              label: Text('Poză bon'),
                            ),
                          ],
                          selected: {_showOriginalPhotoById[voucher.id] ?? false},
                          onSelectionChanged: (sel) {
                            setState(() {
                              _showOriginalPhotoById[voucher.id] = sel.first;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                ),

              // Zonă cod de bare sau poză originală — MEREU alb pur (#FFFFFF) pentru cod
              if ((_showOriginalPhotoById[voucher.id] ?? false) && hasImage)
                Container(
                  color: Colors.black,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: () => _openFullImage(voucher.imagePath!),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: SizedBox(
                            height: 220,
                            width: double.infinity,
                            child: Image.file(
                              File(voucher.imagePath!),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () => _openFullImage(voucher.imagePath!),
                        icon: const Icon(
                          Icons.open_in_full_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'Deschide pe tot ecranul cu zoom',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
                  child: voucher.barcodeValue.isNotEmpty
                      ? Column(
                          children: [
                            GestureDetector(
                              onTap: () => _openFullscreenBarcode(voucher),
                              child: BarcodeWidget(
                                barcode: _resolveBarcode(
                                  voucher.barcodeType,
                                  voucher.barcodeValue,
                                ),
                                data: voucher.barcodeValue,
                                width: double.infinity,
                                height: voucher.barcodeType == 'qr' ? 180 : 112,
                                color: Colors.black,
                                backgroundColor: Colors.white,
                                style: const TextStyle(
                                  color: Color(0xFF111827),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.6,
                                  fontFeatures: AppTheme.tabularFigures,
                                ),
                                errorBuilder: (_, _) => Center(
                                  child: SelectableText(
                                    voucher.barcodeValue,
                                    style: const TextStyle(
                                      color: Color(0xFF111827),
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: AppTheme.tabularFigures,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                TextButton.icon(
                                  onPressed: () =>
                                      _openFullscreenBarcode(voucher),
                                  icon: const Icon(
                                    Icons.screen_rotation_rounded,
                                    size: 16,
                                    color: Color(0xFF0D9468),
                                  ),
                                  label: const Text(
                                    'Mărește (Landscape)',
                                    style: TextStyle(color: Color(0xFF0D9468)),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: voucher.barcodeValue),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Codul de bare a fost copiat.',
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.copy_outlined,
                                    size: 15,
                                    color: Color(0xFF0D9468),
                                  ),
                                  label: const Text(
                                    'Copiază codul',
                                    style: TextStyle(color: Color(0xFF0D9468)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Column(
                            children: [
                              Icon(
                                Icons.qr_code_scanner_rounded,
                                size: 32,
                                color: Colors.grey.shade500,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Fără cod de bare salvat.\nPoți deschide poza originală a bonului mai jos.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Acțiune principală ușor de atins cu degetul mare
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            onPressed: () => _toggleUsed(provider, voucher, visibleVouchers),
            style: voucher.isUsed
                ? FilledButton.styleFrom(
                    backgroundColor: p.surfaceSubtle,
                    foregroundColor: p.textPrimary,
                    side: BorderSide(color: p.border, width: 1),
                  )
                : null,
            icon: Icon(
              voucher.isUsed
                  ? Icons.undo_rounded
                  : Icons.check_circle_outline_rounded,
              size: 20,
            ),
            label: Text(
              voucher.isUsed
                  ? 'Reactivează bonul'
                  : 'Marchează ca folosit',
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Controale rapide (Luminozitate + Poză originală) într-un card grupat
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(
                  _maxBrightnessActive
                      ? Icons.brightness_high_outlined
                      : Icons.brightness_medium_outlined,
                  size: 22,
                  color: _maxBrightnessActive ? p.accent : p.textSecondary,
                ),
                title: const Text('Luminozitate maximă'),
                subtitle: const Text(
                  'Ecranul rămâne aprins și revine la normal la ieșire',
                ),
                value: _maxBrightnessActive,
                onChanged: _setMaxBrightness,
              ),
              if (hasImage) ...[
                Divider(color: p.border, height: 1),
                ListTile(
                  leading: Icon(
                    Icons.image_outlined,
                    size: 22,
                    color: p.textSecondary,
                  ),
                  title: const Text('Vezi poza originală a bonului'),
                  subtitle: const Text('Deschide pe tot ecranul cu zoom'),
                  trailing: Icon(
                    Icons.open_in_full_rounded,
                    size: 18,
                    color: p.textSecondary,
                  ),
                  onTap: () => _openFullImage(voucher.imagePath!),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Detalii bon (date tabulare)
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              children: [
                if (voucher.branchLocation != null &&
                    voucher.branchLocation!.trim().isNotEmpty) ...[
                  _DetailRow(
                    label: 'Filială / Locație',
                    value: voucher.branchLocation!.trim(),
                  ),
                  Divider(color: p.border, height: 22),
                ],
                _DetailRow(
                  label: 'Data emiterii',
                  value: dateFmt.format(voucher.issueDate),
                ),
                Divider(color: p.border, height: 22),
                _DetailRow(
                  label: 'Data expirării',
                  value: dateFmt.format(voucher.expiryDate),
                ),
                if (voucher.isUsed && voucher.usedAt != null) ...[
                  Divider(color: p.border, height: 22),
                  _DetailRow(
                    label: 'Folosit la',
                    value: dateFmt.format(voucher.usedAt!),
                  ),
                ],
                if (voucher.notes != null && voucher.notes!.isNotEmpty) ...[
                  Divider(color: p.border, height: 22),
                  _DetailRow(
                    label: 'Notițe',
                    value: voucher.notes!,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 13.5,
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTheme.tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}

class _FullscreenBarcodeScreen extends StatefulWidget {
  const _FullscreenBarcodeScreen({required this.voucher});

  final SgrVoucher voucher;

  @override
  State<_FullscreenBarcodeScreen> createState() =>
      _FullscreenBarcodeScreenState();
}

class _FullscreenBarcodeScreenState extends State<_FullscreenBarcodeScreen> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.voucher;
    final amountStr = '${v.amount.toStringAsFixed(2).replaceAll('.', ',')} RON';
    final isQr = v.barcodeType.toLowerCase() == 'qr';

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 48, vertical: 20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          v.storeName,
                          style: const TextStyle(
                            color: Color(0xFF111827),
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE6F6F0),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            amountStr,
                            style: const TextStyle(
                              color: Color(0xFF0D9468),
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Expanded(
                      child: Center(
                        child: BarcodeWidget(
                          barcode: VoucherShareService.resolveBarcode(
                            v.barcodeType,
                            v.barcodeValue,
                          ),
                          data: v.barcodeValue,
                          width: isQr ? 220 : double.infinity,
                          height: isQr ? 220 : 180,
                          color: Colors.black,
                          backgroundColor: Colors.white,
                          style: const TextStyle(
                            color: Color(0xFF111827),
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.2,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 12,
              child: IconButton.filledTonal(
                tooltip: 'Închide',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
