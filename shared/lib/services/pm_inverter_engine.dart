import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import '../models/pm_inverter.dart';
import '../utils/consumer_no_utils.dart';

class PmInverterEngine {
  static final DateFormat _dtf = DateFormat('dd/MM/yyyy hh:mm a');
  static const int maxPhotoBytes = 15 * 1024 * 1024; // 15 MB

  /// Canonical normalization matching the DB generated column `normalized_serial_no`:
  /// uppercase + trim + remove all internal whitespace.
  static String normalizeSerial(String raw) {
    return raw.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
  }

  /// Parses barcode/QR payloads safely into a clean serial string.
  /// Handles plain 1D serial strings as well as structured QR labels like:
  /// `SN:GW123456` / `S/N=GW123456` / `Serial No: GW123456` / query URLs.
  static String extractSerialFromScan(String rawScan) {
    final trimmed = rawScan.trim();
    if (trimmed.isEmpty) return '';

    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) {
      for (final key in const ['sn', 'serial', 'serial_no', 'serialNumber', 's']) {
        final v = uri.queryParameters[key]?.trim() ?? '';
        if (v.isNotEmpty) return v.replaceAll(RegExp(r'\s+'), '');
      }
    }

    final lines = trimmed
        .split(RegExp(r'[\r\n,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final keyMatch = RegExp(
      r'^(?:s/?n|serial(?:\s*(?:no|num|number))?|inv(?:erter)?\s*s/?n)\s*[:=\-]\s*(.+)$',
      caseSensitive: false,
    );
    for (final line in lines) {
      final m = keyMatch.firstMatch(line);
      if (m != null) {
        final val = (m.group(1) ?? '').trim().replaceAll(RegExp(r'\s+'), '');
        if (val.isNotEmpty) return val;
      }
    }

    // Fallback: remove whitespace/control characters on single barcode value
    final firstLine = lines.isNotEmpty ? lines.first : trimmed;
    return firstLine.replaceAll(RegExp(r'[\x00-\x1F\x7F\s]+'), '');
  }

  /// Validates JPEG magic bytes (`FF D8 FF`).
  static bool isValidJpegBytes(Uint8List bytes) {
    return bytes.length >= 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
  }

  /// Ensures all mandatory fields (Customer, Manufacturer, Serial, JPEG Photo) are present.
  static String? validateSubmission({
    required String? customerId,
    required String? manufacturerName,
    required String serialNumber,
    Uint8List? newPhotoBytes,
    String? newPhotoFileName,
    String? existingPhotoStoragePath,
  }) {
    if (customerId == null || customerId.trim().isEmpty) {
      return 'Please select a completed PM Surya Ghar customer.';
    }
    if (manufacturerName == null || manufacturerName.trim().isEmpty) {
      return 'Manufacturer Name is required.';
    }
    final normSerial = normalizeSerial(serialNumber);
    if (normSerial.length < 3) {
      return 'Inverter Serial Number is required (minimum 3 characters).';
    }

    final hasExisting = existingPhotoStoragePath != null &&
        existingPhotoStoragePath.trim().isNotEmpty;
    final hasNew = newPhotoBytes != null && newPhotoBytes.isNotEmpty;

    if (!hasNew && !hasExisting) {
      return 'Inverter Serial Number Photo (JPEG) is required.';
    }
    if (hasNew) {
      if (newPhotoBytes.length > maxPhotoBytes) {
        return 'Inverter Serial Number Photo must be under 15 MB.';
      }
      final ext = (newPhotoFileName ?? '').split('.').last.toLowerCase();
      final extOk = ext == 'jpg' || ext == 'jpeg';
      if (!isValidJpegBytes(newPhotoBytes) && !extOk) {
        return 'Inverter Serial Number Photo must be a valid JPEG (.jpg / .jpeg) image.';
      }
      if (!isValidJpegBytes(newPhotoBytes)) {
        return 'Uploaded file does not have valid JPEG image encoding.';
      }
    }
    return null;
  }

  /// Computes dashboard KPI counts and splits Pending vs Updated lists cleanly without duplicates.
  static PmInverterDashboardSummary computeDashboardSummary(
    List<PmCompletedInstallationItem> items,
  ) {
    final Map<String, PmCompletedInstallationItem> dedup = {};
    for (final item in items) {
      if (item.customerId.trim().isEmpty) continue;
      final existing = dedup[item.customerId];
      if (existing == null ||
          (!existing.hasInverterDetails && item.hasInverterDetails)) {
        dedup[item.customerId] = item;
      }
    }

    final updated = <PmCompletedInstallationItem>[];
    final pending = <PmCompletedInstallationItem>[];

    for (final item in dedup.values) {
      if (item.hasInverterDetails) {
        updated.add(item);
      } else {
        pending.add(item);
      }
    }

    updated.sort((a, b) {
      final at = a.inverterRecord?.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.inverterRecord?.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });

    pending.sort((a, b) =>
        a.customerName.toLowerCase().compareTo(b.customerName.toLowerCase()));

    return PmInverterDashboardSummary(
      totalCompletedInstallations: dedup.length,
      inverterDetailsUpdated: updated.length,
      inverterDetailsPending: pending.length,
      updatedList: updated,
      pendingList: pending,
    );
  }

  /// Searches items across Customer Name, Consumer Number, Village, Manufacturer & Serial Number.
  static List<PmCompletedInstallationItem> searchItems(
    List<PmCompletedInstallationItem> items,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return items;
    final normQ = ConsumerNoNormalizer.normalize(q).toLowerCase();
    return items.where((item) {
      final nameMatch = item.customerName.toLowerCase().contains(q);
      final mobileMatch = item.mobile.toLowerCase().contains(q);
      final cnoMatch = item.consumerNo.toLowerCase().contains(q) ||
          (normQ.isNotEmpty &&
              item.normalizedConsumerNo.toLowerCase().contains(normQ));
      final villageMatch = item.displayVillage.toLowerCase().contains(q);
      final mfgMatch =
          (item.inverterRecord?.manufacturerName ?? '').toLowerCase().contains(q);
      final serialMatch =
          (item.inverterRecord?.serialNumber ?? '').toLowerCase().contains(q) ||
              (item.inverterRecord?.normalizedSerialNo ?? '')
                  .toLowerCase()
                  .contains(q);
      return nameMatch ||
          mobileMatch ||
          cnoMatch ||
          villageMatch ||
          mfgMatch ||
          serialMatch;
    }).toList();
  }

  /// Builds Excel (.xlsx) workbook with Customer Name, Consumer Number, Village,
  /// Manufacturer, Serial Number, and Photo Reference.
  static Uint8List buildInverterExcelBytes(
    List<PmCompletedInstallationItem> items, {
    bool includePending = true,
    Map<String, String> signedPhotoUrlByCustomerId = const {},
  }) {
    final summary = computeDashboardSummary(items);
    final exportRows = includePending
        ? [...summary.updatedList, ...summary.pendingList]
        : summary.updatedList;

    final excel = Excel.createExcel();
    const sheetName = 'Inverter Data';
    final sheet = excel[sheetName];
    excel.setDefaultSheet(sheetName);
    if (excel.sheets.containsKey('Sheet1')) {
      excel.delete('Sheet1');
    }

    sheet.appendRow([
      TextCellValue('SIYA ONE - PM Surya Ghar Inverter Data Report'),
    ]);
    sheet.appendRow([
      TextCellValue('Generated: ${_dtf.format(DateTime.now())}'),
    ]);
    sheet.appendRow([
      TextCellValue(
        'Completed Installations: ${summary.totalCompletedInstallations} | '
        'Updated: ${summary.inverterDetailsUpdated} | '
        'Pending: ${summary.inverterDetailsPending}',
      ),
    ]);
    sheet.appendRow([TextCellValue('')]);

    final headers = <String>[
      'Sr.',
      'Customer Name',
      'Consumer Number',
      'Village',
      'Manufacturer',
      'Serial Number',
      'Photo Reference',
      'System Capacity',
      'Inverter Status',
      'PM Portal Uploaded',
      'Updated At',
    ];
    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

    for (var i = 0; i < exportRows.length; i++) {
      final item = exportRows[i];
      final inv = item.inverterRecord;
      final signed = signedPhotoUrlByCustomerId[item.customerId];
      final photoRef = inv == null
          ? '-'
          : ((signed != null && signed.isNotEmpty) ? signed : inv.photoReference);

      sheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(item.customerName),
        TextCellValue(item.normalizedConsumerNo.isNotEmpty
            ? item.normalizedConsumerNo
            : item.consumerNo),
        TextCellValue(item.displayVillage),
        TextCellValue(inv?.manufacturerName ?? '-'),
        TextCellValue(inv?.serialNumber ?? '-'),
        TextCellValue(photoRef),
        TextCellValue(item.systemCapacity.isNotEmpty ? item.systemCapacity : '-'),
        TextCellValue(item.hasInverterDetails ? 'Updated' : 'Pending'),
        TextCellValue(
          !item.hasInverterDetails
              ? '-'
              : (inv!.pmPortalUploaded ? 'Done (Ticked)' : 'Pending'),
        ),
        TextCellValue(
          inv?.updatedAt != null ? _dtf.format(inv!.updatedAt!.toLocal()) : '-',
        ),
      ]);
    }

    final encoded = excel.encode();
    return Uint8List.fromList(encoded ?? const <int>[]);
  }

  /// Staff / Admin / Inverter Data Collector eligibility:
  /// includes all completed installations, portal-flagged sites
  /// (`inverter_collection_required`), and existing uploaded records.
  static bool isEligibleForStaffOrAdmin({
    required String installationStatus,
    required bool inverterCollectionRequired,
    required bool hasExistingInverterRecord,
  }) {
    if (hasExistingInverterRecord || inverterCollectionRequired) return true;
    return installationStatus.trim().toLowerCase().contains('completed');
  }

  /// Sub Vendor Inverter Data should include only registered assigned work sites
  /// (`vendor_site_assignments` with portal registration/flag), completed installations,
  /// or existing inverter records — NOT un-registered pre-portal PM Surya Ghar leads.
  static bool isEligibleForSubVendor({
    required bool hasAssignedSite,
    required String installationStatus,
    required bool hasExistingInverterRecord,
    bool inverterCollectionRequired = false,
    String applicationId = '',
  }) {
    if (hasExistingInverterRecord) return true;
    if (installationStatus.trim().toLowerCase().contains('completed')) return true;
    if (!hasAssignedSite) return false;
    return inverterCollectionRequired || applicationId.trim().isNotEmpty;
  }
}
