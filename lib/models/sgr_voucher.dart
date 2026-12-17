import 'package:flutter/foundation.dart';

/// Nivelul de urgență al unui bon SGR, folosit pentru badge-uri și culori în UI.
enum VoucherExpiryUrgency {
  expired,
  critical, // < 7 zile
  warning, // 7 - 29 zile
  safe, // >= 30 zile
  used,
}

/// Modelul imutabil al unui bon/voucher de garanție-returnare (SGR).
///
/// Este persistat în tabela SQLite `vouchers` prin [toMap]/[SgrVoucher.fromMap]
/// și serializat în arhivele ZIP de backup prin [toBackupJson]/[SgrVoucher.fromBackupJson].
///
/// Atenție la ciclul de viață al stărilor:
/// - **Șters temporar (coș de gunoi)**: `deletedAt != null` ([isDeleted] == `true`).
///   Nu este considerat nici activ, nici expirat, și se purjează automat după [trashRetentionDays] zile.
/// - **Folosit**: `isUsed == true` (și `deletedAt == null`).
/// - **Expirat**: neșters, nefolosit și data curentă a trecut de ora `23:59:59` a lui [expiryDate].
/// - **Activ**: neșters, nefolosit și neexpirat ([isActive] == `true`).
@immutable
class SgrVoucher {
  const SgrVoucher({
    required this.id,
    required this.storeName,
    this.branchLocation,
    required this.amount,
    required this.issueDate,
    required this.expiryDate,
    required this.barcodeValue,
    required this.barcodeType,
    this.imagePath,
    this.notes,
    this.isUsed = false,
    this.usedAt,
    this.deletedAt,
    this.rawOcrText = '',
    required this.createdAt,
    this.updatedAt,
    this.imageBlobId,
  });

  final String id;
  final String storeName;
  final String? branchLocation;
  final double amount;
  final DateTime issueDate;
  final DateTime expiryDate;
  final String barcodeValue;
  final String barcodeType;
  final String? imagePath;
  final String? notes;
  final bool isUsed;
  final DateTime? usedAt;
  final DateTime? deletedAt;
  final String rawOcrText;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? imageBlobId;

  /// Timestamp-ul efectiv al ultimei modificări (folosit de Delta Sync LWW).
  DateTime get effectiveUpdatedAt => updatedAt ?? createdAt;

  /// Numărul de zile cât un bon șters rămâne recuperabil în „Șterse recent”.
  static const int trashRetentionDays = 7;

  /// `true` dacă bonul a fost mutat în coșul de gunoi (soft-delete).
  bool get isDeleted => deletedAt != null;

  /// Câte zile mai rămân până la ștergerea definitivă automată din coșul de gunoi.
  int get daysLeftInTrash {
    if (deletedAt == null) return trashRetentionDays;
    final elapsed = DateTime.now().difference(deletedAt!).inDays;
    return (trashRetentionDays - elapsed).clamp(0, trashRetentionDays);
  }

  /// Un bon este valabil pe tot parcursul zilei de expirare (până la 23:59:59).
  DateTime get _expiryEndOfDay => DateTime(
        expiryDate.year,
        expiryDate.month,
        expiryDate.day,
        23,
        59,
        59,
      );

  /// `true` dacă bonul nu e șters, nu e folosit și a depășit ziua de expirare.
  bool get isExpired =>
      !isDeleted && !isUsed && DateTime.now().isAfter(_expiryEndOfDay);

  /// `true` dacă bonul poate fi încă folosit la casa de marcat.
  bool get isActive => !isDeleted && !isUsed && !isExpired;

  /// Diferența în zile calendaristice dintre [expiryDate] și ziua curentă
  /// (`0` = expiră azi, `1` = expiră mâine, negativ = deja expirat).
  int get daysUntilExpiry {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final exp = DateTime(expiryDate.year, expiryDate.month, expiryDate.day);
    return exp.difference(today).inDays;
  }

  VoucherExpiryUrgency get urgency {
    if (isUsed) return VoucherExpiryUrgency.used;
    final days = daysUntilExpiry;
    if (days < 0) return VoucherExpiryUrgency.expired;
    if (days < 7) return VoucherExpiryUrgency.critical;
    if (days < 30) return VoucherExpiryUrgency.warning;
    return VoucherExpiryUrgency.safe;
  }

  /// Cheie stabilă folosită pentru deduplicare la import backup.
  String get dedupeKey {
    if (barcodeValue.trim().isNotEmpty) {
      return 'bc:${barcodeValue.trim().toLowerCase()}';
    }
    final datePart =
        '${issueDate.year}-${issueDate.month.toString().padLeft(2, '0')}-${issueDate.day.toString().padLeft(2, '0')}';
    return 'meta:${storeName.trim().toLowerCase()}|${amount.toStringAsFixed(2)}|$datePart';
  }

  /// Caută un bon duplicat după `barcodeValue` (ignorând spațiile și majusculele).
  static SgrVoucher? findDuplicateByBarcode(
    Iterable<SgrVoucher> vouchers,
    String barcodeValue, {
    String? excludeId,
  }) {
    final normalized = barcodeValue.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final v in vouchers) {
      if (excludeId != null && v.id == excludeId) continue;
      if (v.barcodeValue.trim().toLowerCase() == normalized) {
        return v;
      }
    }
    return null;
  }

  SgrVoucher copyWith({
    String? id,
    String? storeName,
    String? branchLocation,
    bool clearBranchLocation = false,
    double? amount,
    DateTime? issueDate,
    DateTime? expiryDate,
    String? barcodeValue,
    String? barcodeType,
    String? imagePath,
    bool clearImagePath = false,
    String? notes,
    bool clearNotes = false,
    bool? isUsed,
    DateTime? usedAt,
    bool clearUsedAt = false,
    DateTime? deletedAt,
    bool clearDeletedAt = false,
    String? rawOcrText,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? imageBlobId,
    bool clearImageBlobId = false,
  }) {
    return SgrVoucher(
      id: id ?? this.id,
      storeName: storeName ?? this.storeName,
      branchLocation: clearBranchLocation
          ? null
          : (branchLocation ?? this.branchLocation),
      amount: amount ?? this.amount,
      issueDate: issueDate ?? this.issueDate,
      expiryDate: expiryDate ?? this.expiryDate,
      barcodeValue: barcodeValue ?? this.barcodeValue,
      barcodeType: barcodeType ?? this.barcodeType,
      imagePath: clearImagePath ? null : (imagePath ?? this.imagePath),
      notes: clearNotes ? null : (notes ?? this.notes),
      isUsed: isUsed ?? this.isUsed,
      usedAt: clearUsedAt ? null : (usedAt ?? this.usedAt),
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
      rawOcrText: rawOcrText ?? this.rawOcrText,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      imageBlobId:
          clearImageBlobId ? null : (imageBlobId ?? this.imageBlobId),
    );
  }

  /// Serializează modelul într-o hartă compatibilă cu coloanele tabelei SQLite `vouchers`.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'storeName': storeName,
      'branchLocation': branchLocation,
      'amount': amount,
      'issueDate': issueDate.toIso8601String(),
      'expiryDate': expiryDate.toIso8601String(),
      'barcodeValue': barcodeValue,
      'barcodeType': barcodeType,
      'imagePath': imagePath,
      'notes': notes,
      'isUsed': isUsed ? 1 : 0,
      'usedAt': usedAt?.toIso8601String(),
      'deletedAt': deletedAt?.toIso8601String(),
      'rawOcrText': rawOcrText,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': effectiveUpdatedAt.toIso8601String(),
      'imageBlobId': imageBlobId,
    };
  }

  /// Reconstruiește un [SgrVoucher] dintr-un rând citit din SQLite (`vouchers`).
  factory SgrVoucher.fromMap(Map<String, dynamic> map) {
    final created = DateTime.parse(map['createdAt'] as String);
    return SgrVoucher(
      id: map['id'] as String,
      storeName: map['storeName'] as String,
      branchLocation: map['branchLocation'] as String?,
      amount: (map['amount'] as num).toDouble(),
      issueDate: DateTime.parse(map['issueDate'] as String),
      expiryDate: DateTime.parse(map['expiryDate'] as String),
      barcodeValue: (map['barcodeValue'] as String?) ?? '',
      barcodeType: (map['barcodeType'] as String?) ?? 'code128',
      imagePath: map['imagePath'] as String?,
      notes: map['notes'] as String?,
      isUsed: (map['isUsed'] == 1) || (map['isUsed'] == true),
      usedAt: map['usedAt'] != null
          ? DateTime.tryParse(map['usedAt'] as String)
          : null,
      deletedAt: map['deletedAt'] != null
          ? DateTime.tryParse(map['deletedAt'] as String)
          : null,
      rawOcrText: (map['rawOcrText'] as String?) ?? '',
      createdAt: created,
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'] as String) ?? created
          : created,
      imageBlobId: map['imageBlobId'] as String?,
    );
  }

  /// Serializează bonul pentru payload-ul JSON criptat E2EE al sincronizării.
  Map<String, dynamic> toSyncJson() {
    return {
      'id': id,
      'storeName': storeName,
      'branchLocation': branchLocation,
      'amount': amount,
      'issueDate': issueDate.toIso8601String(),
      'expiryDate': expiryDate.toIso8601String(),
      'barcodeValue': barcodeValue,
      'barcodeType': barcodeType,
      'imageBlobId': imageBlobId,
      'notes': notes,
      'isUsed': isUsed,
      'usedAt': usedAt?.toIso8601String(),
      'deletedAt': deletedAt?.toIso8601String(),
      'rawOcrText': rawOcrText,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': effectiveUpdatedAt.toIso8601String(),
    };
  }

  /// Reconstruiește un [SgrVoucher] din payload-ul JSON decriptat primit prin E2EE Sync.
  factory SgrVoucher.fromSyncJson(
    Map<String, dynamic> json, {
    String? resolvedImagePath,
  }) {
    final created = json['createdAt'] != null
        ? DateTime.parse(json['createdAt'] as String)
        : DateTime.now();
    return SgrVoucher(
      id: json['id'] as String,
      storeName: json['storeName'] as String,
      branchLocation: json['branchLocation'] as String?,
      amount: (json['amount'] as num).toDouble(),
      issueDate: DateTime.parse(json['issueDate'] as String),
      expiryDate: DateTime.parse(json['expiryDate'] as String),
      barcodeValue: (json['barcodeValue'] as String?) ?? '',
      barcodeType: (json['barcodeType'] as String?) ?? 'code128',
      imagePath: resolvedImagePath,
      imageBlobId: json['imageBlobId'] as String?,
      notes: json['notes'] as String?,
      isUsed: (json['isUsed'] == true) || (json['isUsed'] == 1),
      usedAt: json['usedAt'] != null
          ? DateTime.tryParse(json['usedAt'] as String)
          : null,
      deletedAt: json['deletedAt'] != null
          ? DateTime.tryParse(json['deletedAt'] as String)
          : null,
      rawOcrText: (json['rawOcrText'] as String?) ?? '',
      createdAt: created,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'] as String) ?? created
          : created,
    );
  }

  /// Serializează bonul pentru `backup.json` din arhiva ZIP.
  ///
  /// [relativeImageName] este calea relativă în interiorul ZIP-ului (ex. `images/<id>_bon.jpg`).
  /// Câmpul `deletedAt` nu este inclus: backup-ul exportă doar bonurile neșterse.
  Map<String, dynamic> toBackupJson({String? relativeImageName}) {
    return {
      'id': id,
      'storeName': storeName,
      'branchLocation': branchLocation,
      'amount': amount,
      'issueDate': issueDate.toIso8601String(),
      'expiryDate': expiryDate.toIso8601String(),
      'barcodeValue': barcodeValue,
      'barcodeType': barcodeType,
      'imageFile': relativeImageName,
      'notes': notes,
      'isUsed': isUsed,
      'usedAt': usedAt?.toIso8601String(),
      'rawOcrText': rawOcrText,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  /// Reconstruiește un [SgrVoucher] din `backup.json` (cu calea locală a imaginii restaurate).
  factory SgrVoucher.fromBackupJson(
    Map<String, dynamic> json, {
    String? resolvedImagePath,
  }) {
    return SgrVoucher(
      id: json['id'] as String,
      storeName: json['storeName'] as String,
      branchLocation: json['branchLocation'] as String?,
      amount: (json['amount'] as num).toDouble(),
      issueDate: DateTime.parse(json['issueDate'] as String),
      expiryDate: DateTime.parse(json['expiryDate'] as String),
      barcodeValue: (json['barcodeValue'] as String?) ?? '',
      barcodeType: (json['barcodeType'] as String?) ?? 'code128',
      imagePath: resolvedImagePath,
      notes: json['notes'] as String?,
      isUsed: (json['isUsed'] == true) || (json['isUsed'] == 1),
      usedAt: json['usedAt'] != null
          ? DateTime.tryParse(json['usedAt'] as String)
          : null,
      rawOcrText: (json['rawOcrText'] as String?) ?? '',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
    );
  }
}
