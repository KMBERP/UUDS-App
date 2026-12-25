import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../db/db_helper.dart';

/// Everything to do with where UUDS photos/backups/reports live on disk.
///
/// Two locations are used together, on purpose:
///
/// 1. A private **working copy** under the app's own external files area
///    (`Android/data/<pkg>/files/UUDS/...`). No special runtime permission
///    is needed for this on ANY Android version, so it always works. This
///    is the copy the app itself reads from (Gallery tab, Reports, PDF
///    generation, backups) — reliable and guaranteed to exist.
/// 2. A **public mirror copy** written straight into the device's Pictures
///    folder via the Android MediaStore API (`publishToGallery`), organised
///    exactly as `Pictures/UUDS/<Aircraft>/<InspectionType>/<Location>/...`.
///    This is what makes photos show up immediately in the Gallery/Photos
///    app and any file manager, in the correct sub-folder. Using MediaStore
///    (instead of the old "All files access" permission) means no special
///    permission dialog is needed and the app stays compliant with Play
///    Store policy.
class StoragePaths {
  StoragePaths._();

  static const MethodChannel _mediaChannel = MethodChannel('uuds/photo_store');
  static const String publicRootPath = '/storage/emulated/0/Pictures/UUDS';
  static String? _cachedRootPath;

  static String sanitizePathComponent(String s) => s.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');
  static String sanitizeFileName(String s) => s.trim().replaceAll(RegExp(r'[\\/:*?"<>|\s]'), '_');

  /// Builds a uniform, easy-to-read filename for all Tag photos:
  /// `TAG_<Aircraft>_<Type>_<Location>[_<PartNo>]_<stamp>.jpg`
  static String buildTagFileName({
    required String aircraftReg,
    required String inspectionTypeLabel,
    required String location,
    String partNo = '',
    required String stamp,
  }) {
    final ac = sanitizeFileName(aircraftReg);
    final type = sanitizeFileName(inspectionTypeLabel);
    final loc = sanitizeFileName(location);
    final pn = sanitizeFileName(partNo.toUpperCase());
    if (pn.isNotEmpty && pn != 'N_A') {
      return 'TAG_${ac}_${type}_${loc}_${pn}_$stamp.jpg';
    }
    return 'TAG_${ac}_${type}_${loc}_$stamp.jpg';
  }

  static String _sanitize(String s) => sanitizePathComponent(s);

  /// Requests Android media/storage read permission so photos stored in
  /// `Pictures/UUDS` can be read back directly by the app on Android 10-15+.
  static Future<void> ensureMediaReadPermission() async {
    if (!Platform.isAndroid) return;
    try {
      final photosStatus = await Permission.photos.status;
      if (!photosStatus.isGranted && !photosStatus.isLimited) {
        await Permission.photos.request();
      }
      final storageStatus = await Permission.storage.status;
      if (!storageStatus.isGranted) {
        await Permission.storage.request();
      }
    } catch (_) {}
  }

  /// Resolves a stored photo path to an existing file on disk, seamlessly
  /// falling back between private app storage (`Android/data/.../UUDS/...`)
  /// and public shared storage (`Pictures/UUDS/...`).
  static String resolvePhotoPath(String storedPath) {
    if (storedPath.isEmpty) return storedPath;
    if (File(storedPath).existsSync()) return storedPath;

    const marker = '/UUDS/';
    final idx = storedPath.indexOf(marker);
    if (idx != -1) {
      final rel = storedPath.substring(idx + marker.length);
      final publicCandidate = '$publicRootPath/$rel';
      if (File(publicCandidate).existsSync()) return publicCandidate;

      if (_cachedRootPath != null) {
        final privateCandidate = '$_cachedRootPath/$rel';
        if (File(privateCandidate).existsSync()) return privateCandidate;
      }
    }
    return storedPath;
  }

  static File resolvePhotoFile(String storedPath) => File(resolvePhotoPath(storedPath));

  /// Expected public path in `Pictures/UUDS/...` after `publishToGallery`.
  static String publicPhotoPath({
    required String aircraftReg,
    required String inspectionTypeLabel,
    required String location,
    required String fileName,
    bool isTag = false,
  }) {
    final sub = isTag ? 'Part_Tags' : 'Photos';
    return '$publicRootPath/$sub/${_sanitize(aircraftReg)}/${_sanitize(inspectionTypeLabel)}/${_sanitize(location)}/${sanitizeFileName(fileName)}';
  }

  /// Cleans redundant duplicate copies from Android/data that already exist in Pictures/UUDS,
  /// updates SQLite `filePath` to point to the public file, and repairs any missing paths.
  static Future<int> cleanDuplicateStorageCopies() async {
    int cleaned = 0;
    try {
      final workingRoot = await root();
      final publicRoot = Directory(publicRootPath);
      if (await publicRoot.exists()) {
        await for (final entity in workingRoot.list(recursive: true)) {
          if (entity is File && entity.path.toLowerCase().endsWith('.jpg')) {
            final relPath = entity.path.substring(workingRoot.path.length);
            final publicFile = File('${publicRoot.path}$relPath');
            if (publicFile.existsSync() && publicFile.lengthSync() == entity.lengthSync()) {
              try {
                // Verify we actually have read access to the public file before deleting working copy
                final raf = publicFile.openSync(mode: FileMode.read);
                raf.closeSync();
                await DBHelper.instance.updatePhotoFilePath(entity.path, publicFile.path);
                entity.deleteSync();
                cleaned++;
              } catch (_) {}
            }
          }
        }
      }
      await DBHelper.instance.repairMissingPhotoPaths(publicRootPath);
    } catch (_) {}
    return cleaned;
  }

  /// `Android/data/<pkg>/files/UUDS` — created if missing.
  static Future<Directory> root() async {
    final base = await getExternalStorageDirectory();
    final dir = Directory('${base!.path}/UUDS');
    _cachedRootPath = dir.path;
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// `UUDS / [Photos | Part_Tags] / <Aircraft Reg> / <Inspection Type> / <Location>` working folder
  /// used to store the private, always-reliable copy of each photo.
  static Future<Directory> photoDirectory({
    required String aircraftReg,
    required String inspectionTypeLabel,
    required String location,
    bool isTag = false,
  }) async {
    final sub = isTag ? 'Part_Tags' : 'Photos';
    final dir = Directory(
      '${(await root()).path}/$sub/${_sanitize(aircraftReg)}/${_sanitize(inspectionTypeLabel)}/${_sanitize(location)}',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// UUDS / Backups
  static Future<Directory> backupsDirectory() async {
    final dir = Directory('${(await root()).path}/Backups');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// UUDS / Reports
  static Future<Directory> reportsDirectory() async {
    final dir = Directory('${(await root()).path}/Reports');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// Mirrors an already-saved photo into the device's public Gallery via
  /// MediaStore, nested as:
  /// `Pictures/UUDS/[Photos | Part_Tags]/<Aircraft>/<InspectionType>/<Location>/<fileName>`.
  /// Returns the real success/error info from the native side so a failure
  /// can be shown to the user instead of silently disappearing. Failure
  /// here is non-fatal either way — the private working copy (used by the
  /// app itself) is always saved regardless of this result.
  static Future<GalleryPublishResult> publishToGallery({
    required String sourcePath,
    required String aircraftReg,
    required String inspectionTypeLabel,
    required String location,
    required String fileName,
    bool isTag = false,
  }) async {
    if (!Platform.isAndroid) {
      return const GalleryPublishResult(success: false, error: 'Not on Android');
    }
    try {
      final raw = await _mediaChannel.invokeMethod('publishToGallery', {
        'sourcePath': sourcePath,
        'aircraft': _sanitize(aircraftReg),
        'type': _sanitize(inspectionTypeLabel),
        'location': _sanitize(location),
        'fileName': sanitizeFileName(fileName),
        'isTag': isTag,
      });
      if (raw is Map) {
        final success = raw['success'] == true;
        final error = raw['error'] as String?;
        return GalleryPublishResult(success: success, error: success ? null : error);
      }
      // Older builds returned a bare bool - stay compatible with those too.
      if (raw is bool) {
        return GalleryPublishResult(success: raw, error: raw ? null : 'Unknown error (legacy response)');
      }
      return const GalleryPublishResult(success: false, error: 'Unexpected response from native channel');
    } on MissingPluginException {
      return const GalleryPublishResult(
        success: false,
        error: 'Native photo-store module not found in this build. '
            'This APK was built before (or without) the native mirror code - '
            'rebuild from the latest workflow run and fully uninstall the old '
            'app before installing the new one.',
      );
    } catch (e) {
      return GalleryPublishResult(success: false, error: e.toString());
    }
  }
}

/// Result of trying to mirror one photo into the public Gallery.
class GalleryPublishResult {
  final bool success;
  final String? error;
  const GalleryPublishResult({required this.success, this.error});
}
