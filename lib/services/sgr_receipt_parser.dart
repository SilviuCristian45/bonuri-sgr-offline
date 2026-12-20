import 'package:flutter/foundation.dart';

/// Rezultatul imutabil al parsării textului OCR + codului de bare al unui bon SGR.
@immutable
class ParsedSgrReceipt {
  const ParsedSgrReceipt({
    required this.storeName,
    required this.isKnownStore,
    required this.amount,
    required this.issueDate,
    required this.expiryDate,
    required this.barcodeValue,
    required this.barcodeType,
    required this.rawOcrText,
    this.isLikelyReceipt = true,
    this.hasDetectedStore = true,
    this.hasDetectedAmount = true,
    this.hasDetectedIssueDate = true,
    this.hasDetectedExpiry = true,
    this.hasDetectedBarcode = true,
  });

  final String storeName;
  final bool isKnownStore;
  final double? amount;
  final DateTime issueDate;
  final DateTime expiryDate;
  final String barcodeValue;
  final String barcodeType;
  final String rawOcrText;
  final bool isLikelyReceipt;

  /// Indică pentru fiecare câmp dacă a fost citit efectiv din bon (vs. lipsă / fallback).
  final bool hasDetectedStore;
  final bool hasDetectedAmount;
  final bool hasDetectedIssueDate;
  final bool hasDetectedExpiry;
  final bool hasDetectedBarcode;

  bool get hasMissingFields =>
      !hasDetectedStore ||
      !hasDetectedAmount ||
      !hasDetectedIssueDate ||
      !hasDetectedBarcode;
}

/// Parser pur Dart (fără dependențe native, ușor de testat unitar) pentru bonuri SGR din România.
///
/// Extrage din textul OCR brut și codul de bare opțional:
/// - **Magazinul** ([detectStore]): 4 niveluri — pattern-uri cunoscute -> indicii combinate
///   (ex. Tomra + 12 luni => Lidl) -> magazine personalizate -> fallback universal din antet;
/// - **Suma în RON** ([detectAmount]): 4 regex-uri cu scoring (prioritate + bonus +25 pt multipli de 0,50 RON);
/// - **Data emiterii și expirării** ([detectIssueDate], [detectExpiryDate]): suportă `DD-MMM-YYYY`
///   (RO/EN), `YYYY-MM-DD`, `DD.MM.YYYY`, durate explicite (`12 luni`, `1 an`, `30 zile`) și default `+12 luni`;
/// - **Codul de bare** ([detectBarcodeFromOcr]): fallback numeric de 16–24 cifre dacă ML Kit nu l-a citit;
/// - **Validarea** ([_evaluateIsLikelyReceipt]): respinge poze aleatorii fără legătură cu un bon.
///
/// Pentru a adăuga un magazin nou: adaugă numele în [knownStores], regex-urile în [_storePatterns]
/// și un test în `test/sgr_receipt_parser_test.dart`.
class SgrReceiptParser {
  static const List<String> knownStores = [
    'Lidl',
    'Kaufland',
    'Carrefour',
    'Penny',
    'Mega Image',
    'Profi',
    'Auchan',
    'Selgros',
    'Metro',
    'LaDoiPași',
    'Supeco',
    'Annabella',
    'Diana',
  ];

  static final Map<String, List<RegExp>> _storePatterns = {
    'Lidl': [
      RegExp(r'\blidl\b', caseSensitive: false),
      RegExp(r'l[i1l]dl\s*discount', caseSensitive: false),
      RegExp(r'lidl\s*romania', caseSensitive: false),
    ],
    'Kaufland': [
      RegExp(r'\bkaufland\b', caseSensitive: false),
      RegExp(r'kaufl[a@]nd', caseSensitive: false),
      RegExp(r'sa\s+reciclezi\s+e\s+mai\s+usor\s+decat\s+crezi', caseSensitive: false),
      RegExp(r'kaufland\s*card', caseSensitive: false),
    ],
    'Carrefour': [
      RegExp(r'\bcarrefour\b', caseSensitive: false),
      RegExp(r'carref[o0]ur', caseSensitive: false),
      RegExp(r'aplicatia\s+carrefour', caseSensitive: false),
      RegExp(r'act\s+for\s+good', caseSensitive: false),
    ],
    'Penny': [
      RegExp(r'\bpenny\b', caseSensitive: false),
      RegExp(r'penny\s*market', caseSensitive: false),
      RegExp(r'rewe\s+romania', caseSensitive: false),
      RegExp(r'penny\s*card', caseSensitive: false),
    ],
    'Mega Image': [
      RegExp(r'mega\s*image', caseSensitive: false),
      RegExp(r'shop\s*&\s*go', caseSensitive: false),
      RegExp(r'connect\s*card', caseSensitive: false),
    ],
    'Profi': [
      RegExp(r'\bprofi\b', caseSensitive: false),
      RegExp(r'profi\s*rom\s*food', caseSensitive: false),
    ],
    'Auchan': [
      RegExp(r'\bauchan\b', caseSensitive: false),
      RegExp(r'myclub\s*auchan', caseSensitive: false),
    ],
    'Selgros': [
      RegExp(r'\bselgros\b', caseSensitive: false),
      RegExp(r'selgros\s*cash', caseSensitive: false),
    ],
    'Metro': [
      RegExp(r'\bmetro\b', caseSensitive: false),
      RegExp(r'metro\s*cash\s*&\s*carry', caseSensitive: false),
    ],
    'LaDoiPași': [
      RegExp(r'la\s*doi\s*pasi', caseSensitive: false),
      RegExp(r'ladoipasi', caseSensitive: false),
    ],
    'Supeco': [
      RegExp(r'\bsupeco\b', caseSensitive: false),
    ],
    'Annabella': [
      RegExp(r'\bannabella\b', caseSensitive: false),
      RegExp(r'\banabella\b', caseSensitive: false),
    ],
    'Diana': [
      RegExp(r'\bmagazin\s*diana\b', caseSensitive: false),
      RegExp(r'\bdiana\s*s\.?r\.?l\.?\b', caseSensitive: false),
      RegExp(r'\bdiana\b', caseSensitive: false),
    ],
  };

  static const Map<String, int> _monthMap = {
    'JAN': 1,
    'IAN': 1,
    'IANUARIE': 1,
    'JANUARY': 1,
    'FEB': 2,
    'FEBRUARIE': 2,
    'FEBRUARY': 2,
    'MAR': 3,
    'MARTIE': 3,
    'MARCH': 3,
    'APR': 4,
    'APRILIE': 4,
    'APRIL': 4,
    'MAY': 5,
    'MAI': 5,
    'JUN': 6,
    'IUN': 6,
    'IUNIE': 6,
    'JUNE': 6,
    'JUL': 7,
    'IUL': 7,
    'IULIE': 7,
    'JULY': 7,
    'AUG': 8,
    'AUGUST': 8,
    'SEP': 9,
    'SEPT': 9,
    'SEPTEMBRIE': 9,
    'SEPTEMBER': 9,
    'OCT': 10,
    'OCTOMBRIE': 10,
    'OCTOBER': 10,
    'NOV': 11,
    'NOI': 11,
    'NOIEMBRIE': 11,
    'NOVEMBER': 11,
    'DEC': 12,
    'DECEMBRIE': 12,
    'DECEMBER': 12,
  };

  static const _dateDigitAliases = {
    'O': '0',
    'D': '0',
    'Q': '0',
    'I': '1',
    'L': '1',
    '|': '1',
    'Z': '2',
    'S': '5',
    'G': '6',
    'B': '8',
  };
  static const _dateDigit = r'[0-9ODQIL|ZSGB]';
  static const _dateTokenStart = r'(?<![A-Za-z0-9|])';
  static const _dateTokenEnd = r'(?![A-Za-z0-9|])';

  static final List<RegExp> _ignoredHeaderPatterns = [
    RegExp(r'^(bon|voucher|tichet|cupon)\b', caseSensitive: false),
    RegExp(r'\bsgr\b', caseSensitive: false),
    RegExp(r'garantie|returnare|returo', caseSensitive: false),
    RegExp(r'tomra|rvm\s*x|proline|envipco|sielaff', caseSensitive: false),
    RegExp(r'^(total|valoare|suma|data|ora|cod|nr\.?|str\.?|cui|cif)\b', caseSensitive: false),
    RegExp(r'^[\d\s\.,:\-/]+$'),
    RegExp(r'\bron\b|\blei\b', caseSensitive: false),
    RegExp(r'valabil|expir|recicl', caseSensitive: false),
  ];

  /// Parsează textul OCR și codul de bare opțional detectat prin ML Kit.
  static ParsedSgrReceipt parse({
    required String ocrText,
    String? scannedBarcodeValue,
    String? scannedBarcodeType,
    DateTime? referenceDate,
    List<String> customStores = const [],
  }) {
    final now = referenceDate ?? DateTime.now();
    final normalized = _removeDiacritics(ocrText);

    final storeResult = detectStore(
      ocrText: ocrText,
      normalizedText: normalized,
      customStores: customStores,
    );
    final amount = detectAmount(normalized);
    final explicitIssueDate = _detectExplicitIssueDate(normalized);
    final today = DateTime(now.year, now.month, now.day);
    final issueDate = explicitIssueDate ?? today;
    final expiryResult = _detectExpiryDateWithFlag(normalized, issueDate);
    final expiryDate = expiryResult.$1;

    final barcodeValue = (scannedBarcodeValue != null &&
            scannedBarcodeValue.trim().isNotEmpty)
        ? scannedBarcodeValue.trim()
        : detectBarcodeFromOcr(normalized);
    final barcodeType = (scannedBarcodeType != null &&
            scannedBarcodeType.trim().isNotEmpty)
        ? scannedBarcodeType.trim()
        : _inferBarcodeType(barcodeValue);

    final isLikely = _evaluateIsLikelyReceipt(
      normalizedText: normalized,
      isKnownStore: storeResult.$2,
      amount: amount,
      barcodeValue: barcodeValue,
      hasExplicitDate: explicitIssueDate != null || _extractFirstDate(normalized) != null,
    );

    final hasDetectedStore =
        storeResult.$1.trim().isNotEmpty && storeResult.$1 != 'Magazin necunoscut';

    return ParsedSgrReceipt(
      storeName: storeResult.$1,
      isKnownStore: storeResult.$2,
      amount: amount,
      issueDate: issueDate,
      expiryDate: expiryDate,
      barcodeValue: barcodeValue,
      barcodeType: barcodeType,
      rawOcrText: ocrText,
      isLikelyReceipt: isLikely,
      hasDetectedStore: hasDetectedStore,
      hasDetectedAmount: amount != null,
      hasDetectedIssueDate: explicitIssueDate != null,
      hasDetectedExpiry: expiryResult.$2,
      hasDetectedBarcode: barcodeValue.isNotEmpty,
    );
  }

  static final RegExp _receiptKeywordPattern = RegExp(
    r'\b(sgr|returo|voucher|bon|tichet|cupon|garantie|returnare|tomra|rvm|proline|envipco|sielaff|recicl\w*|ambalaj\w*|valabil\w*|expir\w*|total|valoare|ron|lei)\b',
    caseSensitive: false,
  );

  /// Determină dacă imaginea analizată pare să fie un bon/voucher SGR
  /// (și nu o poză aleatorie din galerie fără legătură cu un bon).
  static bool _evaluateIsLikelyReceipt({
    required String normalizedText,
    required bool isKnownStore,
    required double? amount,
    required String barcodeValue,
    required bool hasExplicitDate,
  }) {
    final trimmed = normalizedText.trim();

    // Dacă există cod de bare detectat (ML Kit sau 16-24 cifre OCR), acceptăm.
    if (barcodeValue.isNotEmpty) return true;

    // Fără cod de bare și fără text OCR => sigur nu e un bon.
    if (trimmed.isEmpty) return false;

    final keywordCount = _receiptKeywordPattern.allMatches(trimmed).length;

    // Sumă detectată + cel puțin un indiciu de bon/magazin
    if (amount != null && (isKnownStore || keywordCount >= 1 || hasExplicitDate)) {
      return true;
    }

    // Magazin cunoscut + cel puțin un indiciu de bon sau o dată
    if (isKnownStore && (keywordCount >= 1 || hasExplicitDate)) {
      return true;
    }

    // Cel puțin 2 cuvinte-cheie specifice bonurilor SGR (chiar dacă suma nu a fost citită)
    if (keywordCount >= 2) {
      return true;
    }

    return false;
  }

  /// Returnează `(storeName, isKnownStore)`.
  static (String, bool) detectStore({
    required String ocrText,
    String? normalizedText,
    List<String> customStores = const [],
  }) {
    final norm = normalizedText ?? _removeDiacritics(ocrText);

    // 1. Verifică magazinele cunoscute prin reguli directe și indicii secundare.
    for (final entry in _storePatterns.entries) {
      for (final pattern in entry.value) {
        if (pattern.hasMatch(norm)) {
          return (entry.key, true);
        }
      }
    }

    // 2. Indicii combinate pentru bonuri unde logo-ul grafic nu este citit de OCR.
    final hasTomra = RegExp(r'\btomra\b', caseSensitive: false).hasMatch(norm);
    final hasLidlValidity = RegExp(
      r'valabilitate\s+voucher\s+12\s+luni',
      caseSensitive: false,
    ).hasMatch(norm);
    if (hasTomra && hasLidlValidity) {
      return ('Lidl', true);
    }

    // 3. Verifică magazinele personalizate salvate anterior de utilizator.
    for (final custom in customStores) {
      final trimmed = custom.trim();
      if (trimmed.length < 3) continue;
      final normCustom = _removeDiacritics(trimmed);
      if (RegExp(
        RegExp.escape(normCustom),
        caseSensitive: false,
      ).hasMatch(norm)) {
        return (trimmed, true);
      }
    }

    // 4. Suport universal: extrage numele probabil din primele linii ale bonului.
    final lines = ocrText
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.length >= 3)
        .take(8)
        .toList();

    for (final line in lines) {
      final normLine = _removeDiacritics(line);
      final isIgnored = _ignoredHeaderPatterns.any((p) => p.hasMatch(normLine));
      if (isIgnored) continue;

      // Curăță prefixe/sufixe juridice (ex: "S.C. MARKET ABC S.R.L." -> "Market Abc")
      var cleaned = line
          .replaceAll(RegExp(r'^\s*S\.?C\.?\s+', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+S\.?R\.?L\.?\s*$', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+S\.?A\.?\s*$', caseSensitive: false), '')
          .replaceAll(RegExp(r'[^\p{L}\p{N}\s&\-\.]', unicode: true), '')
          .trim();

      if (cleaned.length >= 3 && RegExp(r'[A-Za-z]').hasMatch(_removeDiacritics(cleaned))) {
        return (_toSmartTitleCase(cleaned), false);
      }
    }

    return ('Magazin necunoscut', false);
  }

  /// Detectează suma în RON, prioritizând liniile cu Total/RON și multiplii de 0.50 RON.
  static double? detectAmount(String normalizedText) {
    final candidates = <_AmountCandidate>[];

    // Pattern 1: "Total: 9,00 RON", "TOTAL 3.50", "Valoare: 1,50 RON"
    final totalPattern = RegExp(
      r'(?:total|valoare|suma|voucher|garantie)\s*[:=\-]?\s*(?:ron|lei)?\s*(\d{1,4}[,\.]\d{2})\s*(?:ron|lei)?',
      caseSensitive: false,
    );
    for (final m in totalPattern.allMatches(normalizedText)) {
      final val = _parseDecimal(m.group(1));
      if (val != null && val > 0 && val <= 5000) {
        candidates.add(_AmountCandidate(val, priority: 100));
      }
    }

    // Pattern 2: "RON 1.50" sau "RON 1,50" sau "LEI 2.00"
    final currencyFirst = RegExp(
      r'\b(?:ron|lei)\s*[:\-]?\s*(\d{1,4}[,\.]\d{2})\b',
      caseSensitive: false,
    );
    for (final m in currencyFirst.allMatches(normalizedText)) {
      final val = _parseDecimal(m.group(1));
      if (val != null && val > 0 && val <= 5000) {
        candidates.add(_AmountCandidate(val, priority: 80));
      }
    }

    // Pattern 3: "0,50 RON", "9,00RON", "3.00 LEI"
    final currencyAfter = RegExp(
      r'\b(\d{1,4}[,\.]\d{2})\s*(?:ron|lei)\b',
      caseSensitive: false,
    );
    for (final m in currencyAfter.allMatches(normalizedText)) {
      final val = _parseDecimal(m.group(1));
      if (val != null && val > 0 && val <= 5000) {
        candidates.add(_AmountCandidate(val, priority: 80));
      }
    }

    // Pattern 4: Fallback — orice sumă cu 2 zecimale multiplu de 0.50
    if (candidates.isEmpty) {
      final generic = RegExp(r'(?<!\d)(\d{1,4}[,\.]\d{2})(?!\d)');
      for (final m in generic.allMatches(normalizedText)) {
        final val = _parseDecimal(m.group(1));
        if (val != null && val >= 0.50 && val <= 5000 && _isSgrMultiple(val)) {
          candidates.add(_AmountCandidate(val, priority: 30));
        }
      }
    }

    if (candidates.isEmpty) return null;

    // Sortează: prioritate mai mare + bonus pentru multipli de 0.50 RON + valoare mai mare la egalitate
    // (ex. pe bon pot apărea linii individuale 0.50 RON și Total 9.00 RON).
    candidates.sort((a, b) {
      final scoreA = a.priority + (_isSgrMultiple(a.value) ? 25 : 0);
      final scoreB = b.priority + (_isSgrMultiple(b.value) ? 25 : 0);
      if (scoreB != scoreA) return scoreB.compareTo(scoreA);
      return b.value.compareTo(a.value);
    });

    return candidates.first.value;
  }

  static DateTime? _detectExplicitIssueDate(String normalizedText) {
    // Ignoră datele aflate explicit după "valabil pana la" / "expira"
    final filteredText = _stripExpiryDateClauses(normalizedText);
    return _extractFirstDate(filteredText) ?? _extractFirstDate(normalizedText);
  }

  /// Detectează data emiterii în formatele Tomra / RVM X Proline / standard RO.
  static DateTime detectIssueDate(String normalizedText, {DateTime? fallback}) {
    final now = fallback ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _detectExplicitIssueDate(normalizedText) ?? today;
  }

  /// Detectează data expirării (explicită sau din durata "12 luni", "1 an", "6 luni", "30 zile").
  /// Default: +12 luni de la data emiterii.
  static DateTime detectExpiryDate(String normalizedText, DateTime issueDate) {
    return _detectExpiryDateWithFlag(normalizedText, issueDate).$1;
  }

  static (DateTime, bool) _detectExpiryDateWithFlag(
    String normalizedText,
    DateTime issueDate,
  ) {
    // 1. Caută dată explicită de expirare: "Valabil pana la 10.03.2025", "Expira: 10-FEB-2025"
    final explicitExpPattern = RegExp(
      r'(?:valabil\s+pana\s+la|expira(?:\s+la)?|expiry|valid\s+until)\s*[:\-]?\s*([^\n]{6,25})',
      caseSensitive: false,
    );
    final explicitMatch = explicitExpPattern.firstMatch(normalizedText);
    if (explicitMatch != null) {
      final parsed = _extractFirstDate(explicitMatch.group(1) ?? '');
      if (parsed != null && !parsed.isBefore(issueDate)) {
        return (parsed, true);
      }
    }

    // 2. Caută durata în luni (ex: "12 luni", "6 luni")
    final monthsMatch = RegExp(
      r'\b(\d{1,2})\s*(?:luni|luna|months?)\b',
      caseSensitive: false,
    ).firstMatch(normalizedText);
    if (monthsMatch != null) {
      final months = int.tryParse(monthsMatch.group(1)!);
      if (months != null && months > 0 && months <= 60) {
        return (_addMonths(issueDate, months), true);
      }
    }

    // 3. Caută durata în ani (ex: "1 an", "2 ani")
    final yearsMatch = RegExp(
      r'\b(\d{1,2})\s*(?:an|ani|years?)\b',
      caseSensitive: false,
    ).firstMatch(normalizedText);
    if (yearsMatch != null) {
      final years = int.tryParse(yearsMatch.group(1)!);
      if (years != null && years > 0 && years <= 5) {
        return (_addMonths(issueDate, years * 12), true);
      }
    }

    // 4. Caută durata în zile (ex: "30 zile", "90 de zile")
    final daysMatch = RegExp(
      r'\b(\d{1,3})\s*(?:de\s+)?(?:zile|days?)\b',
      caseSensitive: false,
    ).firstMatch(normalizedText);
    if (daysMatch != null) {
      final days = int.tryParse(daysMatch.group(1)!);
      if (days != null && days > 0 && days <= 1095) {
        return (issueDate.add(Duration(days: days)), true);
      }
    }

    // Default SGR România: 12 luni de la data emiterii (fallback).
    return (_addMonths(issueDate, 12), false);
  }

  /// Fallback OCR pentru codul de bare: extrage un șir numeric de 16-24 cifre.
  static String detectBarcodeFromOcr(String normalizedText) {
    final lines = normalizedText.split(RegExp(r'\r?\n'));
    String best = '';

    for (final line in lines) {
      // Caută direct 16-24 cifre consecutive
      final direct = RegExp(r'\b(\d{16,24})\b').firstMatch(line);
      if (direct != null) {
        final candidate = direct.group(1)!;
        if (candidate.length > best.length) {
          best = candidate;
        }
        continue;
      }

      // Caută grupuri de cifre separate prin spații (frecvent sub codurile de bare)
      final compact = line.replaceAll(RegExp(r'[\s\-]'), '');
      if (RegExp(r'^\d{16,24}$').hasMatch(compact)) {
        if (compact.length > best.length) {
          best = compact;
        }
      }
    }

    return best;
  }

  static String _inferBarcodeType(String value) {
    if (value.isEmpty) return 'code128';
    if (RegExp(r'^\d{13}$').hasMatch(value)) return 'ean13';
    if (RegExp(r'^\d{8}$').hasMatch(value)) return 'ean8';
    return 'code128';
  }

  static String _stripExpiryDateClauses(String text) {
    return text.replaceAll(
      RegExp(
        r'(?:valabil\s+pana\s+la|expira(?:\s+la)?|expiry|valid\s+until)\s*[:\-]?\s*[^\n]{0,30}',
        caseSensitive: false,
      ),
      ' ',
    );
  }

  static DateTime? _extractFirstDate(String text) {
    final dateText = text.replaceAll(RegExp(r'[‐‑‒–—−]'), '-');
    final dayOrMonth = '($_dateDigit{1,2})';
    // Cerem cel puțin o cifră în an, ca o secvență doar de litere să nu devină dată.
    final yearToken = '(?=$_dateDigit{0,3}[0-9])($_dateDigit{4})';

    // 1. DD-MMM-YYYY sau DD MMM YYYY (ex: 10-FEB-2024, 13-IAN-2025, 16-0EC-2026 cu eroare OCR)
    final namedMonth = RegExp(
      '$_dateTokenStart$dayOrMonth'
      r'[\-\s./]+([A-Za-z0-9|]{3,10})[\-\s./]+'
      '$yearToken$_dateTokenEnd',
      caseSensitive: false,
    );
    for (final m in namedMonth.allMatches(dateText)) {
      final day = _parseDateNumber(m.group(1)!);
      final month = _resolveMonthToken(m.group(2)!);
      final year = _parseDateNumber(m.group(3)!);
      if (day != null && month != null && year != null) {
        final dt = _safeDate(year, month, day);
        if (dt != null) return dt;
      }
    }

    // 2. YYYY-MM-DD
    final isoPattern = RegExp(
      '$_dateTokenStart$yearToken-$dayOrMonth-$dayOrMonth$_dateTokenEnd',
      caseSensitive: false,
    );
    for (final m in isoPattern.allMatches(dateText)) {
      final year = _parseDateNumber(m.group(1)!);
      final month = _parseDateNumber(m.group(2)!);
      final day = _parseDateNumber(m.group(3)!);
      if (year != null && month != null && day != null) {
        final dt = _safeDate(year, month, day);
        if (dt != null) return dt;
      }
    }

    // 3. DD.MM.YYYY sau DD/MM/YYYY sau DD-MM-YYYY
    final dmyPattern = RegExp(
      '$_dateTokenStart$dayOrMonth[./-]$dayOrMonth[./-]$yearToken$_dateTokenEnd',
      caseSensitive: false,
    );
    for (final m in dmyPattern.allMatches(dateText)) {
      final day = _parseDateNumber(m.group(1)!);
      final month = _parseDateNumber(m.group(2)!);
      final year = _parseDateNumber(m.group(3)!);
      if (day != null && month != null && year != null) {
        final dt = _safeDate(year, month, day);
        if (dt != null) return dt;
      }
    }

    return null;
  }

  static int? _parseDateNumber(String token) {
    final digits = token
        .toUpperCase()
        .split('')
        .map((glyph) => _dateDigitAliases[glyph] ?? glyph);
    return int.tryParse(digits.join());
  }

  static int? _resolveMonthToken(String rawToken) {
    final upper = rawToken.toUpperCase();
    final direct = _monthMap[upper];
    if (direct != null) return direct;

    // O literă confundată cu o cifră poate apărea oriunde în numele lunii.
    // Dacă numele rezultat ar putea indica două luni, lăsăm data nedetectată.
    final foldedToken = _foldMonthToken(upper);
    int? month;
    for (final entry in _monthMap.entries) {
      if (_foldMonthToken(entry.key) != foldedToken) continue;
      if (month != null && month != entry.value) return null;
      month = entry.value;
    }
    return month;
  }

  static String _foldMonthToken(String token) {
    const additionalAliases = {'J': '1', 'E': '3', 'A': '4', 'T': '7'};
    return token
        .split('')
        .map((glyph) => _dateDigitAliases[glyph] ?? additionalAliases[glyph] ?? glyph)
        .join();
  }

  static DateTime? _safeDate(int year, int month, int day) {
    if (year < 2020 || year > 2040) return null;
    if (month < 1 || month > 12) return null;
    if (day < 1 || day > 31) return null;
    final dt = DateTime(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  static DateTime _addMonths(DateTime date, int monthsToAdd) {
    final totalMonths = (date.year * 12 + (date.month - 1)) + monthsToAdd;
    final newYear = totalMonths ~/ 12;
    final newMonth = (totalMonths % 12) + 1;
    final maxDay = DateTime(newYear, newMonth + 1, 0).day;
    final newDay = date.day > maxDay ? maxDay : date.day;
    return DateTime(newYear, newMonth, newDay);
  }

  static double? _parseDecimal(String? raw) {
    if (raw == null) return null;
    return double.tryParse(raw.replaceAll(',', '.'));
  }

  static bool _isSgrMultiple(double value) {
    final doubled = value * 2;
    return (doubled - doubled.round()).abs() < 0.001;
  }

  static String _removeDiacritics(String input) {
    const map = {
      'ă': 'a',
      'Ă': 'A',
      'â': 'a',
      'Â': 'A',
      'î': 'i',
      'Î': 'I',
      'ș': 's',
      'Ș': 'S',
      'ş': 's',
      'Ş': 'S',
      'ț': 't',
      'Ț': 'T',
      'ţ': 't',
      'Ţ': 'T',
    };
    final buffer = StringBuffer();
    for (final ch in input.split('')) {
      buffer.write(map[ch] ?? ch);
    }
    return buffer.toString();
  }

  static String _toSmartTitleCase(String input) {
    final words = input.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.map((word) {
      if (word.length <= 2) return word.toUpperCase();
      return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
    }).join(' ');
  }
}

class _AmountCandidate {
  const _AmountCandidate(this.value, {required this.priority});
  final double value;
  final int priority;
}
