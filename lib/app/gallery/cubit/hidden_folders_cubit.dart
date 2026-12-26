import 'package:hydrated_bloc/hydrated_bloc.dart';

/// Folders the user is done with, like an archive. Nothing in them, or in the
/// folders inside of them, shows up anywhere. Persisted across restarts.
///
/// They look like `AssetEntity.relativePath`, for example `Pictures/Archive/`.
class HiddenFoldersCubit extends HydratedCubit<Set<String>> {
  HiddenFoldersCubit() : super(const {});

  void toggle(String folder) => emit(
    state.contains(folder) ? ({...state}..remove(folder)) : {...state, folder},
  );

  @override
  Set<String> fromJson(Map<String, dynamic> json) =>
      Set<String>.from(json['folders'] as List);

  @override
  Map<String, dynamic> toJson(Set<String> state) => {
    'folders': state.toList(),
  };
}
