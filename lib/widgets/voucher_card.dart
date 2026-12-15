import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../models/sgr_voucher.dart';

class VoucherCard extends StatelessWidget {
  const VoucherCard({
    super.key,
    required this.voucher,
    required this.onTap,
  });

  final SgrVoucher voucher;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final amountStr = voucher.amount.toStringAsFixed(2).replaceAll('.', ',');
    final badge = _badgeStyle(voucher, colors);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              _StoreAvatar(storeName: voucher.storeName),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            voucher.storeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$amountStr RON',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: voucher.isUsed
                                ? colors.onSurfaceVariant
                                : colors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.event_rounded,
                          size: 14,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Expiră: ${dateFmt.format(voucher.expiryDate)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: badge.background,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            badge.label,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: badge.foreground,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (voucher.barcodeValue.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.qr_code_2_rounded,
                            size: 14,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              voucher.barcodeValue,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _BadgeInfo _badgeStyle(SgrVoucher v, ColorScheme colors) {
    final days = v.daysUntilExpiry;
    switch (v.urgency) {
      case VoucherExpiryUrgency.used:
        return _BadgeInfo(
          label: 'Folosit',
          background: colors.surfaceContainerHighest,
          foreground: colors.onSurfaceVariant,
        );
      case VoucherExpiryUrgency.expired:
        return _BadgeInfo(
          label: 'Expirat',
          background: colors.errorContainer,
          foreground: colors.onErrorContainer,
        );
      case VoucherExpiryUrgency.critical:
        final label = days == 0
            ? 'Expiră azi!'
            : (days == 1 ? 'Expiră mâine' : '$days zile');
        return _BadgeInfo(
          label: label,
          background: Colors.red.shade100,
          foreground: Colors.red.shade900,
        );
      case VoucherExpiryUrgency.warning:
        return _BadgeInfo(
          label: '$days zile',
          background: Colors.orange.shade100,
          foreground: Colors.orange.shade900,
        );
      case VoucherExpiryUrgency.safe:
        return _BadgeInfo(
          label: '$days zile',
          background: Colors.green.shade100,
          foreground: Colors.green.shade900,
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

class _StoreAvatar extends StatelessWidget {
  const _StoreAvatar({required this.storeName});

  final String storeName;

  Color _storeColor(String name) {
    switch (name.toLowerCase()) {
      case 'lidl':
        return const Color(0xFF0050AA);
      case 'kaufland':
        return const Color(0xFFE10915);
      case 'carrefour':
        return const Color(0xFF004E9E);
      case 'penny':
        return const Color(0xFFCD1719);
      case 'mega image':
        return const Color(0xFFD61F26);
      case 'profi':
        return const Color(0xFFE30613);
      case 'auchan':
        return const Color(0xFFE0001A);
      case 'selgros':
        return const Color(0xFFC8102E);
      case 'metro':
        return const Color(0xFF002D72);
      case 'ladoipași':
        return const Color(0xFF007A33);
      default:
        return const Color(0xFF0F766E);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = _storeColor(storeName);
    final letter = storeName.trim().isNotEmpty
        ? storeName.trim()[0].toUpperCase()
        : 'S';
    return CircleAvatar(
      radius: 22,
      backgroundColor: bg,
      foregroundColor: Colors.white,
      child: Text(
        letter,
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 18,
        ),
      ),
    );
  }
}
