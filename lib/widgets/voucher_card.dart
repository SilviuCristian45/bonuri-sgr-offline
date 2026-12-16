import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/sgr_voucher.dart';
import '../theme/app_theme.dart';

/// Card compact pentru afișarea unui bon SGR în lista din `HomeScreen`.
///
/// Afișează monograma magazinului, numele, filiala (dacă există), data expirării,
/// badge-ul semantic de urgență (`Azi`, `Mâine`, `Xz`, `Folosit`, `Expirat`), suma în RON
/// și butonul opțional de ștergere (vizibil pe fila „Folosite”).
class VoucherCard extends StatelessWidget {
  const VoucherCard({
    super.key,
    required this.voucher,
    required this.onTap,
    this.onDelete,
  });

  final SgrVoucher voucher;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');
    final badge = _badgeStyle(voucher, p);
    final letter = voucher.storeName.trim().isNotEmpty
        ? voucher.storeName.trim()[0].toUpperCase()
        : 'B';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                // Monogramă circulară discretă pe fundal neutru
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    shape: BoxShape.circle,
                    border: Border.all(color: p.border, width: 1),
                  ),
                  child: Text(
                    letter,
                    style: TextStyle(
                      color: voucher.isUsed ? p.textSecondary : p.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        voucher.storeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: voucher.isUsed ? p.textSecondary : p.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (voucher.branchLocation != null &&
                          voucher.branchLocation!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Icon(
                              Icons.place_outlined,
                              size: 12.5,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                voucher.branchLocation!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Text(
                            'Expiră ${dateFmt.format(voucher.expiryDate)}',
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 12.5,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: badge.background,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              badge.label,
                              style: TextStyle(
                                color: badge.foreground,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                          ),
                        ],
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
                        color: voucher.isUsed ? p.textSecondary : p.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    Text(
                      'RON',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
                if (onDelete != null) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Șterge bonul',
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  _BadgeInfo _badgeStyle(SgrVoucher v, AppPalette p) {
    final days = v.daysUntilExpiry;
    switch (v.urgency) {
      case VoucherExpiryUrgency.used:
        return _BadgeInfo(
          label: 'Folosit',
          background: p.surfaceSubtle,
          foreground: p.textSecondary,
        );
      case VoucherExpiryUrgency.expired:
        return _BadgeInfo(
          label: 'Expirat',
          background: p.dangerSoft,
          foreground: p.danger,
        );
      case VoucherExpiryUrgency.critical:
        final label = days == 0
            ? 'Azi'
            : (days == 1 ? 'Mâine' : '${days}z');
        return _BadgeInfo(
          label: label,
          background: p.dangerSoft,
          foreground: p.danger,
        );
      case VoucherExpiryUrgency.warning:
        return _BadgeInfo(
          label: '${days}z',
          background: p.warningSoft,
          foreground: p.warning,
        );
      case VoucherExpiryUrgency.safe:
        return _BadgeInfo(
          label: '${days}z',
          background: p.safeSoft,
          foreground: p.safe,
        );
    }
  }
}

class _BadgeInfo {
  const _BadgeInfo({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;
}
