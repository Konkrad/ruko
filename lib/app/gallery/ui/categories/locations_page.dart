import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/places_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/app/gallery/ui/widgets/photos_card.dart';
import 'package:ruko/core/enums/status.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

@RoutePage()
class LocationsPage extends StatelessWidget {
  const LocationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: Colors.black,
      appBar: CustomAppbar(title: "Places"),
      body: BlocBuilder<AlbumsCubit, AlbumsState>(
        buildWhen: (prev, next) => prev.defaultAlbum != next.defaultAlbum,
        builder: (context, state) {
          final album = state.defaultAlbum;
          if (album == null) {
            return const SizedBox.shrink();
          }
          return BlocProvider(
            create: (context) => PlacesCubit(
              album.path,
              trash: context.read<TrashCubit>(),
              kept: context.read<KeptCubit>(),
            )..load(),
            child: const PlacesView(),
          );
        },
      ),
    );
  }
}

class PlacesView extends StatelessWidget {
  const PlacesView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlacesCubit, PlacesState>(
      builder: (context, state) {
        final loading =
            state.status == TaskStatus.initial ||
            state.status == TaskStatus.running;
        if (state.places.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 24,
              children: [
                if (loading) const CircularProgressIndicator(),
                Text(
                  state.denied
                      ? "ruko can't see where your photos were taken"
                      : loading
                      ? _progress(state)
                      : state.status == TaskStatus.error
                      ? "couldn't load your places"
                      : "no photos left with a location",
                  textAlign: TextAlign.center,
                ).bodySmall(fontSize: 10),
                if (state.denied)
                  StyledButton.filled(
                    title: "open settings",
                    onPressed: openAppSettings,
                  ),
              ],
            ).p(all: 24),
          );
        }
        return Column(
          children: [
            Expanded(
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                ),
                itemCount: state.places.length,
                itemBuilder: (context, index) {
                  final place = state.places[index];
                  return PhotosCard(
                    key: ValueKey(place.town),
                    title: place.name,
                    subtitle: place.town.country,
                    asset: place.assets[0],
                    secondary: place.assets[1],
                    length: place.assets.length,
                    onTap: () => _open(context, place),
                  ).p(all: 12);
                },
              ),
            ),
            if (loading)
              SafeArea(
                top: false,
                child: Text(_progress(state)).bodySmall(fontSize: 8).p(all: 12),
              ),
          ],
        );
      },
    );
  }

  String _progress(PlacesState state) => state.total == 0
      ? "looking for places"
      : "checked ${state.checked} of ${state.total}";

  Future<void> _open(BuildContext context, Place place) async {
    HapticFeedback.selectionClick();
    final cubit = context.read<PlacesCubit>();
    await context.router.push(
      GenericSwiperRoute(
        title: place.name,
        path: cubit.path,
        initialAssets: place.assets,
      ),
    );
    if (!context.mounted) return;
    await context.read<AlbumsCubit>().loadAlbums();
  }
}
