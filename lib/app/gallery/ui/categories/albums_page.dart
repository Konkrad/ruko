import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/photos_card.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

@RoutePage()
class AlbumsPage extends StatefulWidget {
  const AlbumsPage({super.key});

  @override
  State<AlbumsPage> createState() => _AlbumsPageState();
}

class _AlbumsPageState extends State<AlbumsPage> {
  @override
  void initState() {
    super.initState();
    _count();
  }

  Future<void> _count() async {
    final counts = context.read<CountsCubit>();
    for (final album in context.read<AlbumsCubit>().state.albums) {
      await counts.count(album.path);
      if (!mounted) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final albums = context.watch<AlbumsCubit>().state.albums;
    final counts = context.watch<CountsCubit>();
    final kept = context.watch<KeptCubit>().state;
    final trash = context.watch<TrashCubit>().state;
    return Scaffold(
      appBar: CustomAppbar(),
      body: GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
        ),
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final album = albums[index];
          final asset = album.previewAssets.firstOrNull;
          final second = album.previewAssets.elementAtOrNull(1);

          return PhotosCard(
            title: album.name,
            subtitle: "${album.assetCount} in total",
            asset: asset,
            secondary: second,
            length: counts
                .of(album.path)
                ?.let((e) => CountsCubit.left(e, kept, trash)),
            onTap: () async {
              HapticFeedback.selectionClick();
              await context.router.push(
                GenericSwiperRoute(title: album.name, path: album.path),
              );
              if (!context.mounted) return;
              await context.read<AlbumsCubit>().loadAlbums();
            },
          ).p(all: 12);
        },
      ),
    );
  }
}
