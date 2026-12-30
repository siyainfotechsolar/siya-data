import 'package:supabase_flutter/supabase_flutter.dart';

/// Resolves private Supabase Storage URLs (even when legacy rows stored
/// `/object/public/<bucket>/<path>` URLs) into short-lived authenticated signed URLs.
class StorageUrlHelper {
  static final RegExp _storageObjectRegex = RegExp(
    r'/storage/v1/object/(?:public|sign|authenticated)/([^/]+)/(.+?)(?:\?.*)?$',
  );

  /// Extracts `(bucket, objectPath)` if [rawUrl] points to a Supabase Storage object.
  static ({String bucket, String path})? parseStorageUrl(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return null;
    final match = _storageObjectRegex.firstMatch(rawUrl.trim());
    if (match == null) return null;
    final bucket = match.group(1);
    final rawPath = match.group(2);
    if (bucket == null || bucket.isEmpty || rawPath == null || rawPath.isEmpty) {
      return null;
    }
    return (bucket: bucket, path: Uri.decodeFull(rawPath));
  }

  /// Returns a freshly signed URL for [storagePath] or a Supabase storage [rawUrl].
  /// Falls back cleanly to [rawUrl] when the URL is external or storage signing fails.
  static Future<String?> resolveSignedUrl(
    SupabaseClient? client, {
    String? rawUrl,
    String? storagePath,
    String defaultBucket = 'customer-documents',
    int expiresInSeconds = 3600,
  }) async {
    if (client != null) {
      final path = storagePath?.trim();
      if (path != null && path.isNotEmpty) {
        try {
          return await client.storage
              .from(defaultBucket)
              .createSignedUrl(path, expiresInSeconds);
        } catch (_) {}
      }
      final parsed = parseStorageUrl(rawUrl);
      if (parsed != null) {
        try {
          return await client.storage
              .from(parsed.bucket)
              .createSignedUrl(parsed.path, expiresInSeconds);
        } catch (_) {}
      }
    }
    return (rawUrl != null && rawUrl.trim().isNotEmpty) ? rawUrl.trim() : null;
  }
}
