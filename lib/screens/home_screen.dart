import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/sgr_voucher.dart';
import '../providers/app_provider.dart';
import '../services/home_widget_service.dart';
import '../services/ocr_scanner_service.dart';
import '../services/scan_access_service.dart';
import '../services/voucher_share_service.dart';
import '../theme/app_theme.dart';
import '../widgets/scan_support.dart';
import '../widgets/voucher_card.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';
import 'voucher_detail_screen.dart';
import 'voucher_form_screen.dart';

/// Ecranul principal (Dashboard) al aplicației.
///
/// Responsabilități principale:
/// - card sumar cu totalul activ disponibil, bonuri active, total recuperat și shortcut-uri „La casă” / Calculator;
/// - bannere contextuale: bonuri care expiră în <= 14 zile și reminder discret de backup ZIP;
/// - filtrare după stare (Active / Folosite / Expirate), chips per magazin cu sumă activă,
///   căutare live fără diacritice, sortare și opțiune de grupare pe magazine;
/// - gesturi swipe (`Dismissible`): dreapta = marchează folosit (cu Undo), stânga = mută în coș (7 zile);
/// - declanșarea scanării (cameră, galerie, batch galerie, Share-to-App din Android) și a acțiunilor
///   rapide din Widget / App Shortcuts / Quick Settings Tile via `HomeWidgetService`.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isScanning = false;
  bool _isScanSupportOpen = false;
  String _scanningLabel = 'Se analizează bonul local...';
  bool _isSearchOpen = false;
  final TextEditingController _searchController = TextEditingController();
  StreamSubscription<QuickLaunchAction>? _quickActionSub;
  StreamSubscription<List<String>>? _sharedImagesSub;

  @override
  void initState() {
    super.initState();
    HomeWidgetService.instance.ensureInitialized();
    _quickActionSub = HomeWidgetService.instance.actions.listen(
      _handleQuickLaunchAction,
    );
    _sharedImagesSub = HomeWidgetService.instance.sharedImages.listen(
      _handleSharedImagePaths,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final pendingShared =
          await HomeWidgetService.instance.consumePendingSharedImages();
      if (pendingShared.isNotEmpty && mounted) {
        await _handleSharedImagePaths(pendingShared);
        return;
      }
      final pending =
          await HomeWidgetService.instance.consumePendingLaunchAction();
      if (pending != null && mounted) {
        _handleQuickLaunchAction(pending);
      }
    });
  }

  @override
  void dispose() {
    _quickActionSub?.cancel();
    _sharedImagesSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _handleQuickLaunchAction(QuickLaunchAction action) {
    if (!mounted || _isScanning) return;
    switch (action) {
      case QuickLaunchAction.scanCamera:
        _startScan(ImageSource.camera);
        break;
      case QuickLaunchAction.openCheckout:
        _openQuickCheckout();
        break;
      case QuickLaunchAction.addManual:
        Navigator.of(context).push<VoucherFormAction>(
          MaterialPageRoute(builder: (_) => const VoucherFormScreen()),
        );
        break;
    }
  }

  Future<void> _handleSharedImagePaths(List<String> paths) async {
    if (!mounted || paths.isEmpty || _isScanning) return;
    setState(() {
      _isScanning = true;
      _scanningLabel = paths.length == 1
          ? 'Se analizează bonul primit...'
          : 'Se analizează ${paths.length} imagini primite...';
    });

    BatchScanSummary? summary;
    try {
      final customStores = context.read<AppProvider>().customStores;
      summary = await OcrScannerService.instance.scanFromFilePaths(
        paths,
        customStores: customStores,
        onProgress: (current, total) {
          if (!mounted || total <= 1) return;
          setState(() {
            _scanningLabel = 'Se analizează bonul $current din $total...';
          });
        },
      );
    } catch (_) {
      if (mounted) {
        _showToast('Nu am putut analiza imaginea primită.');
      }
    } finally {
      // Curățăm fișierele temporare din cache/shared_incoming.
      for (final path in paths) {
        try {
          final f = File(path);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _isScanning = false);
    }

    if (summary == null || !mounted) return;
    if (summary.validResults.isEmpty) {
      if (summary.unscannedDueToLimit > 0) {
        await _openScanSupport(unscanned: summary.unscannedDueToLimit);
        return;
      }
      _showToast(
        'Imaginea primită nu pare să fie un bon SGR.',
        showManualAction: true,
      );
      return;
    }

    var savedCount = 0;
    final total = summary.validResults.length;
    for (var i = 0; i < total; i++) {
      if (!mounted) break;
      final item = summary.validResults[i];
      final action = await Navigator.of(context).push<VoucherFormAction>(
        MaterialPageRoute(
          builder: (_) => VoucherFormScreen(
            parsedReceipt: item.parsedReceipt,
            savedImagePath: item.savedImagePath,
            batchIndex: total > 1 ? i + 1 : null,
            batchTotal: total > 1 ? total : null,
          ),
        ),
      );
      if (action != null) {
        savedCount++;
      } else {
        for (var j = i + 1; j < total; j++) {
          final leftover = File(summary.validResults[j].savedImagePath);
          if (await leftover.exists()) {
            try {
              await leftover.delete();
            } catch (_) {}
          }
        }
        break;
      }
    }

    if (!mounted) return;
    if (savedCount > 0) {
      _showToast(
        savedCount == 1
            ? 'Bon primit prin Share salvat cu succes.'
            : '$savedCount bonuri primite prin Share au fost salvate.',
      );
    }
    if (summary.unscannedDueToLimit > 0) {
      await _openScanSupport(unscanned: summary.unscannedDueToLimit);
    }
  }

  void _openTargetAmountSheet({String? initialStore}) {
    final provider = context.read<AppProvider>();
    final activeStores = provider.presentStores
        .where((s) => provider.activeCountForStore(s) > 0)
        .toList();
    if (activeStores.isEmpty) {
      _showToast('Nu ai bonuri active disponibile.');
      return;
    }

    final defaultStore =
        (initialStore != null && activeStores.contains(initialStore))
            ? initialStore
            : activeStores.first;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TargetAmountCheckoutSheet(
        activeStores: activeStores,
        initialStore: defaultStore,
      ),
    );
  }

  Future<void> _shareStoreVouchers(String storeName) async {
    final active = context.read<AppProvider>().activeVouchersForStore(storeName);
    if (active.isEmpty) {
      _showToast('Nu ai bonuri active pentru $storeName.');
      return;
    }
    try {
      await VoucherShareService.instance.shareVouchers(active);
    } catch (_) {
      if (mounted) {
        _showToast('Nu s-au putut genera imaginile pentru partajare.');
      }
    }
  }

  void _openQuickCheckout({String? storeName}) {
    final provider = context.read<AppProvider>();
    SgrVoucher? target;
    if (storeName != null) {
      target = provider.activeVouchersForStore(storeName).firstOrNull;
    } else {
      target = provider.mostUrgentActiveVoucher;
    }
    if (target == null) {
      _showToast('Nu ai bonuri active disponibile pentru casă.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VoucherDetailScreen(voucherId: target!.id),
      ),
    );
  }

  Future<void> _startScan(ImageSource source) async {
    setState(() {
      _isScanning = true;
      _scanningLabel = 'Se analizează bonul local...';
    });
    var shouldScanNext = false;
    try {
      final customStores = context.read<AppProvider>().customStores;
      final result = await OcrScannerService.instance.scanFromSource(
        source,
        customStores: customStores,
      );
      if (result == null || !mounted) return;

      final action = await Navigator.of(context).push<VoucherFormAction>(
        MaterialPageRoute(
          builder: (_) => VoucherFormScreen(
            parsedReceipt: result.parsedReceipt,
            savedImagePath: result.savedImagePath,
          ),
        ),
      );
      if (action == VoucherFormAction.savedAndScanNext && mounted) {
        shouldScanNext = true;
      }
    } on MonthlyScanLimitException {
      if (mounted) unawaited(_openScanSupport(limitReached: true));
    } on NotAnSgrReceiptException {
      if (!mounted) return;
      _showToast(
        'Imaginea selectată nu pare să fie un bon SGR. Încearcă o poză clară a bonului sau adaugă-l manual.',
        showManualAction: true,
      );
    } on ReceiptScanException catch (e) {
      if (!mounted) return;
      _showToast(e.userMessage, showManualAction: true);
    } catch (_) {
      if (!mounted) return;
      _showToast(
        'Nu am putut analiza imaginea selectată. Încearcă din nou cu o poză clară a bonului.',
        showManualAction: true,
      );
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }

    if (shouldScanNext && mounted) {
      await _startScan(ImageSource.camera);
    }
  }

  Future<void> _startBatchGalleryScan() async {
    setState(() {
      _isScanning = true;
      _scanningLabel = 'Se pregătesc imaginile...';
    });
    BatchScanSummary? summary;
    try {
      final customStores = context.read<AppProvider>().customStores;
      summary = await OcrScannerService.instance.scanMultipleFromGallery(
        customStores: customStores,
        onProgress: (current, total) {
          if (!mounted) return;
          setState(() {
            _scanningLabel = 'Se analizează bonul $current din $total...';
          });
        },
      );
    } on MonthlyScanLimitException {
      if (mounted) unawaited(_openScanSupport(limitReached: true));
    } catch (_) {
      if (mounted) {
        _showToast('Nu am putut analiza imaginile selectate.');
      }
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }

    if (summary == null || !mounted) return;

    if (summary.validResults.isEmpty) {
      if (summary.unscannedDueToLimit > 0) {
        await _openScanSupport(unscanned: summary.unscannedDueToLimit);
        return;
      }
      _showToast(
        'Nicio imagine selectată nu a fost recunoscută ca bon SGR.',
        showManualAction: true,
      );
      return;
    }

    var savedCount = 0;
    final total = summary.validResults.length;
    for (var i = 0; i < total; i++) {
      if (!mounted) break;
      final item = summary.validResults[i];
      final action = await Navigator.of(context).push<VoucherFormAction>(
        MaterialPageRoute(
          builder: (_) => VoucherFormScreen(
            parsedReceipt: item.parsedReceipt,
            savedImagePath: item.savedImagePath,
            batchIndex: i + 1,
            batchTotal: total,
          ),
        ),
      );
      if (action != null) {
        savedCount++;
      } else {
        // Dacă utilizatorul anulează în timpul seriei, ștergem imaginile temporare rămase.
        for (var j = i + 1; j < total; j++) {
          final leftover = File(summary.validResults[j].savedImagePath);
          if (await leftover.exists()) {
            try {
              await leftover.delete();
            } catch (_) {}
          }
        }
        break;
      }
    }

    if (!mounted) return;
    final skipped = summary.skippedNonReceiptCount + summary.failedCount;
    final parts = <String>[
      savedCount == 1
          ? '1 bon salvat'
          : '$savedCount bonuri salvate',
    ];
    if (skipped > 0) {
      parts.add('$skipped ignorate (nu păreau bonuri SGR)');
    }
    _showToast('Import serie: ${parts.join(' • ')}.');
    if (summary.unscannedDueToLimit > 0) {
      await _openScanSupport(unscanned: summary.unscannedDueToLimit);
    }
  }

  Future<void> _openScanSupport({
    bool limitReached = false,
    int unscanned = 0,
  }) async {
    if (_isScanSupportOpen || ScanAccessService.instance.isUnlimited) return;
    _isScanSupportOpen = true;
    try {
      final String? message;
      if (unscanned > 0) {
        message = unscanned == 1
            ? 'O imagine a rămas nescanată fiindcă ai atins limita lunară.'
            : 'Imagini rămase nescanate după atingerea limitei lunare ($unscanned).';
      } else if (limitReached) {
        message = 'Ai folosit cele 3 scanări gratuite din luna aceasta.';
      } else {
        message = null;
      }
      await showScanSupport(context, limitMessage: message);
    } finally {
      _isScanSupportOpen = false;
    }
  }

  void _showToast(
    String message, {
    bool showManualAction = false,
    SnackBarAction? customAction,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        persist: false,
        action: customAction ??
            (showManualAction
                ? SnackBarAction(
                    label: 'Manual',
                    onPressed: () {
                      Navigator.of(context).push<VoucherFormAction>(
                        MaterialPageRoute(
                          builder: (_) => const VoucherFormScreen(),
                        ),
                      );
                    },
                  )
                : null),
      ),
    );
  }

  void _toggleSearch() {
    setState(() {
      _isSearchOpen = !_isSearchOpen;
      if (!_isSearchOpen) {
        _searchController.clear();
        context.read<AppProvider>().setSearchQuery('');
      }
    });
  }

  void _openAddOptionsSheet() {
    final p = context.palette;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: Text(
                  'Adaugă bon',
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              _SheetOption(
                icon: Icons.camera_alt_outlined,
                title: 'Scanează cu camera',
                subtitle: 'OCR + cod de bare local (poți continua în serie)',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startScan(ImageSource.camera);
                },
              ),
              const SizedBox(height: 8),
              _SheetOption(
                icon: Icons.photo_library_outlined,
                title: 'Importă din galerie',
                subtitle: 'Selectează o fotografie existentă cu bonul',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startScan(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 8),
              _SheetOption(
                icon: Icons.collections_outlined,
                title: 'Importă mai multe bonuri (Batch)',
                subtitle: 'Selectează mai multe poze odată din galerie',
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startBatchGalleryScan();
                },
              ),
              const SizedBox(height: 8),
              _SheetOption(
                icon: Icons.edit_outlined,
                title: 'Adaugă manual',
                subtitle: 'Completează rapid magazinul, suma și data',
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push<VoucherFormAction>(
                    MaterialPageRoute(
                      builder: (_) => const VoucherFormScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatRon(double amount) =>
      '${amount.toStringAsFixed(2).replaceAll('.', ',')} RON';

  Future<bool> _confirmDeleteVoucherDialog(SgrVoucher voucher) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          voucher.isUsed
              ? 'Mută bonul folosit în coș?'
              : 'Mută bonul în coșul de gunoi?',
        ),
        content: Text(
          'Bonul de ${_formatRon(voucher.amount)} de la ${voucher.storeName} va fi mutat în „Șterse recent” și poate fi recuperat timp de ${SgrVoucher.trashRetentionDays} zile.',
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
    return confirmed == true;
  }

  Future<void> _confirmDeleteSingleUsedVoucher(SgrVoucher voucher) async {
    final ok = await _confirmDeleteVoucherDialog(voucher);
    if (!ok || !mounted) return;
    final provider = context.read<AppProvider>();
    await provider.deleteVoucher(voucher);
    if (!mounted) return;
    _showToast(
      'Bonul a fost mutat în „Șterse recent” (7 zile).',
      customAction: SnackBarAction(
        label: 'Anulează',
        onPressed: () => provider.restoreVoucher(voucher),
      ),
    );
  }

  Future<void> _markUsedViaSwipe(SgrVoucher voucher) async {
    final provider = context.read<AppProvider>();
    await provider.markVoucherUsed(voucher, used: true);
    if (!mounted) return;
    _showToast(
      'Bon ${voucher.storeName} (${_formatRon(voucher.amount)}) marcat ca folosit.',
      customAction: SnackBarAction(
        label: 'Anulează',
        onPressed: () {
          provider.markVoucherUsed(voucher, used: false);
        },
      ),
    );
  }

  Future<void> _confirmDeleteAllUsedVouchers(
    List<SgrVoucher> visibleUsed,
    String? selectedStore,
  ) async {
    if (visibleUsed.isEmpty) return;
    final p = context.palette;
    final count = visibleUsed.length;
    final total = visibleUsed.fold<double>(0.0, (sum, v) => sum + v.amount);
    final scopeText =
        selectedStore != null ? 'de la $selectedStore' : 'din aplicație';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mută bonurile folosite în coș?'),
        content: Text(
          '$count ${count == 1 ? 'bon folosit' : 'bonuri folosite'} '
          '$scopeText (în valoare totală de ${_formatRon(total)}) vor fi mutate în „Șterse recent” și pot fi recuperate timp de ${SgrVoucher.trashRetentionDays} zile.',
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

    final deleted = await context
        .read<AppProvider>()
        .deleteUsedVouchers(storeName: selectedStore);
    if (!mounted) return;
    _showToast(
      deleted == 1
          ? '1 bon folosit a fost șters.'
          : '$deleted bonuri folosite au fost șterse.',
    );
  }

  Widget _buildSwipeableVoucherCard(SgrVoucher voucher) {
    final p = context.palette;
    final isActive = voucher.isActive;

    return Dismissible(
      key: ValueKey('voucher_${voucher.id}_${voucher.isUsed}'),
      direction: isActive
          ? DismissDirection.startToEnd
          : DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: p.accent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          children: [
            Icon(Icons.check_circle_outline_rounded, color: Colors.white),
            SizedBox(width: 8),
            Text(
              'Marchează folosit',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: p.danger,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              'Șterge',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(width: 8),
            Icon(Icons.delete_outline_rounded, color: Colors.white),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd && isActive) {
          await _markUsedViaSwipe(voucher);
          return false;
        }
        if (direction == DismissDirection.endToStart && !isActive) {
          final ok = await _confirmDeleteVoucherDialog(voucher);
          if (ok && mounted) {
            final provider = context.read<AppProvider>();
            await provider.deleteVoucher(voucher);
            if (mounted) {
              _showToast(
                'Bonul a fost mutat în „Șterse recent” (7 zile).',
                customAction: SnackBarAction(
                  label: 'Anulează',
                  onPressed: () => provider.restoreVoucher(voucher),
                ),
              );
            }
          }
          return false;
        }
        return false;
      },
      child: VoucherCard(
        voucher: voucher,
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VoucherDetailScreen(
                voucherId: voucher.id,
              ),
            ),
          );
        },
        onDelete: voucher.isUsed
            ? () => _confirmDeleteSingleUsedVoucher(voucher)
            : null,
      ),
    );
  }

  List<Widget> _buildGroupedVoucherSlivers(
    List<SgrVoucher> vouchers,
    AppPalette p,
  ) {
    final grouped = <String, List<SgrVoucher>>{};
    for (final v in vouchers) {
      grouped.putIfAbsent(v.storeName, () => []).add(v);
    }
    final storeEntries = grouped.entries.toList()
      ..sort((a, b) {
        final sumA = a.value.fold<double>(0.0, (s, v) => s + v.amount);
        final sumB = b.value.fold<double>(0.0, (s, v) => s + v.amount);
        return sumB.compareTo(sumA);
      });

    return [
      SliverPadding(
        padding: EdgeInsets.only(
          top: 10,
          bottom: 96 + MediaQuery.paddingOf(context).bottom,
        ),
        sliver: SliverList.builder(
          itemCount: storeEntries.length,
          itemBuilder: (ctx, idx) {
            final entry = storeEntries[idx];
            final store = entry.key;
            final items = entry.value;
            final storeSum = items.fold<double>(0.0, (s, v) => s + v.amount);
            final hasActive = items.any((v) => v.isActive);

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  initiallyExpanded: storeEntries.length <= 3,
                  shape: const Border(),
                  collapsedShape: const Border(),
                  tilePadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          store,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        _formatRon(storeSum),
                        style: TextStyle(
                          color: p.accent,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${items.length} ${items.length == 1 ? 'bon' : 'bonuri'}',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: hasActive
                      ? TextButton(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () =>
                              _openQuickCheckout(storeName: store),
                          child: const Text('La casă'),
                        )
                      : null,
                  children: [
                    for (final v in items) _buildSwipeableVoucherCard(v),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
    final vouchers = provider.filteredVouchers;
    final stores = provider.presentStores;
    final urgentVouchers = provider.expiringWithinDays(14);
    final selectedStore = provider.selectedStore;
    final selectedStoreActiveCount = selectedStore != null
        ? provider.activeCountForStore(selectedStore)
        : 0;

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: _isSearchOpen
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    onChanged: provider.setSearchQuery,
                    decoration: const InputDecoration(
                      hintText: 'Caută magazin, sumă, notițe...',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                    ),
                  )
                : const Text('Bonuri Garanție'),
            actions: [
              IconButton(
                tooltip: _isSearchOpen ? 'Închide căutarea' : 'Caută bon',
                onPressed: _toggleSearch,
                icon: Icon(
                  _isSearchOpen ? Icons.close_rounded : Icons.search_rounded,
                ),
              ),
              if (!_isSearchOpen) ...[
                IconButton(
                  tooltip: 'Impactul tău SGR',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const StatsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.insights_rounded),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Sortare și afișare',
                  icon: const Icon(Icons.swap_vert_rounded),
                  onSelected: (value) {
                    switch (value) {
                      case 'expiryAsc':
                        provider.setSortMode(VoucherSortMode.expiryAsc);
                        break;
                      case 'amountDesc':
                        provider.setSortMode(VoucherSortMode.amountDesc);
                        break;
                      case 'newestFirst':
                        provider.setSortMode(VoucherSortMode.newestFirst);
                        break;
                      case 'toggleGroup':
                        provider.setGroupByStore(!provider.groupByStore);
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem(
                      value: 'expiryAsc',
                      checked: provider.sortMode == VoucherSortMode.expiryAsc,
                      child: const Text('Expiră primele'),
                    ),
                    CheckedPopupMenuItem(
                      value: 'amountDesc',
                      checked: provider.sortMode == VoucherSortMode.amountDesc,
                      child: const Text('Sumă (mare → mică)'),
                    ),
                    CheckedPopupMenuItem(
                      value: 'newestFirst',
                      checked:
                          provider.sortMode == VoucherSortMode.newestFirst,
                      child: const Text('Adăugate recent'),
                    ),
                    const PopupMenuDivider(),
                    CheckedPopupMenuItem(
                      value: 'toggleGroup',
                      checked: provider.groupByStore,
                      child: const Text('Grupează pe magazine'),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Setări',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SettingsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
              const SizedBox(width: 4),
            ],
          ),
          body: provider.isLoading
              ? const Center(child: CircularProgressIndicator())
              : CustomScrollView(
                  slivers: [
                    // Bloc rezumat minimalist cu bordură 1px (ascuns în timpul căutării)
                    if (!_isSearchOpen)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: p.border, width: 1),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'DISPONIBIL',
                                      style: TextStyle(
                                        color: p.textSecondary,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                    const Spacer(),
                                    if (provider.activeCount > 0) ...[
                                      IconButton(
                                        tooltip: 'Alege bonuri pentru o sumă',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            _openTargetAmountSheet(
                                          initialStore:
                                              selectedStoreActiveCount > 0
                                                  ? selectedStore
                                                  : null,
                                        ),
                                        icon: Icon(
                                          Icons.calculate_outlined,
                                          size: 19,
                                          color: p.accent,
                                        ),
                                      ),
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                        ),
                                        onPressed: () => _openQuickCheckout(
                                          storeName: selectedStoreActiveCount > 0
                                              ? selectedStore
                                              : null,
                                        ),
                                        icon: const Icon(
                                          Icons.point_of_sale_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('La casă'),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      provider.totalActiveAmount
                                          .toStringAsFixed(2)
                                          .replaceAll('.', ','),
                                      style: TextStyle(
                                        color: p.textPrimary,
                                        fontSize: 36,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1.0,
                                        height: 1.05,
                                        fontFeatures: AppTheme.tabularFigures,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'RON',
                                      style: TextStyle(
                                        color: p.accent,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Divider(color: p.border, height: 1),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _MetricItem(
                                        label: 'Bonuri active',
                                        value: '${provider.activeCount}',
                                      ),
                                    ),
                                    Container(
                                      width: 1,
                                      height: 28,
                                      color: p.border,
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const StatsScreen(),
                                            ),
                                          );
                                        },
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: _MetricItem(
                                                label: 'Total recuperat',
                                                value: _formatRon(
                                                  provider.totalRecoveredAmount,
                                                ),
                                              ),
                                            ),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 18,
                                              color: p.textSecondary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Banner discret „Expiră curând” (bonuri sub 14 zile)
                    if (!_isSearchOpen && urgentVouchers.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Material(
                            color: p.warningSoft,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: p.warning.withValues(alpha: 0.35),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () {
                                final soonest = urgentVouchers.first;
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => VoucherDetailScreen(
                                      voucherId: soonest.id,
                                    ),
                                  ),
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 19,
                                      color: p.warning,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _buildUrgentBannerText(urgentVouchers),
                                        style: TextStyle(
                                          color: p.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: p.warning,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Reminder discret de backup local criptat
                    if (!_isSearchOpen && provider.shouldRemindBackup)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.shield_outlined,
                                  size: 19,
                                  color: p.accent,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    provider.daysSinceLastBackup == null
                                        ? 'Salvează o copie ZIP criptată a bonurilor tale.'
                                        : 'Ultimul backup a fost acum ${provider.daysSinceLastBackup} zile.',
                                    style: TextStyle(
                                      color: p.textSecondary,
                                      fontSize: 12.5,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => const SettingsScreen(),
                                      ),
                                    );
                                  },
                                  child: const Text('Backup'),
                                ),
                                IconButton(
                                  tooltip: 'Ascunde acum',
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 17,
                                  color: p.textSecondary,
                                  onPressed:
                                      provider.dismissBackupReminderForSession,
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    if (!_isSearchOpen)
                      SliverToBoxAdapter(
                        child: ScanSupportBanner(onTap: _openScanSupport),
                      ),

                    // Filtru Active / Folosite / Expirate
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SegmentedButton<VoucherStatusFilter>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                              value: VoucherStatusFilter.active,
                              label: Text('Active (${provider.activeCount})'),
                            ),
                            ButtonSegment(
                              value: VoucherStatusFilter.used,
                              label: Text('Folosite (${provider.usedCount})'),
                            ),
                            ButtonSegment(
                              value: VoucherStatusFilter.expired,
                              label: Text('Expirate (${provider.expiredCount})'),
                            ),
                          ],
                          selected: {provider.statusFilter},
                          onSelectionChanged: (sel) {
                            provider.setStatusFilter(sel.first);
                          },
                        ),
                      ),
                    ),

                    // Chips minimaliste pentru magazine cu sumă disponibilă
                    if (stores.isNotEmpty)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 52,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                            scrollDirection: Axis.horizontal,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: FilterChip(
                                  label: const Text('Toate'),
                                  selected: provider.selectedStore == null,
                                  onSelected: (_) =>
                                      provider.setSelectedStore(null),
                                ),
                              ),
                              ...stores.map((store) {
                                final activeAmt =
                                    provider.activeAmountForStore(store);
                                final chipLabel = activeAmt > 0
                                    ? '$store · ${activeAmt.toStringAsFixed(2).replaceAll('.', ',')} RON'
                                    : store;
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: FilterChip(
                                    label: Text(chipLabel),
                                    selected: provider.selectedStore == store,
                                    onSelected: (_) {
                                      provider.setSelectedStore(
                                        provider.selectedStore == store
                                            ? null
                                            : store,
                                      );
                                    },
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),

                    // Bară rapidă „La casă” + Calculator sumă + Trimite când este selectat un magazin cu bonuri active
                    if (selectedStore != null &&
                        provider.statusFilter == VoucherStatusFilter.active &&
                        selectedStoreActiveCount > 0)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _openQuickCheckout(
                                    storeName: selectedStore,
                                  ),
                                  icon: const Icon(
                                    Icons.point_of_sale_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    'La casă · $selectedStore ($selectedStoreActiveCount)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.outlined(
                                tooltip: 'Alege pentru o sumă',
                                onPressed: () => _openTargetAmountSheet(
                                  initialStore: selectedStore,
                                ),
                                icon: const Icon(
                                  Icons.calculate_outlined,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.outlined(
                                tooltip: 'Trimite bonurile $selectedStore',
                                onPressed: () =>
                                    _shareStoreVouchers(selectedStore),
                                icon: const Icon(
                                  Icons.share_outlined,
                                  size: 19,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Acțiune rapidă de golire în fila „Folosite”
                    if (provider.statusFilter == VoucherStatusFilter.used &&
                        vouchers.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  vouchers.length == 1
                                      ? '1 bon folosit'
                                      : '${vouchers.length} bonuri folosite',
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _confirmDeleteAllUsedVouchers(
                                  vouchers,
                                  provider.selectedStore,
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: p.danger,
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(
                                  Icons.delete_sweep_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  provider.selectedStore != null
                                      ? 'Șterge (${provider.selectedStore})'
                                      : 'Șterge toate',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Lista de bonuri (grupată pe magazine sau listă simplă) sau Empty State
                    if (vouchers.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: p.surfaceSubtle,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Icon(
                                    provider.searchQuery.isNotEmpty
                                        ? Icons.search_off_rounded
                                        : Icons.receipt_long_outlined,
                                    size: 26,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  provider.searchQuery.isNotEmpty
                                      ? 'Niciun rezultat găsit'
                                      : (provider.statusFilter ==
                                              VoucherStatusFilter.active
                                          ? 'Niciun bon activ'
                                          : 'Niciun bon în această listă'),
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  provider.searchQuery.isNotEmpty
                                      ? 'Încearcă un alt nume de magazin, sumă sau cuvânt din notițe.'
                                      : (provider.statusFilter ==
                                              VoucherStatusFilter.active
                                          ? 'Scanează un bon de garanție pentru a-i urmări valoarea și data expirării.'
                                          : 'Bonurile din această categorie vor apărea aici.'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 13.5,
                                    height: 1.45,
                                  ),
                                ),
                                if (provider.searchQuery.isEmpty &&
                                    provider.statusFilter ==
                                        VoucherStatusFilter.active) ...[
                                  const SizedBox(height: 20),
                                  OutlinedButton.icon(
                                    onPressed: _openAddOptionsSheet,
                                    icon: const Icon(
                                      Icons.document_scanner_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Adaugă primul bon'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (provider.groupByStore && selectedStore == null)
                      ..._buildGroupedVoucherSlivers(vouchers, p)
                    else
                      SliverPadding(
                        padding: EdgeInsets.only(
                          top: 10,
                          bottom: 96 + MediaQuery.paddingOf(context).bottom,
                        ),
                        sliver: SliverList.builder(
                          itemCount: vouchers.length,
                          itemBuilder: (ctx, idx) =>
                              _buildSwipeableVoucherCard(vouchers[idx]),
                        ),
                      ),
                  ],
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _isScanning ? null : _openAddOptionsSheet,
            icon: const Icon(Icons.document_scanner_outlined, size: 20),
            label: const Text(
              'Scanează bon',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (_isScanning)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 20,
                    ),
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
                          _scanningLabel,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _buildUrgentBannerText(List<SgrVoucher> urgent) {
    final soonest = urgent.first;
    final days = soonest.daysUntilExpiry;
    final whenLabel = days <= 0
        ? 'azi'
        : (days == 1 ? 'mâine' : 'în $days zile');
    final countPrefix = urgent.length == 1
        ? '1 bon expiră curând'
        : '${urgent.length} bonuri expiră curând';
    return '$countPrefix · ${soonest.storeName} (${_formatRon(soonest.amount)}, $whenLabel)';
  }
}

class _MetricItem extends StatelessWidget {
  const _MetricItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            color: p.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Icon(icon, size: 20, color: p.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: p.textSecondary, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _TargetAmountCheckoutSheet extends StatefulWidget {
  const _TargetAmountCheckoutSheet({
    required this.activeStores,
    required this.initialStore,
  });

  final List<String> activeStores;
  final String initialStore;

  @override
  State<_TargetAmountCheckoutSheet> createState() =>
      _TargetAmountCheckoutSheetState();
}

class _TargetAmountCheckoutSheetState
    extends State<_TargetAmountCheckoutSheet> {
  late String _selectedStore;
  final TextEditingController _targetController = TextEditingController();
  bool _isSharing = false;

  static const _quickTargets = <double>[10, 20, 30, 50];

  @override
  void initState() {
    super.initState();
    _selectedStore = widget.initialStore;
  }

  @override
  void dispose() {
    _targetController.dispose();
    super.dispose();
  }

  String _formatRon(double amount) =>
      '${amount.toStringAsFixed(2).replaceAll('.', ',')} RON';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
    final storeVouchers = provider.activeVouchersForStore(_selectedStore);
    final storeTotal = storeVouchers.fold<double>(0.0, (s, v) => s + v.amount);
    final parsedTarget =
        double.tryParse(_targetController.text.trim().replaceAll(',', '.')) ??
            0.0;

    final selected = parsedTarget > 0
        ? AppProvider.selectOptimalVouchersForTarget(
            storeVouchers,
            parsedTarget,
          )
        : const <SgrVoucher>[];
    final selectedSum = selected.fold<double>(0.0, (s, v) => s + v.amount);
    final remainingToPay =
        (parsedTarget - selectedSum).clamp(0.0, double.infinity);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Calculator bonuri la casă',
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Introdu cât ai de plătit și alegem automat combinația optimă (prioritizând bonurile care expiră primele).',
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
              if (widget.activeStores.length > 1) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: widget.activeStores.map((store) {
                      final amt = provider.activeAmountForStore(store);
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('$store · ${_formatRon(amt)}'),
                          selected: _selectedStore == store,
                          onSelected: (_) =>
                              setState(() => _selectedStore = store),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _targetController,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabularFigures,
                ),
                decoration: InputDecoration(
                  labelText: 'Total de plată (RON)',
                  hintText: 'ex. 16,80',
                  helperText:
                      'Disponibil la $_selectedStore: ${_formatRon(storeTotal)} (${storeVouchers.length} ${storeVouchers.length == 1 ? 'bon' : 'bonuri'})',
                  prefixIcon: const Icon(Icons.calculate_outlined),
                  suffixText: 'RON',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: _quickTargets
                    .map(
                      (val) => ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text('${val.toInt()} RON'),
                        onPressed: () {
                          setState(() {
                            _targetController.text = val.toStringAsFixed(0);
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
              if (parsedTarget > 0) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: selected.isNotEmpty
                        ? p.accentSoft
                        : p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected.isNotEmpty
                          ? p.accent.withValues(alpha: 0.4)
                          : p.border,
                    ),
                  ),
                  child: selected.isEmpty
                      ? Text(
                          'Niciun bon activ nu încape sub ${_formatRon(parsedTarget)}. Cel mai mic bon disponibil depășește suma introdusă.',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 13,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 18,
                                  color: p.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Acoperi ${_formatRon(selectedSum)} cu ${selected.length} ${selected.length == 1 ? 'bon' : 'bonuri'}',
                                    style: TextStyle(
                                      color: p.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: AppTheme.tabularFigures,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              remainingToPay > 0.001
                                  ? 'Mai rămân de plată: ${_formatRon(remainingToPay)}'
                                  : 'Acoperire 100% din bonuri!',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 12.5,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: selected
                                  .map(
                                    (v) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Text(
                                        _formatRon(v.amount),
                                        style: TextStyle(
                                          color: p.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: AppTheme.tabularFigures,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: selected.isEmpty
                          ? null
                          : () {
                              final ids = selected.map((v) => v.id).toList();
                              final banner =
                                  'Selecție pentru ${_formatRon(parsedTarget)} · ${_formatRon(selectedSum)} (${selected.length} ${selected.length == 1 ? 'bon' : 'bonuri'})';
                              Navigator.of(context).pop();
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => VoucherDetailScreen(
                                    voucherId: ids.first,
                                    customSessionVoucherIds: ids,
                                    sessionBannerLabel: banner,
                                  ),
                                ),
                              );
                            },
                      icon: const Icon(Icons.point_of_sale_rounded, size: 18),
                      label: Text(
                        selected.isEmpty
                            ? 'Deschide la casă'
                            : 'La casă (${selected.length} · ${_formatRon(selectedSum)})',
                      ),
                    ),
                  ),
                  if (selected.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: 'Trimite selecția (imagine)',
                      onPressed: _isSharing
                          ? null
                          : () async {
                              setState(() => _isSharing = true);
                              try {
                                await VoucherShareService.instance
                                    .shareVouchers(selected);
                              } finally {
                                if (mounted) {
                                  setState(() => _isSharing = false);
                                }
                              }
                            },
                      icon: _isSharing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.share_outlined, size: 19),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
