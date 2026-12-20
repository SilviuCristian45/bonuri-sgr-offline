import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/auth_service.dart';
import '../services/scan_access_service.dart';
import '../theme/app_theme.dart';

const _supportTitle = 'Susține dezvoltarea aplicației';

class ScanSupportBanner extends StatelessWidget {
  const ScanSupportBanner({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final access = ScanAccessService.instance;
    final palette = context.palette;
    return ListenableBuilder(
      listenable: access,
      builder: (context, _) {
        if (access.isUnlimited) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(
                Icons.favorite_border_rounded,
                color: palette.accent,
              ),
              title: const Text(_supportTitle),
              subtitle: const Text(
                'Ai 3 scanări gratuite pe lună. Dacă aplicația ți-a fost de folos, '
                'o poți susține cu o plată unică pentru scanări nelimitate.',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: onTap,
            ),
          ),
        );
      },
    );
  }
}

Future<void> showScanSupport(BuildContext context, {String? limitMessage}) {
  unawaited(ScanAccessService.instance.loadProduct());
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ScanSupportSheet(limitMessage: limitMessage),
  );
}

class _ScanSupportSheet extends StatelessWidget {
  const _ScanSupportSheet({this.limitMessage});

  final String? limitMessage;

  @override
  Widget build(BuildContext context) {
    final access = ScanAccessService.instance;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: access,
      builder: (context, _) {
        final price = access.price;
        final message = access.message;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  access.isUnlimited
                      ? 'Scanări nelimitate activate'
                      : _supportTitle,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (access.isUnlimited)
                  Text(
                    access.hasOwnerAccess
                        ? 'Accesul de dezvoltator este activ pe acest dispozitiv.'
                        : 'Îți mulțumesc că susții dezvoltarea aplicației!',
                  )
                else ...[
                  if (limitMessage != null) ...[
                    Text(limitMessage!),
                    const SizedBox(height: 8),
                  ],
                  const Text(
                    'Dacă aplicația ți-a fost de folos, mă poți susține cu o '
                    'plată unică. Deblochezi scanări nelimitate pe viață, fără abonament.',
                  ),
                  const SizedBox(height: 16),
                  if (access.loadingProduct)
                    const LinearProgressIndicator()
                  else if (price != null)
                    FilledButton(
                      onPressed: access.busy || access.paymentPending
                          ? null
                          : access.buy,
                      child: Text('Susține cu $price'),
                    )
                  else ...[
                    const Text(
                      'Prețul nu este disponibil momentan în magazin.',
                    ),
                    TextButton(
                      onPressed: access.loadProduct,
                      child: const Text('Reîncearcă'),
                    ),
                  ],
                  TextButton(
                    onPressed: access.busy ? null : access.restore,
                    child: const Text('Restaurează achiziția'),
                  ),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    TextButton(
                      onPressed: access.busy
                          ? null
                          : () => _redeemPromoCode(context),
                      child: const Text('Folosește un cod promoțional'),
                    ),
                  if (ScanAccessService.ownerAccessAvailable)
                    TextButton(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _OwnerPasswordDialog(),
                      ),
                      child: const Text('Acces de dezvoltator'),
                    ),
                ],
                if (message != null)
                  Semantics(liveRegion: true, child: Text(message)),
              ],
            ),
          ),
        );
      },
    );
  }
}

Future<void> _redeemPromoCode(BuildContext context) async {
  final formKey = GlobalKey<FormState>();
  var code = '';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      void submit() {
        final form = formKey.currentState!;
        if (!form.validate()) return;
        form.save();
        Navigator.of(context).pop(true);
      }

      return AlertDialog(
        title: const Text('Cod promoțional Google Play'),
        scrollable: true,
        content: Form(
          key: formKey,
          child: TextFormField(
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Cod promoțional'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Introdu codul promoțional.'
                : null,
            onSaved: (value) => code = value!.trim(),
            onFieldSubmitted: (_) => submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Anulează'),
          ),
          FilledButton(
            onPressed: submit,
            child: const Text('Validează în Google Play'),
          ),
        ],
      );
    },
  );
  if (confirmed != true || !context.mounted) return;

  final url = Uri.https('play.google.com', '/redeem', {'code': code});
  try {
    final opened = await AuthService.instance.runWithoutRelock(
      () => launchUrl(url, mode: LaunchMode.externalApplication),
    );
    if (opened) return;
  } catch (_) {
    // The device may not have an app that can handle the redemption link.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Google Play nu a putut fi deschis.')),
  );
}

class _OwnerPasswordDialog extends StatefulWidget {
  const _OwnerPasswordDialog();

  @override
  State<_OwnerPasswordDialog> createState() => _OwnerPasswordDialogState();
}

class _OwnerPasswordDialogState extends State<_OwnerPasswordDialog> {
  final _password = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    String error;
    try {
      final unlocked = await ScanAccessService.instance.unlockWithOwnerPassword(
        _password.text,
      );
      if (!mounted) return;
      if (unlocked) {
        Navigator.of(context).pop();
        return;
      }
      error = 'Parolă incorectă.';
    } catch (_) {
      error = 'Accesul nu a putut fi salvat. Încearcă din nou.';
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Acces de dezvoltator'),
    content: TextField(
      controller: _password,
      autofocus: true,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _unlock(),
      decoration: InputDecoration(labelText: 'Parolă', errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Anulează'),
      ),
      FilledButton(
        onPressed: _checking ? null : _unlock,
        child: const Text('Deblochează'),
      ),
    ],
  );
}
