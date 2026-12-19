import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../models/sgr_voucher.dart';
import '../providers/app_provider.dart';
import '../services/sgr_receipt_parser.dart';
import '../theme/app_theme.dart';

/// Rezultatul întors de [VoucherFormScreen] către apelant (`HomeScreen`) la salvare.
enum VoucherFormAction {
  /// Bonul a fost salvat și fluxul se încheie.
  saved,

  /// Bonul a fost salvat și utilizatorul dorește să scaneze imediat următorul bon cu camera.
  savedAndScanNext,
}

/// Opțiunile din dialogul afișat când bonul scanat există deja în „Șterse recent”.
enum _TrashDuplicateChoice { cancel, saveNew, restore }

/// Ecran de creare, confirmare după OCR/Batch sau editare a unui bon SGR.
///
/// Moduri de funcționare:
/// - **Editare**: când [existingVoucher] este furnizat;
/// - **Confirmare scanare / Batch**: când [parsedReceipt] (+ opțional [batchIndex]/[batchTotal]) este furnizat;
/// - **Adăugare manuală**: când ambele sunt `null` (implicit 0,50 RON și expirare +12 luni).
///
/// Invariant critic: în `dispose()`, dacă utilizatorul iese fără să salveze un bon nou scanat
/// (`!_isEditing && !_didSave`), fișierul imagine de la [savedImagePath] este șters automat de pe disc
/// pentru a evita acumularea de imagini orfane în `voucher_images/`.
class VoucherFormScreen extends StatefulWidget {
  const VoucherFormScreen({
    super.key,
    this.existingVoucher,
    this.parsedReceipt,
    this.savedImagePath,
    this.batchIndex,
    this.batchTotal,
  });

  final SgrVoucher? existingVoucher;
  final ParsedSgrReceipt? parsedReceipt;
  final String? savedImagePath;
  final int? batchIndex;
  final int? batchTotal;

  @override
  State<VoucherFormScreen> createState() => _VoucherFormScreenState();
}

class _VoucherFormScreenState extends State<VoucherFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  late TextEditingController _storeController;
  late TextEditingController _branchController;
  late TextEditingController _amountController;
  late TextEditingController _packagesController;
  late TextEditingController _barcodeController;
  late TextEditingController _notesController;

  late DateTime _issueDate;
  late DateTime _expiryDate;
  late String _barcodeType;
  String? _imagePath;
  String _rawOcrText = '';
  bool _isSaving = false;
  bool _didSave = false;
  bool _usePackageCountInput = false;

  // Marcaje roșii pentru câmpurile pe care OCR-ul nu le-a putut citi sigur din bon.
  bool _warnStore = false;
  bool _warnAmount = false;
  bool _warnIssueDate = false;
  bool _warnBarcode = false;

  static const _quickAmountPresets = <double>[2.50, 5.00, 10.00, 15.00];

  static const _barcodeTypes = <String, String>{
    'code128': 'Code 128 (standard)',
    'ean13': 'EAN-13',
    'ean8': 'EAN-8',
    'itf': 'Interleaved 2 of 5 (ITF)',
    'code39': 'Code 39',
    'qr': 'QR Code',
  };

  bool get _isEditing => widget.existingVoucher != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingVoucher;
    final parsed = widget.parsedReceipt;

    if (existing != null) {
      _storeController = TextEditingController(text: existing.storeName);
      _branchController =
          TextEditingController(text: existing.branchLocation ?? '');
      _amountController = TextEditingController(
        text: existing.amount.toStringAsFixed(2),
      );
      _packagesController = TextEditingController(
        text: '${(existing.amount / 0.50).round()}',
      );
      _barcodeController = TextEditingController(text: existing.barcodeValue);
      _notesController = TextEditingController(text: existing.notes ?? '');
      _issueDate = existing.issueDate;
      _expiryDate = existing.expiryDate;
      _barcodeType = _barcodeTypes.containsKey(existing.barcodeType)
          ? existing.barcodeType
          : 'code128';
      _imagePath = existing.imagePath;
      _rawOcrText = existing.rawOcrText;
    } else if (parsed != null) {
      _storeController = TextEditingController(
        text: parsed.storeName == 'Magazin necunoscut' ? '' : parsed.storeName,
      );
      _branchController = TextEditingController();
      _amountController = TextEditingController(
        text: parsed.amount != null ? parsed.amount!.toStringAsFixed(2) : '',
      );
      _packagesController = TextEditingController(
        text: parsed.amount != null ? '${(parsed.amount! / 0.50).round()}' : '',
      );
      _barcodeController = TextEditingController(text: parsed.barcodeValue);
      _notesController = TextEditingController();
      _issueDate = parsed.issueDate;
      _expiryDate = parsed.expiryDate;
      _barcodeType = _barcodeTypes.containsKey(parsed.barcodeType)
          ? parsed.barcodeType
          : 'code128';
      _imagePath = widget.savedImagePath;
      _rawOcrText = parsed.rawOcrText;
      _warnStore = !parsed.hasDetectedStore;
      _warnAmount = !parsed.hasDetectedAmount;
      _warnIssueDate = !parsed.hasDetectedIssueDate;
      _warnBarcode = !parsed.hasDetectedBarcode;
    } else {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      _storeController = TextEditingController();
      _branchController = TextEditingController();
      _amountController = TextEditingController(text: '0.50');
      _packagesController = TextEditingController(text: '1');
      _barcodeController = TextEditingController();
      _notesController = TextEditingController();
      _issueDate = today;
      _expiryDate = DateTime(today.year + 1, today.month, today.day);
      _barcodeType = 'code128';
      _imagePath = widget.savedImagePath;
    }
  }

  @override
  void dispose() {
    _storeController.dispose();
    _branchController.dispose();
    _amountController.dispose();
    _packagesController.dispose();
    _barcodeController.dispose();
    _notesController.dispose();

    // Curăță imaginea orfană dacă utilizatorul a anulat salvarea unui bon nou scanat.
    if (!_isEditing && !_didSave && widget.savedImagePath != null) {
      final orphan = File(widget.savedImagePath!);
      orphan.exists().then((exists) {
        if (exists) {
          orphan.delete().catchError((_) => orphan);
        }
      });
    }
    super.dispose();
  }

  void _stepAmount(double delta) {
    final current =
        double.tryParse(_amountController.text.replaceAll(',', '.')) ?? 0.0;
    final next = (current + delta).clamp(0.50, 5000.0);
    setState(() {
      _amountController.text = next.toStringAsFixed(2);
      _packagesController.text = '${(next / 0.50).round()}';
      _warnAmount = false;
    });
  }

  void _setAmountPreset(double amount) {
    setState(() {
      _amountController.text = amount.toStringAsFixed(2);
      _packagesController.text = '${(amount / 0.50).round()}';
      _warnAmount = false;
    });
  }

  void _onPackagesChanged(String raw) {
    final count = int.tryParse(raw.trim());
    if (count == null || count <= 0) {
      setState(() => _amountController.text = '');
      return;
    }
    final amount = (count * 0.50).clamp(0.50, 5000.0);
    setState(() {
      _amountController.text = amount.toStringAsFixed(2);
      _warnAmount = false;
    });
  }

  Future<void> _pickDate({required bool isIssue}) async {
    final initial = isIssue ? _issueDate : _expiryDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
      locale: const Locale('ro', 'RO'),
    );
    if (picked == null) return;
    setState(() {
      if (isIssue) {
        final wasDefaultOneYear = _expiryDate.year == _issueDate.year + 1 &&
            _expiryDate.month == _issueDate.month &&
            _expiryDate.day == _issueDate.day;
        _issueDate = picked;
        _warnIssueDate = false;
        if (wasDefaultOneYear || _expiryDate.isBefore(_issueDate)) {
          _expiryDate = DateTime(picked.year + 1, picked.month, picked.day);
        }
      } else {
        _expiryDate = picked;
      }
    });
  }

  void _applyExpiryPresetMonths(int months) {
    final totalMonths =
        (_issueDate.year * 12 + (_issueDate.month - 1)) + months;
    final newYear = totalMonths ~/ 12;
    final newMonth = (totalMonths % 12) + 1;
    final maxDay = DateTime(newYear, newMonth + 1, 0).day;
    final newDay = _issueDate.day > maxDay ? maxDay : _issueDate.day;
    setState(() {
      _expiryDate = DateTime(newYear, newMonth, newDay);
    });
  }

  void _applyExpiryPresetDays(int days) {
    setState(() {
      _expiryDate = _issueDate.add(Duration(days: days));
    });
  }

  List<String> get _activeWarningLabels {
    final list = <String>[];
    if (_warnStore) list.add('Magazin');
    if (_warnAmount) list.add('Sumă');
    if (_warnIssueDate) list.add('Dată emitere');
    if (_warnBarcode) list.add('Cod de bare');
    return list;
  }

  InputDecoration _decorateWithOcrWarning(
    InputDecoration base, {
    required bool warn,
    required String warningText,
    required AppPalette p,
  }) {
    if (!warn) return base;
    final redBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: p.danger, width: 1.5),
    );
    return base.copyWith(
      enabledBorder: redBorder,
      focusedBorder: redBorder,
      labelStyle: TextStyle(color: p.danger, fontWeight: FontWeight.w600),
      floatingLabelStyle: TextStyle(color: p.danger, fontWeight: FontWeight.w600),
      helperText: warningText,
      helperStyle: TextStyle(
        color: p.danger,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
      helperMaxLines: 2,
    );
  }

  Future<void> _save({bool scanNextAfterSave = false}) async {
    if (!_formKey.currentState!.validate()) return;

    final provider = context.read<AppProvider>();
    final barcodeValue = _barcodeController.text.trim();

    if (barcodeValue.isNotEmpty) {
      final duplicate = await provider.findDuplicateByBarcode(
        barcodeValue,
        excludeId: widget.existingVoucher?.id,
      );
      if (!mounted) return;
      if (duplicate != null) {
        final dateFmt = DateFormat('dd.MM.yyyy');
        final dupAmount =
            duplicate.amount.toStringAsFixed(2).replaceAll('.', ',');
        final statusLabel = duplicate.isUsed
            ? 'folosit'
            : (duplicate.isExpired ? 'expirat' : 'activ');
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Bon duplicat detectat'),
            content: Text(
              'Există deja un bon cu acest cod de bare:\n\n'
              '• Magazin: ${duplicate.storeName}\n'
              '• Valoare: $dupAmount RON\n'
              '• Emis la: ${dateFmt.format(duplicate.issueDate)}\n'
              '• Stare: $statusLabel\n\n'
              'Dorești să îl salvezi oricum?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Anulează'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Salvează oricum'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      } else if (!_isEditing) {
        // Bonul poate fi deja în „Șterse recent” (ex. l-ai șters și apoi l-ai scanat din nou).
        final deletedDup = await provider.findDeletedDuplicateByBarcode(
          barcodeValue,
        );
        if (!mounted) return;
        if (deletedDup != null) {
          final dateFmt = DateFormat('dd.MM.yyyy');
          final dupAmount =
              deletedDup.amount.toStringAsFixed(2).replaceAll('.', ',');
          final choice = await showDialog<_TrashDuplicateChoice>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Bon găsit în „Șterse recent”'),
              content: Text(
                'Ai șters recent un bon cu acest cod de bare:\n\n'
                '• Magazin: ${deletedDup.storeName}\n'
                '• Valoare: $dupAmount RON\n'
                '• Emis la: ${dateFmt.format(deletedDup.issueDate)}\n'
                '• Se șterge definitiv în ${deletedDup.daysLeftInTrash} zile\n\n'
                'Vrei să îl restaurezi în loc să adaugi unul nou?',
              ),
              actions: [
                TextButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop(_TrashDuplicateChoice.cancel),
                  child: const Text('Anulează'),
                ),
                TextButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop(_TrashDuplicateChoice.saveNew),
                  child: const Text('Salvează ca nou'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.of(ctx).pop(_TrashDuplicateChoice.restore),
                  child: const Text('Restaurează'),
                ),
              ],
            ),
          );
          if (!mounted) return;
          if (choice == null || choice == _TrashDuplicateChoice.cancel) return;
          if (choice == _TrashDuplicateChoice.restore) {
            setState(() => _isSaving = true);
            try {
              await provider.restoreVoucher(deletedDup);
            } finally {
              if (mounted) setState(() => _isSaving = false);
            }
            // `_didSave` rămâne false -> poza nou scanată (inutilă) e ștearsă în dispose().
            if (!mounted) return;
            Navigator.of(context).pop(
              scanNextAfterSave
                  ? VoucherFormAction.savedAndScanNext
                  : VoucherFormAction.saved,
            );
            return;
          }
        }
      }
    }

    setState(() => _isSaving = true);
    try {
      final amount =
          double.parse(_amountController.text.trim().replaceAll(',', '.'));

      final branchTrimmed = _branchController.text.trim();
      if (_isEditing) {
        final updated = widget.existingVoucher!.copyWith(
          storeName: _storeController.text.trim(),
          branchLocation: branchTrimmed.isEmpty ? null : branchTrimmed,
          clearBranchLocation: branchTrimmed.isEmpty,
          amount: amount,
          issueDate: _issueDate,
          expiryDate: _expiryDate,
          barcodeValue: barcodeValue,
          barcodeType: _barcodeType,
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          clearNotes: _notesController.text.trim().isEmpty,
        );
        await provider.updateVoucher(updated);
      } else {
        final voucher = SgrVoucher(
          id: _uuid.v4(),
          storeName: _storeController.text.trim(),
          branchLocation: branchTrimmed.isEmpty ? null : branchTrimmed,
          amount: amount,
          issueDate: _issueDate,
          expiryDate: _expiryDate,
          barcodeValue: barcodeValue,
          barcodeType: _barcodeType,
          imagePath: _imagePath,
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
          rawOcrText: _rawOcrText,
          createdAt: DateTime.now(),
        );
        await provider.addVoucher(voucher);
      }

      _didSave = true;
      if (!mounted) return;
      Navigator.of(context).pop(
        scanNextAfterSave
            ? VoucherFormAction.savedAndScanNext
            : VoucherFormAction.saved,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dateFmt = DateFormat('dd.MM.yyyy');
    final provider = context.watch<AppProvider>();
    final availableStores = provider.allAvailableStores;
    final recentBranches = provider.recentBranchesForStore(_storeController.text);

    final isBatch = widget.batchIndex != null && widget.batchTotal != null;
    final hasMoreInBatch =
        isBatch && widget.batchIndex! < widget.batchTotal!;
    final titleText = _isEditing
        ? 'Editează bon'
        : (isBatch
            ? 'Confirmă bon (${widget.batchIndex}/${widget.batchTotal})'
            : 'Confirmă bon');

    return Scaffold(
      appBar: AppBar(
        title: Text(titleText),
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (_imagePath != null && File(_imagePath!).existsSync()) ...[
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border, width: 1),
                ),
                clipBehavior: Clip.antiAlias,
                child: SizedBox(
                  height: 152,
                  width: double.infinity,
                  child: Image.file(
                    File(_imagePath!),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_activeWarningLabels.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: p.dangerSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: p.danger.withValues(alpha: 0.5),
                    width: 1,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: p.danger,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verifică câmpurile marcate cu roșu',
                            style: TextStyle(
                              color: p.danger,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Nu au putut fi citite clar de pe bon: ${_activeWarningLabels.join(', ')}.',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _storeController.text),
              optionsBuilder: (textEditingValue) {
                final q = textEditingValue.text.trim().toLowerCase();
                if (q.isEmpty) return availableStores;
                return availableStores.where(
                  (s) => s.toLowerCase().contains(q),
                );
              },
              onSelected: (selection) {
                setState(() {
                  _storeController.text = selection;
                  _warnStore = false;
                });
              },
              fieldViewBuilder: (ctx, controller, focusNode, onSubmit) {
                controller.addListener(() {
                  if (_storeController.text != controller.text) {
                    _storeController.text = controller.text;
                  }
                });
                return TextFormField(
                  controller: controller,
                  focusNode: focusNode,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (val) {
                    if (_warnStore && val.trim().isNotEmpty) {
                      setState(() => _warnStore = false);
                    }
                  },
                  decoration: _decorateWithOcrWarning(
                    InputDecoration(
                      labelText: 'Magazin',
                      hintText: 'ex. Supermarket, Magazin local',
                      prefixIcon: Icon(
                        Icons.storefront_outlined,
                        color: _warnStore ? p.danger : null,
                      ),
                    ),
                    warn: _warnStore,
                    warningText: 'Magazin necitit din bon — completează manual',
                    p: p,
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Introdu numele magazinului';
                    }
                    return null;
                  },
                );
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _branchController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: 'Filială / Locație (opțional)',
                hintText: 'ex. Militari, Piața Sudului, AFI',
                prefixIcon: const Icon(Icons.place_outlined),
                suffixIcon: _branchController.text.isNotEmpty
                    ? IconButton(
                        tooltip: 'Șterge locația',
                        onPressed: () =>
                            setState(() => _branchController.clear()),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (recentBranches.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: recentBranches.map((branch) {
                  final selected = _branchController.text.trim().toLowerCase() ==
                      branch.toLowerCase();
                  return ChoiceChip(
                    label: Text(branch),
                    selected: selected,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      setState(() {
                        _branchController.text = selected ? '' : branch;
                      });
                    },
                  );
                }).toList(),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _usePackageCountInput
                      ? TextFormField(
                          controller: _packagesController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Nr. ambalaje SGR',
                            hintText: 'ex. 14',
                            prefixIcon: const Icon(Icons.recycling_rounded),
                            suffixText: _amountController.text.isNotEmpty
                                ? '= ${_amountController.text.replaceAll('.', ',')} RON'
                                : '× 0,50 RON',
                          ),
                          onChanged: _onPackagesChanged,
                          validator: (_) {
                            final parsed = double.tryParse(
                              _amountController.text.trim().replaceAll(',', '.'),
                            );
                            if (parsed == null || parsed <= 0) {
                              return 'Introdu un număr valid de ambalaje';
                            }
                            return null;
                          },
                        )
                      : TextFormField(
                          controller: _amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                          decoration: _decorateWithOcrWarning(
                            InputDecoration(
                              labelText: 'Sumă (RON)',
                              hintText: 'ex. 3.50',
                              prefixIcon: Icon(
                                Icons.payments_outlined,
                                color: _warnAmount ? p.danger : null,
                              ),
                              suffixText: 'RON',
                            ),
                            warn: _warnAmount,
                            warningText: 'Sumă necitită din bon — completează',
                            p: p,
                          ),
                          onChanged: (val) {
                            final parsed =
                                double.tryParse(val.trim().replaceAll(',', '.'));
                            if (parsed != null && parsed > 0) {
                              _packagesController.text =
                                  '${(parsed / 0.50).round()}';
                              if (_warnAmount) {
                                setState(() => _warnAmount = false);
                              }
                            }
                          },
                          validator: (val) {
                            if (val == null || val.trim().isEmpty) {
                              return 'Introdu suma';
                            }
                            final parsed =
                                double.tryParse(val.trim().replaceAll(',', '.'));
                            if (parsed == null || parsed <= 0) {
                              return 'Sumă invalidă';
                            }
                            return null;
                          },
                        ),
                ),
                const SizedBox(width: 10),
                Column(
                  children: [
                    Row(
                      children: [
                        _StepperButton(
                          tooltip: '-0,50 RON',
                          icon: Icons.remove_rounded,
                          onPressed: () => _stepAmount(-0.50),
                        ),
                        const SizedBox(width: 6),
                        _StepperButton(
                          tooltip: '+0,50 RON',
                          icon: Icons.add_rounded,
                          onPressed: () => _stepAmount(0.50),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '±0,50 RON',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: 11,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ..._quickAmountPresets.map(
                  (preset) => ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${preset.toStringAsFixed(2).replaceAll('.', ',')} RON',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                    onPressed: () => _setAmountPreset(preset),
                  ),
                ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.recycling_rounded, size: 15),
                  label: const Text(
                    'Nr. ambalaje',
                    style: TextStyle(fontSize: 12),
                  ),
                  selected: _usePackageCountInput,
                  onSelected: (selected) {
                    setState(() {
                      _usePackageCountInput = selected;
                      final current = double.tryParse(
                        _amountController.text.trim().replaceAll(',', '.'),
                      );
                      if (current != null && current > 0) {
                        _packagesController.text =
                            '${(current / 0.50).round()}';
                      }
                    });
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _DateTile(
                    label: 'Dată emitere',
                    value: dateFmt.format(_issueDate),
                    hasWarning: _warnIssueDate,
                    warningText: 'Necitită (pusă data de azi)',
                    onTap: () => _pickDate(isIssue: true),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _DateTile(
                    label: 'Dată expirare',
                    value: dateFmt.format(_expiryDate),
                    onTap: () => _pickDate(isIssue: false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text('+30 zile'),
                  onPressed: () => _applyExpiryPresetDays(30),
                ),
                ActionChip(
                  label: const Text('+6 luni'),
                  onPressed: () => _applyExpiryPresetMonths(6),
                ),
                ActionChip(
                  label: const Text('+12 luni'),
                  onPressed: () => _applyExpiryPresetMonths(12),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _barcodeController,
              style: const TextStyle(
                fontFeatures: AppTheme.tabularFigures,
              ),
              onChanged: (val) {
                if (_warnBarcode && val.trim().isNotEmpty) {
                  setState(() => _warnBarcode = false);
                }
              },
              decoration: _decorateWithOcrWarning(
                InputDecoration(
                  labelText: 'Cod de bare',
                  hintText: 'Valoare numerică sau alfanumerică',
                  prefixIcon: Icon(
                    Icons.qr_code_rounded,
                    color: _warnBarcode ? p.danger : null,
                  ),
                ),
                warn: _warnBarcode,
                warningText:
                    'Cod de bare necitit — verifică poza sau introdu manual',
                p: p,
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _barcodeType,
              decoration: const InputDecoration(
                labelText: 'Format cod de bare',
                prefixIcon: Icon(Icons.view_week_outlined),
              ),
              items: _barcodeTypes.entries
                  .map(
                    (e) => DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _barcodeType = val);
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notițe (opțional)',
                hintText: 'Detalii utile pentru tine',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            if (_rawOcrText.trim().isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(
                    'Text OCR detectat',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: SelectableText(
                          _rawOcrText,
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : () => _save(),
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        hasMoreInBatch
                            ? Icons.arrow_forward_rounded
                            : Icons.check_rounded,
                        size: 20,
                      ),
                label: Text(
                  _isEditing
                      ? 'Salvează modificările'
                      : (hasMoreInBatch
                          ? 'Salvează și următorul (${widget.batchTotal! - widget.batchIndex!} rămase)'
                          : 'Salvează bonul'),
                ),
              ),
            ),
            if (!_isEditing && !isBatch && widget.parsedReceipt != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _isSaving
                      ? null
                      : () => _save(scanNextAfterSave: true),
                  icon: const Icon(Icons.camera_alt_outlined, size: 19),
                  label: const Text('Salvează și scanează alt bon'),
                ),
              ),
            ],
          ],
          ),
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: p.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 20, color: p.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.label,
    required this.value,
    required this.onTap,
    this.hasWarning = false,
    this.warningText,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final bool hasWarning;
  final String? warningText;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final redBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: p.danger, width: 1.5),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          labelStyle: hasWarning
              ? TextStyle(color: p.danger, fontWeight: FontWeight.w600)
              : null,
          enabledBorder: hasWarning ? redBorder : null,
          focusedBorder: hasWarning ? redBorder : null,
          helperText: hasWarning ? warningText : null,
          helperStyle: hasWarning
              ? TextStyle(
                  color: p.danger,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                )
              : null,
          helperMaxLines: 2,
          suffixIcon: Icon(
            Icons.calendar_today_outlined,
            size: 17,
            color: hasWarning ? p.danger : null,
          ),
        ),
        child: Text(
          value,
          style: TextStyle(
            color: hasWarning ? p.danger : p.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ),
    );
  }
}
