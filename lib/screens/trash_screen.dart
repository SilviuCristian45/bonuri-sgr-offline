import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/sgr_voucher.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

/// Ecranul „Șterse recent” (coș de gunoi local cu retenție de 7 zile).
///
/// Permite restaurarea bonurilor șterse temporar (`deletedAt != null`), ștergerea definitivă
/// individuală sau golirea completă a coșului (cu ștergerea imaginilor de pe disc).
class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  String _formatRon(double amount) =>
      '${amount.toStringAsFixed(2).replaceAll('.', ',')} RON';

  Future<void> _confirmPermanentDelete(
    BuildContext context,
    SgrVoucher voucher,
  ) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Șterge definitiv?'),
        content: Text(
          'Bonul de ${_formatRon(voucher.amount)} de la ${voucher.storeName} și imaginea asociată vor fi șterse definitiv și nu vor mai putea fi recuperate.',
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
            child: const Text('Șterge definitiv'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await context.read<AppProvider>().permanentlyDeleteVoucher(voucher);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bonul a fost șters definitiv.')),
    );
  }

  Future<void> _confirmEmptyTrash(BuildContext context, int count) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Golește coșul de gunoi?'),
        content: Text(
          'Toate cele $count ${count == 1 ? 'bon' : 'bonuri'} din „Șterse recent” și imaginile lor vor fi șterse definitiv.',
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
            child: const Text('Golește'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final purged = await context.read<AppProvider>().emptyTrash();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          purged == 1
              ? '1 bon a fost șters definitiv.'
              : '$purged bonuri au fost șterse definitiv.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
    final deleted = provider.deletedVouchers;
    final dateFmt = DateFormat('dd.MM.yyyy');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Șterse recent'),
        actions: [
          if (deleted.isNotEmpty)
            TextButton(
              onPressed: () => _confirmEmptyTrash(context, deleted.length),
              style: TextButton.styleFrom(foregroundColor: p.danger),
              child: const Text('Golește'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: deleted.isEmpty
            ? Center(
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
                          Icons.delete_outline_rounded,
                          size: 26,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Coșul de gunoi este gol',
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Bonurile șterse sunt păstrate aici timp de ${SgrVoucher.trashRetentionDays} zile înainte de a fi eliminate definitiv.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                itemCount: deleted.length + 1,
                itemBuilder: (ctx, idx) {
                  if (idx == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              size: 18,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Bonurile din această listă se șterg automat după ${SgrVoucher.trashRetentionDays} zile.',
                                style: TextStyle(
                                  color: p.textSecondary,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final voucher = deleted[idx - 1];
                  final daysLeft = voucher.daysLeftInTrash;
                  final daysLabel = daysLeft <= 0
                      ? 'Se șterge curând'
                      : (daysLeft == 1
                          ? 'Mai rămâne 1 zi'
                          : 'Mai rămân $daysLeft zile');

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        voucher.storeName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.textPrimary,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (voucher.branchLocation != null &&
                                          voucher.branchLocation!
                                              .trim()
                                              .isNotEmpty)
                                        Text(
                                          voucher.branchLocation!.trim(),
                                          style: TextStyle(
                                            color: p.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  _formatRon(voucher.amount),
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: AppTheme.tabularFigures,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Expiră ${dateFmt.format(voucher.expiryDate)} • $daysLabel',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 12.5,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: p.danger,
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () =>
                                      _confirmPermanentDelete(context, voucher),
                                  icon: const Icon(
                                    Icons.delete_forever_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Șterge definitiv'),
                                ),
                                const SizedBox(width: 6),
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  onPressed: () async {
                                    await provider.restoreVoucher(voucher);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Bonul ${voucher.storeName} (${_formatRon(voucher.amount)}) a fost restaurat.',
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.restore_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Restaurează'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
