import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/sgr_voucher.dart';
import '../providers/app_provider.dart';
import '../services/ocr_scanner_service.dart';
import '../theme/app_theme.dart';
import '../widgets/voucher_card.dart';
import 'settings_screen.dart';
import 'voucher_detail_screen.dart';
import 'voucher_form_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isScanning = false;

  Future<void> _startScan(ImageSource source) async {
    setState(() => _isScanning = true);
    try {
      final customStores = context.read<AppProvider>().customStores;
      final result = await OcrScannerService.instance.scanFromSource(
        source,
        customStores: customStores,
      );
      if (result == null || !mounted) return;

      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => VoucherFormScreen(
            parsedReceipt: result.parsedReceipt,
            savedImagePath: result.savedImagePath,
          ),
        ),
      );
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
  }

  void _showToast(String message, {bool showManualAction = false}) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
        action: showManualAction
            ? SnackBarAction(
                label: 'Manual',
                onPressed: () {
                  Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) => const VoucherFormScreen(),
                    ),
                  );
                },
              )
            : null,
      ),
    );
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
                subtitle: 'Recunoaștere text (OCR) și cod de bare local',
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
                icon: Icons.edit_outlined,
                title: 'Adaugă manual',
                subtitle: 'Completează rapid magazinul, suma și data',
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push<bool>(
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

  Future<void> _confirmDeleteSingleUsedVoucher(SgrVoucher voucher) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Șterge bonul folosit?'),
        content: Text(
          'Bonul folosit de ${_formatRon(voucher.amount)} de la ${voucher.storeName} și imaginea asociată vor fi șterse definitiv.',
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
            child: const Text('Șterge'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await context.read<AppProvider>().deleteVoucher(voucher);
    if (!mounted) return;
    _showToast('Bonul folosit a fost șters.');
  }

  Future<void> _confirmDeleteAllUsedVouchers(
    List<SgrVoucher> visibleUsed,
    String? selectedStore,
  ) async {
    if (visibleUsed.isEmpty) return;
    final p = context.palette;
    final count = visibleUsed.length;
    final total = visibleUsed.fold<double>(0.0, (sum, v) => sum + v.amount);
    final scopeText = selectedStore != null
        ? 'de la $selectedStore'
        : 'din aplicație';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Șterge bonurile folosite?'),
        content: Text(
          'Vor fi șterse definitiv $count ${count == 1 ? 'bon folosit' : 'bonuri folosite'} '
          '$scopeText (în valoare totală de ${_formatRon(total)}), împreună cu imaginile asociate.',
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
            child: const Text('Șterge toate'),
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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
    final vouchers = provider.filteredVouchers;
    final stores = provider.presentStores;

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('Bonuri Garanție'),
            actions: [
              PopupMenuButton<VoucherSortMode>(
                tooltip: 'Sortează',
                icon: const Icon(Icons.swap_vert_rounded),
                initialValue: provider.sortMode,
                onSelected: provider.setSortMode,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: VoucherSortMode.expiryAsc,
                    child: Text('Expiră primele'),
                  ),
                  PopupMenuItem(
                    value: VoucherSortMode.amountDesc,
                    child: Text('Sumă (mare → mică)'),
                  ),
                  PopupMenuItem(
                    value: VoucherSortMode.newestFirst,
                    child: Text('Adăugate recent'),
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
              const SizedBox(width: 4),
            ],
          ),
          body: provider.isLoading
              ? const Center(child: CircularProgressIndicator())
              : CustomScrollView(
                  slivers: [
                    // Bloc rezumat minimalist cu bordură 1px (fără gradient)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
                              Text(
                                'DISPONIBIL',
                                style: TextStyle(
                                  color: p.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.9,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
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
                                    child: _MetricItem(
                                      label: 'Total recuperat',
                                      value: _formatRon(
                                        provider.totalRecoveredAmount,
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

                    // Chips minimaliste pentru magazine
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
                              ...stores.map(
                                (store) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: FilterChip(
                                    label: Text(store),
                                    selected: provider.selectedStore == store,
                                    onSelected: (_) {
                                      provider.setSelectedStore(
                                        provider.selectedStore == store
                                            ? null
                                            : store,
                                      );
                                    },
                                  ),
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

                    // Lista de bonuri sau Empty State minimalist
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
                                    Icons.receipt_long_outlined,
                                    size: 26,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  provider.statusFilter ==
                                          VoucherStatusFilter.active
                                      ? 'Niciun bon activ'
                                      : 'Niciun bon în această listă',
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  provider.statusFilter ==
                                          VoucherStatusFilter.active
                                      ? 'Scanează un bon de garanție pentru a-i urmări valoarea și data expirării.'
                                      : 'Bonurile din această categorie vor apărea aici.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 13.5,
                                    height: 1.45,
                                  ),
                                ),
                                if (provider.statusFilter ==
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
                    else
                      SliverPadding(
                        padding: EdgeInsets.only(
                          top: 10,
                          bottom: 96 + MediaQuery.paddingOf(context).bottom,
                        ),
                        sliver: SliverList.builder(
                          itemCount: vouchers.length,
                          itemBuilder: (ctx, idx) {
                            final voucher = vouchers[idx];
                            return VoucherCard(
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
                                  ? () =>
                                      _confirmDeleteSingleUsedVoucher(voucher)
                                  : null,
                            );
                          },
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
                          'Se analizează bonul local...',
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
              Icon(Icons.chevron_right_rounded, color: p.textSecondary, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
