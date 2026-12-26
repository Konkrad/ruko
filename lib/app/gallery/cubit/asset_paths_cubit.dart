import 'package:bloc/bloc.dart';
import 'package:collection/collection.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/core/enums/status.dart';

part 'asset_paths_cubit.freezed.dart';
part 'asset_paths_state.dart';

class AssetPathsCubit extends Cubit<AssetPathsState> {
  AssetPathsCubit({
    this.onlyAll = false,
  }) : super(const AssetPathsState());

  final bool onlyAll;

  Future<void> loadPaths() async {
    emit(state.copyWith(status: TaskStatus.running));

    final newestFirst = await FilterOptions.newestFirst();

    final paths = await PhotoManager.getAssetPathList(
      onlyAll: onlyAll,
      filterOption: newestFirst,
      type: RequestType.common,
    );

    final defaultReversedPath = await PhotoManager.getAssetPathList(
      onlyAll: true,
      filterOption: await FilterOptions.oldestFirst(),
      type: RequestType.common,
    );

    final videosOnlyPath = await PhotoManager.getAssetPathList(
      onlyAll: true,
      filterOption: newestFirst,
      type: RequestType.video,
    );

    emit(
      state.copyWith(
        paths: paths.where((path) => !path.isAll).toList(),
        defaultPath: paths.firstWhereOrNull((e) => e.isAll),
        defaultReversedPath: defaultReversedPath.firstOrNull,
        // Android leaves out empty albums.
        videosOnlyPath: videosOnlyPath.firstOrNull,
        status: TaskStatus.success,
      ),
    );
  }
}
