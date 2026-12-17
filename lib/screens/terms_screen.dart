import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../theme/app_theme.dart';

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
    final p = context.palette;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: p.border, width: 1),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Image.asset(
                            'assets/icon/app_icon.png',
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              color: p.accentSoft,
                              child: Icon(
                                Icons.recycling_rounded,
                                size: 32,
                                color: p.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'Bine ai venit în Bonuri Garanție',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Înainte să începi, te rugăm să reții câteva informații importante:',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Card(
                        child: Column(
                          children: [
                            const _ConsentRow(
                              icon: Icons.receipt_long_outlined,
                              title: 'Nu ține loc de bon fizic oficial',
                              subtitle:
                                  'Aplicația are rol exclusiv de organizare și referință. Păstrează bonul pe hârtie acolo unde magazinul îl solicită.',
                            ),
                            Divider(color: p.border, height: 1),
                            const _ConsentRow(
                              icon: Icons.account_balance_outlined,
                              title: 'Aplicație independentă',
                              subtitle:
                                  'Aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale.',
                            ),
                            Divider(color: p.border, height: 1),
                            const _ConsentRow(
                              icon: Icons.volunteer_activism_outlined,
                              title: 'Scop educațional și utilitar',
                              subtitle:
                                  'Proiect independent creat pentru a reduce pierderea bonurilor pe hârtie și a ușura gestionarea și experiența cu sistemul de garanție-returnare.',
                            ),
                            Divider(color: p.border, height: 1),
                            const _ConsentRow(
                              icon: Icons.lock_outline_rounded,
                              title: 'Offline implicit • Sync E2EE opțional',
                              subtitle:
                                  'Implicit, toate bonurile, pozele și scanările OCR rămân 100% pe telefon. Opțional, poți activa din Setări sincronizarea criptată end-to-end (ex. bonuri.duckdns.org sau server propriu).',
                            ),
                          ],
                        ),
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
                  icon: const Icon(Icons.description_outlined, size: 17),
                  label: const Text('Citește termenii compleți'),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () => context.read<AppProvider>().acceptTerms(),
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: const Text('Am înțeles și accept'),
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

class _ConsentRow extends StatelessWidget {
  const _ConsentRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.all(15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: p.accent, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pagina completă „Termeni și condiții”, accesibilă din `TermsConsentGate` și `SettingsScreen`.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Termeni și condiții'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: p.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.info_outline_rounded,
                        color: p.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Proiect independent cu scop educațional',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Bonuri Garanție este o aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale, creată cu scop educațional și utilitar pentru a reduce pierderea bonurilor pe hârtie și a ușura gestionarea acestora.',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const _TermsCard(
            icon: Icons.receipt_long_outlined,
            title: '1. Nu ține loc de bon fizic original',
            body:
                'Aplicația are rol exclusiv de organizare și evidență personală a bonurilor/voucherelor de garanție-returnare. '
                'Codul de bare și fotografia salvate în aplicație NU înlocuiesc oficial bonul fizic tipărit pe hârtie. '
                'Anumite magazine sau case de marcat pot solicita prezentarea bonului original pe hârtie; '
                'utilizatorul este singurul responsabil pentru păstrarea bonurilor fizice acolo unde este necesar.',
          ),
          const _TermsCard(
            icon: Icons.account_balance_outlined,
            title: '2. Lipsa oricărei afilieri oficiale',
            body:
                'Aplicație independentă, neafiliată cu RetuRO sau cu lanțurile comerciale. '
                'Această aplicație NU este asociată, sponsorizată, autorizată sau aprobată de '
                'Sistemul de Garanție-Returnare (RetuRO) și nici de vreun comerciant sau supermarket. '
                'Denumirile magazinelor introduse sau detectate din bonurile utilizatorului aparțin '
                'deținătorilor lor de drept și sunt utilizate strict pentru organizarea personală.',
          ),
          const _TermsCard(
            icon: Icons.volunteer_activism_outlined,
            title: '3. Scopul aplicației',
            body:
                'Bonuri Garanție este un proiect independent realizat în scop educațional — și, sperăm, util '
                'în viața de zi cu zi — conceput pentru a ajuta utilizatorii să nu mai piardă bonurile '
                'pe hârtie, să urmărească ușor termenele de expirare și să aibă o experiență mai simplă '
                'și mai organizată cu sistemul de reciclare.',
          ),
          const _TermsCard(
            icon: Icons.lock_outline_rounded,
            title: '4. Confidențialitate locală & Sincronizare opțională E2EE',
            body:
                'Implicit, sincronizarea este DEZACTIVATĂ, iar aplicația funcționează 100% offline, fără conturi '
                'și fără a trimite date pe internet. Recunoașterea textului (OCR) și citirea codurilor de bare '
                'se execută exclusiv local pe telefon.\n\n'
                'Opțional, dacă alegi explicit să activezi sincronizarea din Setări, poți folosi serverul '
                'găzduit la bonuri.duckdns.org (sau propria ta instanță self-hosted). Datele și imaginile sunt '
                'criptate end-to-end pe telefon (AES-256-GCM) cu cheia ta privată înainte de a fi trimise — '
                'serverul stochează doar date criptate pe care nu le poate citi și le poți șterge definitiv oricând din Setări.',
          ),
          const _TermsCard(
            icon: Icons.gavel_outlined,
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
              'Bonuri Garanție • Aplicație locală offline',
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
        ],
        ),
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
    final p = context.palette;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 19, color: p.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              body,
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
