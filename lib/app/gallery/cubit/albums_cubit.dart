import 'package:bloc/bloc.dart';
import 'package:collection/collection.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/app/gallery/utils/get_deletable_assets.dart';
import 'package:ruko/core/enums/status.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

part 'albums_cubit.freezed.dart';
part 'albums_state.dart';

class AlbumsCubit extends Cubit<AlbumsState> {
  AlbumsCubit({this.hidden}) : super(const AlbumsState());

  /// Leaves out these folders, if given.
  final HiddenFoldersCubit? hidden;

  Future<bool> hasRestrictedPermission() async {
    final permissionState = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(
        iosAccessLevel: IosAccessLevel.readWrite,
      ),
    );
    return !permissionState.hasAccess;
  }

  /// Empty if the photos can't be loaded, which is no reason to hide the album.
  Future<List<AssetEntity>> _loadPreview(AssetPathEntity path) async {
    try {
      final assets = await path.getAllDeletableAssets(page: 0, size: 5);
      if (assets.isNotEmpty) return assets;
      // The newest ones can be gone from the device already.
      return await path.getAllDeletableAssets(page: 0, size: 100);
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to load album preview assets.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.warning,
        error: e,
        stackTrace: st,
        context: 'AlbumsCubit.loadAlbums',
        metadata: {'album': path.name},
      );
      return [];
    }
  }

  /// Doesn't show the last ones in the meantime.
  Future<void> reload() {
    emit(const AlbumsState());
    return loadAlbums();
  }

  Future<void> loadAlbums() async {
    if (await hasRestrictedPermission()) {
      ErrorLogger.instance.capture(
        message: 'Insufficient permissions to access photo library.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.warning,
        context: 'AlbumsCubit.loadAlbums',
      );
      return;
    }
    emit(state.copyWith(status: TaskStatus.running));

    try {
      final paths = await PhotoManager.getAssetPathList(
        onlyAll: false,
        type: RequestType.common,
        filterOption: await FilterOptions.newestFirst(
          hidden: hidden?.state ?? const {},
        ),
      );

      List<Album> albums = [];
      for (final path in paths) {
        try {
          final assetCount = await path.assetCountAsync;
          if (assetCount == 0) continue;
          albums.add(
            Album(
              path: path,
              previewAssets: await _loadPreview(path),
              assetCount: assetCount,
            ),
          );
        } catch (e, st) {
          ErrorLogger.instance.capture(
            message: 'Failed to load album.',
            source: ErrorSource.manual,
            severity: ErrorSeverity.warning,
            error: e,
            stackTrace: st,
            context: 'AlbumsCubit.loadAlbums',
            metadata: {'album': path.name},
          );
        }
      }

      // Android lists them in no particular order.
      int rank(Album album) => album.isDefaultAlbum
          ? 0
          : album.isCamera
          ? 1
          : 2;
      albums.sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : b.assetCount.compareTo(a.assetCount);
      });
      emit(state.copyWith(albums: albums, status: TaskStatus.success));
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to load photo library album list.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'AlbumsCubit.loadAlbums',
      );
      emit(state.copyWith(status: TaskStatus.error));
    }
  }
}
