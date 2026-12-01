import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'i_storage_repository.dart';

class SupabaseStorageRepository implements IStorageRepository {
  final SupabaseClient _client;

  SupabaseStorageRepository(this._client);

  String _getBucketName(StorageBucket bucket) {
    switch (bucket) {
      case StorageBucket.profileImages:
        return 'profile-images';
      case StorageBucket.workerDocuments:
        return 'worker-documents';
    }
  }

  String _normalizePath(String bucketName, String rawPath) {
    var clean = rawPath.trim();
    while (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    final prefix = '$bucketName/';
    if (clean.startsWith(prefix)) {
      clean = clean.substring(prefix.length);
    }
    return clean;
  }

  @override
  Future<String> uploadFile({
    required StorageBucket bucket,
    required String path,
    required Uint8List fileBytes,
    String? mimeType,
  }) async {
    final bucketName = _getBucketName(bucket);
    final cleanPath = _normalizePath(bucketName, path);

    await _client.storage.from(bucketName).uploadBinary(
      cleanPath,
      fileBytes,
      fileOptions: FileOptions(
        upsert: true,
        contentType: mimeType,
      ),
    );

    if (bucket == StorageBucket.profileImages) {
      return _client.storage.from(bucketName).getPublicUrl(cleanPath);
    } else {
      return cleanPath; // Return path for private buckets to generate signed URLs later
    }
  }

  @override
  Future<void> deleteFile({
    required StorageBucket bucket,
    required String path,
  }) async {
    final bucketName = _getBucketName(bucket);
    final cleanPath = _normalizePath(bucketName, path);
    await _client.storage.from(bucketName).remove([cleanPath]);
  }

  @override
  Future<String> getSignedUrl({
    required StorageBucket bucket,
    required String path,
    int expiresIn = 3600,
  }) async {
    final bucketName = _getBucketName(bucket);
    final cleanPath = _normalizePath(bucketName, path);
    return await _client.storage.from(bucketName).createSignedUrl(cleanPath, expiresIn);
  }
}
