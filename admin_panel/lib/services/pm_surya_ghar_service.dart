import 'dart:typed_data';
import 'package:siya_shared/siya_shared.dart';
import 'supabase_service.dart';
import '../utils/universal_file_saver.dart';

class PmSuryaGharService {
  static PmSuryaGharRepository get repo => PmSuryaGharRepository(SupabaseService.client);

  static Future<String?> exportBytes({
    required Uint8List bytes,
    required String fileName,
    String? dialogTitle,
  }) {
    return saveFileUniversal(
      bytes: bytes,
      fileName: fileName,
      dialogTitle: dialogTitle,
    );
  }
}
