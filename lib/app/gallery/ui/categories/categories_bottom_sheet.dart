import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/modals/scrollable_sheet_page.dart';
import 'package:ruko/core/theme/text_extension.dart';

@RoutePage()
class CategoriesBottomSheetPage extends StatelessWidget {
  const CategoriesBottomSheetPage({super.key});

  @override
  Widget build(BuildContext context) {
    final unsaved = context.watch<KeptCubit>().state.unsaved.length;
    final camera = context.watch<AlbumsCubit>().state.camera;
    return ScrollableSheetPage(
      child: SingleChildScrollView(
        child: SafeArea(
          child: Column(
            spacing: 8,
            children: [
              if (unsaved > 0)
                ListTile(
                  leading: Icon(Pixel.save),
                  title: Text("save whatsapp ($unsaved)").bodySmall(),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(const SaveWhatsAppRoute());
                  },
                ),
              if (camera != null)
                ListTile(
                  leading: Icon(Pixel.camera),
                  title: const Text("camera").bodySmall(),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    context.router.push(
                      GenericSwiperRoute(title: camera.name, path: camera.path),
                    );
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
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const ShuffledAssetsRoute());
                },
              ),
              ListTile(
                leading: Icon(Pixel.calendararrowleft),
                title: const Text("oldest first").bodySmall(),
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
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.router.push(const VideosOnlyRoute());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
