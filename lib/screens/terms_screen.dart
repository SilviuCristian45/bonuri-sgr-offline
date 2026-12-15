import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';

/// Ecran afișat o singură dată la prima deschidere (după `AuthGate`)
/// până când utilizatorul acceptă termenii și condițiile.
class TermsConsentGate extends StatelessWidget {
  const TermsConsentGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hasAccepted = context.select<AppProvider, bool>(
      (p) => p.settings.hasAcceptedTerms,
    );
    if (hasAccepted) return child;
    return const _FirstLaunchTermsScreen();
  }
}

class _FirstLaunchTermsScreen extends StatelessWidget {
  const _FirstLaunchTermsScreen();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.recycling_rounded,
                            size: 48,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Bine ai venit în Bonuri SGR',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Înainte să începi, te rugăm să reții câteva informații importante:',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const _ConsentBullet(
                        icon: Icons.receipt_long_rounded,
                        title: 'Nu ține loc de bon fizic oficial',
                        subtitle:
                            'Aplicația are rol exclusiv de organizare și referință. Păstrează bonul pe hârtie acolo unde magazinul îl solicită.',
                      ),
                      const _ConsentBullet(
                        icon: Icons.account_balance_outlined,
                        title: 'Fără afiliere cu SGR sau magazine',
                        subtitle:
                            'Nu este afiliată cu RetuRO / SGR sau cu vreun lanț comercial (Lidl, Kaufland, Carrefour, Penny etc.).',
                      ),
                      const _ConsentBullet(
                        icon: Icons.volunteer_activism_rounded,
                        title: 'Proiect independent, educațional & utilitar',
                        subtitle:
                            'Creat pentru a reduce pierderea bonurilor pe hârtie și a ușura gestionarea și experiența cu sistemul SGR.',
                      ),
                      const _ConsentBullet(
                        icon: Icons.lock_outline_rounded,
                        title: '100% local și privat (Offline)',
                        subtitle:
                            'Toate bonurile, pozele și scanările OCR rămân exclusiv pe telefonul tău, fără conturi sau servere externe.',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TermsScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Citește termenii compleți'),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () => context.read<AppProvider>().acceptTerms(),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text(
                      'Am înțeles și accept',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConsentBullet extends StatelessWidget {
  const _ConsentBullet({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: colors.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Termeni și condiții'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: colors.onPrimaryContainer,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Proiect independent cu scop educațional',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Bonuri SGR este un proiect independent, creat cu scop educațional și utilitar, pentru a reduce pierderea bonurilor pe hârtie, a facilita gestionarea acestora și a ușura experiența zilnică cu sistemul de garanție-returnare.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _TermsCard(
            icon: Icons.receipt_long_rounded,
            title: '1. Nu ține loc de bon fizic original',
            body:
                'Aplicația are rol exclusiv de organizare și evidență personală a bonurilor/voucherelor SGR. '
                'Codul de bare și fotografia salvate în aplicație NU înlocuiesc oficial bonul fizic tipărit pe hârtie. '
                'Anumite magazine sau case de marcat pot solicita prezentarea bonului original pe hârtie; '
                'utilizatorul este singurul responsabil pentru păstrarea bonurilor fizice acolo unde este necesar.',
          ),
          const _TermsCard(
            icon: Icons.account_balance_outlined,
            title: '2. Lipsa oricărei afilieri oficiale',
            body:
                'Această aplicație NU este afiliată, asociată, sponsorizată, autorizată sau aprobată de '
                'Sistemul de Garanție-Returnare (RetuRO / SGR) și nici de vreun lanț comercial sau magazin '
                '(Lidl, Kaufland, Carrefour, Penny, Mega Image, Profi, Auchan, Selgros, Metro etc.). '
                'Toate denumirile și mărcile aparțin deținătorilor lor de drept și sunt utilizate strict '
                'pentru clasificarea bonurilor introduse de utilizator.',
          ),
          const _TermsCard(
            icon: Icons.volunteer_activism_rounded,
            title: '3. Scopul aplicației',
            body:
                'Bonuri SGR este un proiect independent realizat în scop educațional — și, sperăm, util '
                'în viața de zi cu zi — conceput pentru a ajuta utilizatorii să nu mai piardă bonurile SGR '
                'pe hârtie, să urmărească ușor termenele de expirare și să aibă o experiență mai simplă '
                'și mai organizată cu sistemul de reciclare.',
          ),
          const _TermsCard(
            icon: Icons.lock_outline_rounded,
            title: '4. Confidențialitate 100% locală (Offline-First)',
            body:
                'Aplicația funcționează integral offline, fără servere, fără conturi și fără servicii cloud. '
                'Toate datele — bonurile, codurile de bare, fotografiile și setările — rămân stocate exclusiv '
                'pe dispozitivul tău. Recunoașterea textului (OCR) și citirea codurilor de bare se execută '
                '100% local pe telefon.',
          ),
          const _TermsCard(
            icon: Icons.gavel_rounded,
            title: '5. Limitarea răspunderii',
            body:
                'Aplicația este oferită „ca atare”, fără garanții privind recunoașterea fără erori prin OCR '
                'sau acceptarea codurilor de bare afișate pe ecran la orice casă de marcat. '
                'Te rugăm să verifici întotdeauna suma, magazinul și data expirării după scanare și să '
                'creezi periodic un backup local ZIP din secțiunea Setări pentru a preveni pierderea datelor '
                'în cazul schimbării sau defectării telefonului.',
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'Bonuri SGR • Aplicație locală offline',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _TermsCard extends StatelessWidget {
  const _TermsCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
