import 'package:bloc/bloc.dart';
import 'package:collection/collection.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/core/enums/status.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';

part 'asset_paths_cubit.freezed.dart';
part 'asset_paths_state.dart';

class AssetPathsCubit extends Cubit<AssetPathsState> {
  AssetPathsCubit({
    this.onlyAll = false,
    this.hidden,
  }) : super(const AssetPathsState());

  final bool onlyAll;

  /// Leaves out these folders, if given.
  final HiddenFoldersCubit? hidden;
  Set<String> get _hidden => hidden?.state ?? const {};

  Future<AssetPathEntity?> _loadWhatsApp({required bool sent}) async {
    try {
      final filter = await FilterOptions.whatsApp(
        sent: sent,
        hidden: _hidden,
      );
      if (filter == null) return null;
      final paths = await PhotoManager.getAssetPathList(
        onlyAll: true,
        filterOption: filter,
        type: RequestType.common,
      );
      final path = paths.firstOrNull;
      return path == null || await path.assetCountAsync == 0 ? null : path;
    } catch (e, st) {
      // No reason to not show the other photos.
      ErrorLogger.instance.capture(
        message: 'Failed to load the WhatsApp folders.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.warning,
        error: e,
        stackTrace: st,
        context: 'AssetPathsCubit.loadPaths',
      );
      return null;
    }
  }

  Future<void> loadPaths() async {
    emit(state.copyWith(status: TaskStatus.running));

    final newestFirst = await FilterOptions.newestFirst(hidden: _hidden);

    final paths = await PhotoManager.getAssetPathList(
      onlyAll: onlyAll,
      filterOption: newestFirst,
      type: RequestType.common,
    );

    final defaultReversedPath = await PhotoManager.getAssetPathList(
      onlyAll: true,
      filterOption: await FilterOptions.oldestFirst(hidden: _hidden),
      type: RequestType.common,
    );

    final videosOnlyPath = await PhotoManager.getAssetPathList(
      onlyAll: true,
      filterOption: await FilterOptions.newestFirst(
        hidden: _hidden,
        videosOnly: true,
      ),
      type: RequestType.video,
    );
    final whatsAppReceivedPath = await _loadWhatsApp(sent: false);
    final whatsAppSentPath = await _loadWhatsApp(sent: true);

    emit(
      state.copyWith(
        paths: paths.where((path) => !path.isAll).toList(),
        defaultPath: paths.firstWhereOrNull((e) => e.isAll),
        defaultReversedPath: defaultReversedPath.firstOrNull,
        // Android leaves out empty albums.
        videosOnlyPath: videosOnlyPath.firstOrNull,
        whatsAppReceivedPath: whatsAppReceivedPath,
        whatsAppSentPath: whatsAppSentPath,
        status: TaskStatus.success,
      ),
    );
  }
}
