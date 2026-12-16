import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

/// Ecranul „Impactul tău SGR”: ambalaje reciclate estimate (0,50 RON/ambalaj),
/// evoluție lunară (luna curentă vs. luna trecută), stare portofel și top magazine.
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  String _formatRon(double amount) =>
      '${amount.toStringAsFixed(2).replaceAll('.', ',')} RON';

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final p = context.palette;
    final now = DateTime.now();
    final prevMonth = DateTime(now.year, now.month - 1, 1);

    final thisMonthRecovered =
        provider.recoveredAmountInMonth(now.year, now.month);
    final prevMonthRecovered =
        provider.recoveredAmountInMonth(prevMonth.year, prevMonth.month);
    final thisMonthAdded = provider.addedAmountInMonth(now.year, now.month);

    final monthFmt = DateFormat('MMMM yyyy', 'ro_RO');
    final currentMonthLabel = _capitalize(monthFmt.format(now));
    final prevMonthLabel = _capitalize(monthFmt.format(prevMonth));

    final storeStats = provider.storeStats;
    final maxStoreTotal = storeStats.isNotEmpty
        ? storeStats.first.totalAmount.clamp(0.50, double.infinity)
        : 1.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Impactul tău SGR'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            // Card hero: ambalaje reciclate estimate + total economisit
            Container(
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
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.recycling_rounded,
                          color: p.accent,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AMBALAJE RECICLATE (ESTIMAT)',
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '~${provider.estimatedTotalPackages} ambalaje',
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Calculat pe baza garanției standard de 0,50 RON / ambalaj (bonuri active + folosite).',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Divider(color: p.border, height: 1),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _StatPair(
                          label: 'Total recuperat',
                          value: _formatRon(provider.totalRecoveredAmount),
                          subValue:
                              '~${provider.estimatedRecoveredPackages} ambalaje',
                          valueColor: p.accent,
                        ),
                      ),
                      Container(width: 1, height: 42, color: p.border),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _StatPair(
                          label: 'Disponibil acum',
                          value: _formatRon(provider.totalActiveAmount),
                          subValue:
                              '~${provider.estimatedActivePackages} ambalaje',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Evoluție lunară
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'EVOLUȚIE LUNARĂ',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _MonthRow(
                      label: '$currentMonthLabel (adăugate)',
                      value: _formatRon(thisMonthAdded),
                      packages: (thisMonthAdded / 0.50).round(),
                    ),
                    Divider(color: p.border, height: 22),
                    _MonthRow(
                      label: '$currentMonthLabel (recuperate)',
                      value: _formatRon(thisMonthRecovered),
                      packages: (thisMonthRecovered / 0.50).round(),
                      accent: true,
                    ),
                    Divider(color: p.border, height: 22),
                    _MonthRow(
                      label: '$prevMonthLabel (recuperate)',
                      value: _formatRon(prevMonthRecovered),
                      packages: (prevMonthRecovered / 0.50).round(),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Stare portofel
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: _CountBadge(
                        label: 'Active',
                        count: provider.activeCount,
                        color: p.accent,
                      ),
                    ),
                    Expanded(
                      child: _CountBadge(
                        label: 'Folosite',
                        count: provider.usedCount,
                        color: p.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _CountBadge(
                        label: 'Expirate',
                        count: provider.expiredCount,
                        color: p.danger,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (storeStats.isNotEmpty) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOP MAGAZINE',
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (var i = 0; i < storeStats.length; i++) ...[
                        if (i > 0) const SizedBox(height: 14),
                        _StoreBarItem(
                          entry: storeStats[i],
                          fraction:
                              (storeStats[i].totalAmount / maxStoreTotal)
                                  .clamp(0.05, 1.0),
                          formatRon: _formatRon,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _capitalize(String s) {
    if (s.isEmpty) return s;
    return '${s[0].toUpperCase()}${s.substring(1)}';
  }
}

class _StatPair extends StatelessWidget {
  const _StatPair({
    required this.label,
    required this.value,
    required this.subValue,
    this.valueColor,
  });

  final String label;
  final String value;
  final String subValue;
  final Color? valueColor;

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
            color: valueColor ?? p.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subValue,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 11.5,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ],
    );
  }
}

class _MonthRow extends StatelessWidget {
  const _MonthRow({
    required this.label,
    required this.value,
    required this.packages,
    this.accent = false,
  });

  final String label;
  final String value;
  final int packages;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13.5,
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              value,
              style: TextStyle(
                color: accent ? p.accent : p.textPrimary,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
            Text(
              '~$packages buc.',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 11.5,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({
    required this.label,
    required this.count,
    required this.color,
  });

  final String label;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        Text(
          '$count',
          style: TextStyle(
            color: color,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _StoreBarItem extends StatelessWidget {
  const _StoreBarItem({
    required this.entry,
    required this.fraction,
    required this.formatRon,
  });

  final StoreStatEntry entry;
  final double fraction;
  final String Function(double) formatRon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                entry.storeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${formatRon(entry.totalAmount)} (${entry.totalCount})',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 7,
            backgroundColor: p.surfaceSubtle,
            valueColor: AlwaysStoppedAnimation<Color>(p.accent),
          ),
        ),
        if (entry.activeAmount > 0 || entry.recoveredAmount > 0) ...[
          const SizedBox(height: 4),
          Text(
            'Activ: ${formatRon(entry.activeAmount)} • Recuperat: ${formatRon(entry.recoveredAmount)}',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 11.5,
              fontFeatures: AppTheme.tabularFigures,
            ),
          ),
        ],
      ],
    );
  }
}
