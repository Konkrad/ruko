import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/asset_paths_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/utils/filter_options.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/modals/scrollable_sheet_page.dart';
import 'package:ruko/core/theme/text_extension.dart';

@RoutePage()
class CategoriesBottomSheetPage extends StatefulWidget {
  const CategoriesBottomSheetPage({super.key});

  @override
  State<CategoriesBottomSheetPage> createState() =>
      _CategoriesBottomSheetPageState();
}

class _CategoriesBottomSheetPageState extends State<CategoriesBottomSheetPage> {
  bool _hasFolders = false;

  @override
  void initState() {
    super.initState();
    FilterOptions.canUseFolders().then((value) {
      if (mounted) setState(() => _hasFolders = value);
    });
    final counts = context.read<CountsCubit>();
    final paths = context.read<AssetPathsCubit>().state;
    for (final path in [
      paths.defaultPath,
      paths.videosOnlyPath,
      paths.whatsAppReceivedPath,
      paths.whatsAppSentPath,
      context.read<AlbumsCubit>().state.camera?.path,
    ]) {
      if (path != null) counts.count(path);
    }
  }

  /// How many are left to go through.
  Widget? _buildLeft(AssetPathEntity? path) {
    final assets = path?.let(context.watch<CountsCubit>().of);
    if (assets == null) return null;
    final left = CountsCubit.left(
      assets,
      context.watch<KeptCubit>().state,
      context.watch<TrashCubit>().state,
    );
    return Text(left.asLeft).bodySmall(fontSize: 10, opacity: 0.75);
  }

  @override
  Widget build(BuildContext context) {
    final paths = context.watch<AssetPathsCubit>().state;
    final hidden = context.watch<HiddenFoldersCubit>().state.length;
    final unsaved = context.watch<KeptCubit>().state.unsaved.length;
    final camera = context.watch<AlbumsCubit>().state.camera;
    return ScrollableSheetPage(
      child: SingleChildScrollView(
        child: SafeArea(
          child: Column(
            spacing: 8,
            children: [
              if (camera != null)
                ListTile(
                  leading: Icon(Pixel.camera),
                  title: const Text("camera").bodySmall(),
                  trailing: _buildLeft(camera.path),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(
                      GenericSwiperRoute(title: camera.name, path: camera.path),
                    );
                  },
                ),
              if (paths.whatsAppReceivedPath case final path?)
                ListTile(
                  leading: Icon(Pixel.messagearrowleft),
                  title: const Text("whatsapp received").bodySmall(),
                  trailing: _buildLeft(path),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(
                      GenericSwiperRoute(
                        title: "WhatsApp received",
                        path: path,
                      ),
                    );
                  },
                ),
              if (paths.whatsAppSentPath case final path?)
                ListTile(
                  leading: Icon(Pixel.messagearrowright),
                  title: const Text("whatsapp sent").bodySmall(),
                  trailing: _buildLeft(path),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(
                      GenericSwiperRoute(title: "WhatsApp sent", path: path),
                    );
                  },
                ),
              if (unsaved > 0 || paths.whatsAppReceivedPath != null)
                ListTile(
                  leading: Icon(Pixel.save),
                  title: const Text("copy whatsapp to camera").bodySmall(),
                  trailing: unsaved == 0
                      ? null
                      : Text(
                          "$unsaved kept",
                        ).bodySmall(fontSize: 10, opacity: 0.75),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(const SaveWhatsAppRoute());
                  },
                ),
              ListTile(
                leading: Icon(Pixel.calendar),
                title: const Text("months").bodySmall(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const MonthsRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.map),
                title: const Text("places").bodySmall(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const LocationsRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.shuffle),
                title: const Text("shuffled").bodySmall(),
                trailing: _buildLeft(paths.defaultPath),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const ShuffledAssetsRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.calendararrowleft),
                title: const Text("oldest first").bodySmall(),
                trailing: _buildLeft(paths.defaultPath),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const OldAssetsFirstRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.group),
                title: const Text("albums").bodySmall(),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const AlbumsRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.video),
                title: const Text("videos only").bodySmall(),
                trailing: _buildLeft(paths.videosOnlyPath),
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const VideosOnlyRoute());
                },
              ),
              if (_hasFolders)
                ListTile(
                  leading: Icon(Pixel.eyeclosed),
                  title: const Text("hide folders").bodySmall(),
                  trailing: hidden == 0
                      ? null
                      : Text(
                          "$hidden hidden",
                        ).bodySmall(fontSize: 10, opacity: 0.75),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(const FoldersRoute());
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
