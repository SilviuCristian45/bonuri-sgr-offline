import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/ocr_scanner_service.dart';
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
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Adaugă bon SGR',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.camera_alt_rounded),
                ),
                title: const Text('Scanează cu camera'),
                subtitle: const Text('OCR + cod de bare 100% local'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startScan(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.photo_library_rounded),
                ),
                title: const Text('Importă din galerie'),
                subtitle: const Text('Alege o poză existentă cu bonul SGR'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startScan(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.edit_note_rounded),
                ),
                title: const Text('Adaugă manual'),
                subtitle: const Text('Introdu datele bonului fără scanare'),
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

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final vouchers = provider.filteredVouchers;
    final stores = provider.presentStores;

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text(
              'Bonuri Garanție',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            actions: [
              PopupMenuButton<VoucherSortMode>(
                tooltip: 'Sortează',
                icon: const Icon(Icons.sort_rounded),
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
                icon: const Icon(Icons.settings_rounded),
              ),
            ],
          ),
          body: provider.isLoading
              ? const Center(child: CircularProgressIndicator())
              : CustomScrollView(
                  slivers: [
                    // Card rezumat
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                colors.primary,
                                colors.tertiary,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Total disponibil',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.onPrimary.withValues(alpha: 0.85),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatRon(provider.totalActiveAmount),
                                style: theme.textTheme.headlineLarge?.copyWith(
                                  color: colors.onPrimary,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  _SummaryPill(
                                    icon: Icons.confirmation_number_rounded,
                                    label: '${provider.activeCount} active',
                                    textColor: colors.onPrimary,
                                  ),
                                  const SizedBox(width: 10),
                                  _SummaryPill(
                                    icon: Icons.savings_rounded,
                                    label:
                                        'Recuperat: ${_formatRon(provider.totalRecoveredAmount)}',
                                    textColor: colors.onPrimary,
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

                    // Filtrare rapidă după magazin (chips)
                    if (stores.isNotEmpty)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 52,
                          child: ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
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

                    // Lista de bonuri sau stare goală
                    if (vouchers.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.receipt_long_rounded,
                                  size: 64,
                                  color: colors.outline,
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  provider.statusFilter ==
                                          VoucherStatusFilter.active
                                      ? 'Nu ai bonuri SGR active'
                                      : 'Niciun bon în această categorie',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Apasă pe „Scanează bon” pentru a adăuga primul tău voucher SGR.',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.only(top: 4, bottom: 96),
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
                            );
                          },
                        ),
                      ),
                  ],
                ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _isScanning ? null : _openAddOptionsSheet,
            icon: const Icon(Icons.document_scanner_rounded),
            label: const Text('Scanează bon'),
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
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          'Se analizează bonul local (OCR + cod de bare)...',
                          style: theme.textTheme.bodyMedium?.copyWith(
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

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.icon,
    required this.label,
    required this.textColor,
  });

  final IconData icon;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: textColor),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
