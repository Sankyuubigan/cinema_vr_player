import '../entities/media_library_models.dart';

/// Port for listing video folders, SAF directory trees, and video items.
abstract class MediaLibraryRepository {
  Future<bool> hasPermission();

  Future<bool> requestPermission();

  Future<List<MediaFolderEntry>> listDeviceVideoFolders();

  Future<List<MediaVideoEntry>> listVideosInDeviceFolder(
    String folderId,
    String folderName,
  );

  Future<MediaFolderEntry?> pickSafFolder();

  Future<List<MediaFolderEntry>> getSavedSafFolders();

  Future<void> removeSafFolder(String treeUri);

  Future<MediaDirectoryListing> listSafDirectory(
    String treeUri, {
    String? documentId,
  });

  Future<bool> deleteVideo(String uri);
}