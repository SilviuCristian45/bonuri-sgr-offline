import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/sgr_voucher.dart';
import 'database_service.dart';
import 'ocr_scanner_service.dart';
import 'sync_crypto.dart';

class SyncHealthInfo {
  const SyncHealthInfo({
    required this.version,
    required this.registrationOpen,
    required this.maxVaultMb,
    required this.maxBlobKb,
  });

  final String version;
  final bool registrationOpen;
  final int maxVaultMb;
  final int maxBlobKb;
}

class SyncVaultStatus {
  const SyncVaultStatus({
    required this.usedBytes,
    required this.maxBytes,
    required this.voucherCount,
    required this.blobCount,
    required this.latestSeq,
    this.deletedCount,
  });

  final int usedBytes;
  final int maxBytes;

  /// Bonurile active de pe server (serverele noi exclud tombstones-urile din acest număr).
  final int voucherCount;
  final int blobCount;
  final int latestSeq;

  /// Numărul de tombstones (bonuri din coș / șterse definitiv). `null` pe serverele vechi
  /// care nu raportează acest câmp (unde `voucherCount` include și bonurile șterse).
  final int? deletedCount;

  factory SyncVaultStatus.fromJson(Map<String, dynamic> json) {
    return SyncVaultStatus(
      usedBytes: (json['usedBytes'] as num?)?.toInt() ?? 0,
      maxBytes: (json['maxBytes'] as num?)?.toInt() ?? 0,
      voucherCount: (json['voucherCount'] as num?)?.toInt() ?? 0,
      blobCount: (json['blobCount'] as num?)?.toInt() ?? 0,
      latestSeq: (json['latestSeq'] as num?)?.toInt() ?? 0,
      deletedCount: (json['deletedCount'] as num?)?.toInt(),
    );
  }
}

class SyncRunResult {
  const SyncRunResult({
    required this.pulledCount,
    required this.pushedCount,
    required this.latestSeq,
    this.usedBytes,
    this.maxBytes,
  });

  final int pulledCount;
  final int pushedCount;
  final int latestSeq;
  final int? usedBytes;
  final int? maxBytes;
}

class SyncException implements Exception {
  const SyncException(this.userMessage);
  final String userMessage;

  @override
  String toString() => 'SyncException($userMessage)';
}

/// Client HTTP + orchestrator Delta Sync E2EE (Zero-Knowledge) către `bonuri-sgr-sync`.
///
/// Este **complet opțional** și nu efectuează niciun request de rețea dacă utilizatorul
/// nu activează explicit sincronizarea din Setări.
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  static const _kSecretKey = 'bonuri_sgr_sync_secret_b64';
  static const _requestTimeout = Duration(seconds: 20);

  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  final Uuid _uuid = const Uuid();

  static String normalizeServerUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<Uint8List?> loadSyncSecret() async {
    final b64 = await _secureStorage.read(key: _kSecretKey);
    if (b64 == null || b64.isEmpty) return null;
    try {
      final bytes = base64Decode(b64);
      if (bytes.length != 32) return null;
      return Uint8List.fromList(bytes);
    } catch (_) {
      return null;
    }
  }

  Future<String?> loadRecoveryKey() async {
    final secret = await loadSyncSecret();
    if (secret == null) return null;
    return SyncCrypto.encodeRecoveryKey(secret);
  }

  Future<void> saveSyncSecret(Uint8List secret) async {
    await _secureStorage.write(key: _kSecretKey, value: base64Encode(secret));
  }

  Future<void> clearSyncSecret() async {
    await _secureStorage.delete(key: _kSecretKey);
  }

  Map<String, String> _headers(
    DerivedSyncKeys keys, {
    String? serverAccessKey,
    String? contentType,
  }) {
    final h = <String, String>{
      'Authorization': 'Bearer ${keys.authTokenBase64Url}',
    };
    if (serverAccessKey != null && serverAccessKey.trim().isNotEmpty) {
      h['X-Server-Key'] = serverAccessKey.trim();
    }
    if (contentType != null) {
      h['Content-Type'] = contentType;
    }
    return h;
  }

  /// Verifică starea serverului (`GET /v1/health`).
  Future<SyncHealthInfo> checkHealth(String serverUrl) async {
    final base = normalizeServerUrl(serverUrl);
    final uri = Uri.parse('$base/v1/health');
    try {
      final resp = await http.get(uri).timeout(_requestTimeout);
      if (resp.statusCode != 200) {
        throw SyncException(
          'Serverul a răspuns cu codul HTTP ${resp.statusCode}.',
        );
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      return SyncHealthInfo(
        version: (body['version'] as String?) ?? '1.0.0',
        registrationOpen: (body['registrationOpen'] as bool?) ?? true,
        maxVaultMb: (body['maxVaultMb'] as num?)?.toInt() ?? 50,
        maxBlobKb: (body['maxBlobKb'] as num?)?.toInt() ?? 2048,
      );
    } on SyncException {
      rethrow;
    } catch (_) {
      throw const SyncException(
        'Nu s-a putut contacta serverul de sincronizare. Verifică conexiunea la internet și adresa.',
      );
    }
  }

  /// Creează sau conectează vault-ul E2EE pe server (`POST /v1/vaults`) și salvează secretul local.
  Future<SyncVaultStatus> createOrConnectVault({
    required String serverUrl,
    String? serverAccessKey,
    required Uint8List syncSecret,
  }) async {
    final base = normalizeServerUrl(serverUrl);
    final keys = await SyncCrypto.deriveKeys(syncSecret);
    final uri = Uri.parse('$base/v1/vaults');

    try {
      final resp = await http
          .post(
            uri,
            headers: _headers(keys, serverAccessKey: serverAccessKey),
          )
          .timeout(_requestTimeout);

      if (resp.statusCode == 200 || resp.statusCode == 201) {
        await saveSyncSecret(syncSecret);
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        return SyncVaultStatus.fromJson(body);
      }
      throw SyncException(_extractServerError(resp));
    } on SyncException {
      rethrow;
    } catch (_) {
      throw const SyncException(
        'Eroare de rețea la conectarea seifului de sincronizare.',
      );
    }
  }

  /// Citește starea curentă a vault-ului (`GET /v1/vault/status`).
  Future<SyncVaultStatus> getVaultStatus({
    required String serverUrl,
    String? serverAccessKey,
  }) async {
    final secret = await loadSyncSecret();
    if (secret == null) {
      throw const SyncException('Nu există nicio cheie de sincronizare salvată.');
    }
    final base = normalizeServerUrl(serverUrl);
    final keys = await SyncCrypto.deriveKeys(secret);
    final resp = await http
        .get(
          Uri.parse('$base/v1/vault/status'),
          headers: _headers(keys, serverAccessKey: serverAccessKey),
        )
        .timeout(_requestTimeout);
    if (resp.statusCode != 200) {
      throw SyncException(_extractServerError(resp));
    }
    return SyncVaultStatus.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Rulează sincronizarea completă Delta Sync (Pull → Merge LWW → Push Blobs → Push Metadata).
  Future<SyncRunResult> syncNow({
    required String serverUrl,
    String? serverAccessKey,
    required int lastServerSeq,
  }) async {
    final secret = await loadSyncSecret();
    if (secret == null) {
      throw const SyncException(
        'Sincronizarea nu este configurată. Generează sau introdu o cheie de seif.',
      );
    }

    final base = normalizeServerUrl(serverUrl);
    final keys = await SyncCrypto.deriveKeys(secret);
    final headers = _headers(keys, serverAccessKey: serverAccessKey);

    // 1. Asigurăm existența vault-ului (idempotent).
    final createResp = await http
        .post(Uri.parse('$base/v1/vaults'), headers: headers)
        .timeout(_requestTimeout);
    if (createResp.statusCode != 200 && createResp.statusCode != 201) {
      throw SyncException(_extractServerError(createResp));
    }

    // 2. Încărcăm toate bonurile locale (inclusiv tombstones șterse).
    final localList =
        await DatabaseService.instance.getAllVouchers(includeDeleted: true);
    final localById = <String, SgrVoucher>{
      for (final v in localList) v.id: v,
    };

    // 3. PULL paginat de pe server (seq > lastServerSeq).
    var cursorSeq = lastServerSeq;
    var pulledCount = 0;
    final remoteUpdatedMsById = <String, int>{};

    while (true) {
      final resp = await http
          .get(
            Uri.parse('$base/v1/vault/changes?since=$cursorSeq&limit=200'),
            headers: headers,
          )
          .timeout(_requestTimeout);
      if (resp.statusCode != 200) {
        throw SyncException(_extractServerError(resp));
      }

      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final items = (body['items'] as List<dynamic>? ?? const []);
      final latestSeq = (body['latestSeq'] as num?)?.toInt() ?? cursorSeq;
      final hasMore = (body['hasMore'] as bool?) ?? false;

      for (final raw in items) {
        final item = raw as Map<String, dynamic>;
        final id = item['id'] as String;
        final remoteUpdatedMs = (item['updatedAtMs'] as num).toInt();
        final payloadB64 = item['payloadB64'] as String;
        remoteUpdatedMsById[id] = remoteUpdatedMs;

        final local = localById[id];
        final localUpdatedMs =
            local?.effectiveUpdatedAt.toUtc().millisecondsSinceEpoch ?? 0;

        if (local == null || remoteUpdatedMs > localUpdatedMs) {
          final encBytes = Uint8List.fromList(base64Decode(payloadB64));
          final clearBytes = await SyncCrypto.decryptBytes(
            encrypted: encBytes,
            encryptionKey: keys.encryptionKey,
            vaultId: keys.vaultId,
            itemId: id,
          );
          final jsonMap =
              jsonDecode(utf8.decode(clearBytes)) as Map<String, dynamic>;
          final isPurged = jsonMap['purged'] == true;

          // Dacă alt dispozitiv a șters definitiv bonul din coș (scrubbed tombstone),
          // îl eliminăm complet și local (împreună cu imaginea lui).
          if (isPurged) {
            if (local != null) {
              await DatabaseService.instance.deleteVoucher(id);
              if (local.imagePath != null && local.imagePath!.isNotEmpty) {
                final f = File(local.imagePath!);
                if (await f.exists()) {
                  try {
                    await f.delete();
                  } catch (_) {}
                }
              }
              localById.remove(id);
              pulledCount++;
            }
            continue;
          }

          final remoteBlobId = jsonMap['imageBlobId'] as String?;

          var resolvedImagePath = local?.imagePath;
          if (remoteBlobId != null &&
              remoteBlobId.isNotEmpty &&
              (resolvedImagePath == null ||
                  !File(resolvedImagePath).existsSync())) {
            resolvedImagePath = await _downloadDecryptedBlob(
              base: base,
              headers: headers,
              keys: keys,
              blobId: remoteBlobId,
            );
          }

          final merged = SgrVoucher.fromSyncJson(
            jsonMap,
            resolvedImagePath: resolvedImagePath,
          );
          await DatabaseService.instance.insertVoucher(merged);
          localById[id] = merged;
          pulledCount++;
        }
      }

      cursorSeq = latestSeq;
      if (!hasMore || items.isEmpty) break;
    }

    // 4. PUSH: pregătim bonurile locale mai noi decât versiunea de pe server.
    final toPush = <Map<String, dynamic>>[];
    for (final entry in localById.entries) {
      var v = entry.value;
      final localMs = v.effectiveUpdatedAt.toUtc().millisecondsSinceEpoch;
      final remoteMs = remoteUpdatedMsById[v.id];
      if (remoteMs != null && remoteMs >= localMs) continue;

      // Dacă bonul are o poză locală care nu are încă `imageBlobId`, o criptăm și o urcăm.
      if (!v.isDeleted &&
          v.imagePath != null &&
          v.imagePath!.isNotEmpty &&
          (v.imageBlobId == null || v.imageBlobId!.isEmpty)) {
        final file = File(v.imagePath!);
        if (await file.exists()) {
          final blobId = _uuid.v4();
          final uploaded = await _uploadEncryptedBlob(
            base: base,
            headers: headers,
            keys: keys,
            blobId: blobId,
            file: file,
          );
          if (uploaded) {
            v = v.copyWith(imageBlobId: blobId);
            await DatabaseService.instance.updateVoucher(v);
            localById[v.id] = v;
          }
        }
      }

      final clearPayload = Uint8List.fromList(utf8.encode(jsonEncode(v.toSyncJson())));
      final encPayload = await SyncCrypto.encryptBytes(
        plaintext: clearPayload,
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: v.id,
      );

      toPush.add({
        'id': v.id,
        'updatedAtMs': localMs > 0 ? localMs : DateTime.now().toUtc().millisecondsSinceEpoch,
        'deleted': v.isDeleted,
        'payloadB64': base64Encode(encPayload),
      });
    }

    var pushedCount = 0;
    const batchSize = 100;
    for (var i = 0; i < toPush.length; i += batchSize) {
      final chunk = toPush.sublist(
        i,
        (i + batchSize < toPush.length) ? i + batchSize : toPush.length,
      );
      final pushResp = await http
          .post(
            Uri.parse('$base/v1/vault/changes'),
            headers: _headers(
              keys,
              serverAccessKey: serverAccessKey,
              contentType: 'application/json',
            ),
            body: jsonEncode({'items': chunk}),
          )
          .timeout(_requestTimeout);

      if (pushResp.statusCode != 200) {
        throw SyncException(_extractServerError(pushResp));
      }
      final body = jsonDecode(pushResp.body) as Map<String, dynamic>;
      cursorSeq = (body['latestSeq'] as num?)?.toInt() ?? cursorSeq;
      pushedCount += (body['applied'] as num?)?.toInt() ?? chunk.length;
    }

    SyncVaultStatus? status;
    try {
      status = await getVaultStatus(
        serverUrl: base,
        serverAccessKey: serverAccessKey,
      );
    } catch (_) {}

    return SyncRunResult(
      pulledCount: pulledCount,
      pushedCount: pushedCount,
      latestSeq: cursorSeq,
      usedBytes: status?.usedBytes,
      maxBytes: status?.maxBytes,
    );
  }

  /// Șterge definitiv seiful și toate datele criptate de pe server (`DELETE /v1/vault`).
  Future<void> deleteRemoteVault({
    required String serverUrl,
    String? serverAccessKey,
  }) async {
    final secret = await loadSyncSecret();
    if (secret != null) {
      final base = normalizeServerUrl(serverUrl);
      final keys = await SyncCrypto.deriveKeys(secret);
      final resp = await http
          .delete(
            Uri.parse('$base/v1/vault'),
            headers: _headers(keys, serverAccessKey: serverAccessKey),
          )
          .timeout(_requestTimeout);
      if (resp.statusCode != 204 &&
          resp.statusCode != 200 &&
          resp.statusCode != 404) {
        throw SyncException(_extractServerError(resp));
      }
    }
    await clearSyncSecret();
  }

  /// Construiește un tombstone golit de date sensibile (fără cod de bare, notițe, OCR sau blob)
  /// folosit la ștergerea definitivă din „Șterse recent” / „Golește coșul”.
  static Map<String, dynamic> buildScrubbedTombstoneJson(
    SgrVoucher voucher, {
    DateTime? nowUtc,
  }) {
    final ts = (nowUtc ?? DateTime.now().toUtc()).toIso8601String();
    return {
      'id': voucher.id,
      'storeName': '',
      'branchLocation': null,
      'amount': 0.0,
      'issueDate': voucher.issueDate.toIso8601String(),
      'expiryDate': voucher.expiryDate.toIso8601String(),
      'barcodeValue': '',
      'barcodeType': 'code128',
      'imageBlobId': null,
      'notes': null,
      'isUsed': false,
      'usedAt': null,
      'deletedAt': ts,
      'rawOcrText': '',
      'createdAt': voucher.createdAt.toIso8601String(),
      'updatedAt': ts,
      'purged': true,
    };
  }

  /// Șterge imaginile criptate de pe server (`DELETE /v1/vault/blobs/{blobId}`) și trimite
  /// un tombstone golit de conținut (`deleted: true`, `purged: true`) pentru bonurile șterse definitiv.
  Future<void> purgeDeletedVouchersOnServer({
    required String serverUrl,
    String? serverAccessKey,
    required List<SgrVoucher> vouchers,
  }) async {
    if (vouchers.isEmpty) return;
    final secret = await loadSyncSecret();
    if (secret == null) return;

    final base = normalizeServerUrl(serverUrl);
    if (base.isEmpty) return;
    final keys = await SyncCrypto.deriveKeys(secret);
    final headers = _headers(keys, serverAccessKey: serverAccessKey);

    final nowUtc = DateTime.now().toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final items = <Map<String, dynamic>>[];

    for (final v in vouchers) {
      // 1. Eliberăm spațiul ocupat de poza criptată pe server (dacă există).
      final blobId = v.imageBlobId?.trim() ?? '';
      if (blobId.isNotEmpty) {
        try {
          await http
              .delete(
                Uri.parse('$base/v1/vault/blobs/$blobId'),
                headers: headers,
              )
              .timeout(_requestTimeout);
        } catch (_) {
          // Best-effort: nu blocăm curățarea locală dacă telefonul e offline.
        }
      }

      // 2. Pregătim tombstone-ul golit de date sensibile pentru propagare pe celelalte dispozitive.
      final scrubbed = buildScrubbedTombstoneJson(v, nowUtc: nowUtc);
      final clearPayload = Uint8List.fromList(utf8.encode(jsonEncode(scrubbed)));
      final encPayload = await SyncCrypto.encryptBytes(
        plaintext: clearPayload,
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: v.id,
      );
      items.add({
        'id': v.id,
        'updatedAtMs': nowMs,
        'deleted': true,
        'payloadB64': base64Encode(encPayload),
      });
    }

    const batchSize = 100;
    for (var i = 0; i < items.length; i += batchSize) {
      final chunk = items.sublist(
        i,
        (i + batchSize < items.length) ? i + batchSize : items.length,
      );
      try {
        await http
            .post(
              Uri.parse('$base/v1/vault/changes'),
              headers: _headers(
                keys,
                serverAccessKey: serverAccessKey,
                contentType: 'application/json',
              ),
              body: jsonEncode({'items': chunk}),
            )
            .timeout(_requestTimeout);
      } catch (_) {}
    }
  }

  Future<bool> _uploadEncryptedBlob({
    required String base,
    required Map<String, String> headers,
    required DerivedSyncKeys keys,
    required String blobId,
    required File file,
  }) async {
    try {
      final rawBytes = await file.readAsBytes();
      final encBytes = await SyncCrypto.encryptBytes(
        plaintext: Uint8List.fromList(rawBytes),
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: blobId,
      );
      final resp = await http
          .put(
            Uri.parse('$base/v1/vault/blobs/$blobId'),
            headers: {
              ...headers,
              'Content-Type': 'application/octet-stream',
            },
            body: encBytes,
          )
          .timeout(const Duration(seconds: 30));
      return resp.statusCode == 200 || resp.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _downloadDecryptedBlob({
    required String base,
    required Map<String, String> headers,
    required DerivedSyncKeys keys,
    required String blobId,
  }) async {
    try {
      final resp = await http
          .get(
            Uri.parse('$base/v1/vault/blobs/$blobId'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return null;

      final clearBytes = await SyncCrypto.decryptBytes(
        encrypted: resp.bodyBytes,
        encryptionKey: keys.encryptionKey,
        vaultId: keys.vaultId,
        itemId: blobId,
      );
      final imagesDir = await OcrScannerService.instance.getImagesDirectory();
      final outPath = p.join(imagesDir.path, 'sync_$blobId.jpg');
      await File(outPath).writeAsBytes(clearBytes, flush: true);
      return outPath;
    } catch (_) {
      return null;
    }
  }

  String _extractServerError(http.Response resp) {
    try {
      final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
      final code = decoded['error'] as String?;
      final msg = decoded['message'] as String?;
      switch (code) {
        case 'invalid_server_key':
          return 'Cheia de acces a serverului (X-Server-Key) este invalidă.';
        case 'registration_closed':
          return 'Înregistrarea de seifuri noi este închisă pe acest server.';
        case 'quota_exceeded':
          return 'Spațiul alocat seifului pe server a fost depășit.';
        case 'rate_limited':
          return 'Prea multe cereri. Încearcă din nou peste câteva secunde.';
        default:
          return msg ?? 'Eroare server (HTTP ${resp.statusCode}).';
      }
    } catch (_) {
      return 'Eroare server (HTTP ${resp.statusCode}).';
    }
  }
}
