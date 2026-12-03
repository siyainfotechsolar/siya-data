import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// Result of inspecting raw `.apk` bytes in Admin Web Panel or automated tests.
class ApkInspectionResult {
  final bool isValidApk;
  final bool hasManifest;
  final bool hasSignature;
  final int fileSizeBytes;
  final String sha256Checksum;
  final String? packageName;
  final int? versionCode;
  final String? versionName;
  final String? errorMessage;

  const ApkInspectionResult({
    required this.isValidApk,
    required this.hasManifest,
    required this.hasSignature,
    required this.fileSizeBytes,
    required this.sha256Checksum,
    this.packageName,
    this.versionCode,
    this.versionName,
    this.errorMessage,
  });
}

/// Pure Dart APK inspector for computing SHA-256, validating APK ZIP layout
/// and extracting Android `package`, `versionCode`, and `versionName` metadata
/// from binary AXML `AndroidManifest.xml`.
class ApkInspector {
  static String computeSha256(List<int> bytes) {
    return sha256.convert(bytes).toString().toLowerCase();
  }

  static ApkInspectionResult inspectBytes(Uint8List bytes) {
    final checksum = computeSha256(bytes);
    final size = bytes.length;
    if (size < 22 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      return ApkInspectionResult(
        isValidApk: false,
        hasManifest: false,
        hasSignature: false,
        fileSizeBytes: size,
        sha256Checksum: checksum,
        errorMessage: 'Selected file is not a valid APK/ZIP archive.',
      );
    }

    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      ArchiveFile? manifestFile;
      bool hasV1Sig = false;

      for (final file in archive.files) {
        if (file.name == 'AndroidManifest.xml') {
          manifestFile = file;
        }
        final upper = file.name.toUpperCase();
        if (upper.startsWith('META-INF/') &&
            (upper.endsWith('.RSA') ||
                upper.endsWith('.DSA') ||
                upper.endsWith('.EC'))) {
          hasV1Sig = true;
        }
      }

      // Check for APK Signature Scheme v2/v3 block magic ("APK Sig Block 42").
      final hasV2Sig = _containsAscii(bytes, 'APK Sig Block 42');
      final hasSig = hasV1Sig || hasV2Sig;

      if (manifestFile == null) {
        return ApkInspectionResult(
          isValidApk: false,
          hasManifest: false,
          hasSignature: hasSig,
          fileSizeBytes: size,
          sha256Checksum: checksum,
          errorMessage: 'Archive does not contain AndroidManifest.xml.',
        );
      }

      final manifestBytes =
          Uint8List.fromList(manifestFile.content as List<int>);
      final parsed = _parseBinaryManifest(manifestBytes);

      return ApkInspectionResult(
        isValidApk: true,
        hasManifest: true,
        hasSignature: hasSig,
        fileSizeBytes: size,
        sha256Checksum: checksum,
        packageName: parsed.packageName,
        versionCode: parsed.versionCode,
        versionName: parsed.versionName,
      );
    } catch (e) {
      return ApkInspectionResult(
        isValidApk: false,
        hasManifest: false,
        hasSignature: false,
        fileSizeBytes: size,
        sha256Checksum: checksum,
        errorMessage: 'Failed to read APK archive: $e',
      );
    }
  }

  static bool _containsAscii(Uint8List haystack, String needle) {
    final pattern = ascii.encode(needle);
    if (haystack.length < pattern.length) return false;
    final limit = haystack.length - pattern.length;
    // Scan cleanly (APK Sig Block is right before Central Directory near the end).
    for (int i = 0; i <= limit; i++) {
      if (haystack[i] != pattern[0]) continue;
      bool match = true;
      for (int j = 1; j < pattern.length; j++) {
        if (haystack[i + j] != pattern[j]) {
          match = false;
          break;
        }
      }
      if (match) return true;
    }
    return false;
  }

  static _ManifestMeta _parseBinaryManifest(Uint8List data) {
    if (data.length < 8) return const _ManifestMeta();
    final bd = ByteData.sublistView(data);
    final rootType = bd.getUint16(0, Endian.little);
    // 0x0003 = RES_XML_TYPE
    if (rootType != 0x0003) {
      // Plain text XML fallback (useful for lightweight synthetic test APKs).
      try {
        final text = utf8.decode(data, allowMalformed: true);
        final pkgMatch = RegExp('package="([^"]+)"').firstMatch(text);
        final codeMatch = RegExp('versionCode="(\\d+)"').firstMatch(text);
        final nameMatch = RegExp('versionName="([^"]+)"').firstMatch(text);
        return _ManifestMeta(
          packageName: pkgMatch?.group(1),
          versionCode: int.tryParse(codeMatch?.group(1) ?? ''),
          versionName: nameMatch?.group(1),
        );
      } catch (_) {
        return const _ManifestMeta();
      }
    }

    int offset = bd.getUint16(2, Endian.little);
    List<String> strings = const [];
    List<int> resourceIds = const [];

    while (offset + 8 <= data.length) {
      final chunkType = bd.getUint16(offset, Endian.little);
      final headerSize = bd.getUint16(offset + 2, Endian.little);
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      if (chunkSize < 8 || offset + chunkSize > data.length) break;

      if (chunkType == 0x0001) {
        // RES_STRING_POOL_TYPE
        strings = _parseStringPool(data, bd, offset);
      } else if (chunkType == 0x0180) {
        // RES_XML_RESOURCE_MAP_TYPE
        final count = (chunkSize - headerSize) ~/ 4;
        resourceIds = List<int>.generate(
          count,
          (i) => bd.getUint32(offset + headerSize + i * 4, Endian.little),
        );
      } else if (chunkType == 0x0102) {
        // RES_XML_START_ELEMENT_TYPE
        if (offset + 36 <= data.length) {
          final nameIdx = bd.getInt32(offset + 20, Endian.little);
          final tagName =
              (nameIdx >= 0 && nameIdx < strings.length) ? strings[nameIdx] : '';
          if (tagName == 'manifest') {
            final attrStart = bd.getUint16(offset + 24, Endian.little);
            final attrSize = bd.getUint16(offset + 26, Endian.little);
            final attrCount = bd.getUint16(offset + 28, Endian.little);
            String? pkg;
            int? vCode;
            String? vName;

            int attrOff = offset + 16 + attrStart;
            for (int i = 0; i < attrCount; i++) {
              if (attrOff + 20 > data.length) break;
              final aNameIdx = bd.getInt32(attrOff + 4, Endian.little);
              final aRawVal = bd.getInt32(attrOff + 8, Endian.little);
              final aValType = data[attrOff + 15];
              final aValData = bd.getInt32(attrOff + 16, Endian.little);

              final aName = (aNameIdx >= 0 && aNameIdx < strings.length)
                  ? strings[aNameIdx]
                  : '';
              final resId = (aNameIdx >= 0 && aNameIdx < resourceIds.length)
                  ? resourceIds[aNameIdx]
                  : 0;

              String? strVal;
              if (aRawVal >= 0 && aRawVal < strings.length) {
                strVal = strings[aRawVal];
              } else if (aValType == 0x03 &&
                  aValData >= 0 &&
                  aValData < strings.length) {
                strVal = strings[aValData];
              }

              if (aName == 'package') {
                pkg = strVal;
              } else if (resId == 0x0101021b || aName == 'versionCode') {
                if (aValType == 0x10 || aValType == 0x11) {
                  vCode = aValData;
                } else if (strVal != null) {
                  vCode = int.tryParse(strVal);
                }
              } else if (resId == 0x0101021c || aName == 'versionName') {
                vName = strVal;
              }

              attrOff += attrSize > 0 ? attrSize : 20;
            }
            return _ManifestMeta(
              packageName: pkg,
              versionCode: vCode,
              versionName: vName,
            );
          }
        }
      }
      offset += chunkSize;
    }

    return const _ManifestMeta();
  }

  static List<String> _parseStringPool(Uint8List data, ByteData bd, int offset) {
    if (offset + 28 > data.length) return const [];
    final stringCount = bd.getUint32(offset + 8, Endian.little);
    final flags = bd.getUint32(offset + 16, Endian.little);
    final stringsStart = bd.getUint32(offset + 20, Endian.little);
    final isUtf8 = (flags & (1 << 8)) != 0;

    final base = offset + stringsStart;
    final out = <String>[];

    for (int i = 0; i < stringCount; i++) {
      final idxOffset = offset + 28 + i * 4;
      if (idxOffset + 4 > data.length) break;
      final strOffset = base + bd.getUint32(idxOffset, Endian.little);
      if (strOffset < 0 || strOffset >= data.length) {
        out.add('');
        continue;
      }

      if (isUtf8) {
        int pos = strOffset;
        // Skip char count (1 or 2 bytes)
        if (pos >= data.length) {
          out.add('');
          continue;
        }
        if ((data[pos++] & 0x80) != 0 && pos < data.length) pos++;
        // Byte length (1 or 2 bytes)
        if (pos >= data.length) {
          out.add('');
          continue;
        }
        int byteLen = data[pos++];
        if ((byteLen & 0x80) != 0 && pos < data.length) {
          byteLen = ((byteLen & 0x7F) << 8) | data[pos++];
        }
        if (pos + byteLen > data.length) {
          out.add('');
          continue;
        }
        out.add(utf8.decode(data.sublist(pos, pos + byteLen), allowMalformed: true));
      } else {
        if (strOffset + 2 > data.length) {
          out.add('');
          continue;
        }
        int charLen = bd.getUint16(strOffset, Endian.little);
        int pos = strOffset + 2;
        if ((charLen & 0x8000) != 0 && pos + 2 <= data.length) {
          charLen = ((charLen & 0x7FFF) << 16) | bd.getUint16(pos, Endian.little);
          pos += 2;
        }
        final end = pos + charLen * 2;
        if (end > data.length) {
          out.add('');
          continue;
        }
        final units = <int>[];
        for (int c = pos; c < end; c += 2) {
          units.add(bd.getUint16(c, Endian.little));
        }
        out.add(String.fromCharCodes(units));
      }
    }
    return out;
  }
}

class _ManifestMeta {
  final String? packageName;
  final int? versionCode;
  final String? versionName;

  const _ManifestMeta({
    this.packageName,
    this.versionCode,
    this.versionName,
  });
}
