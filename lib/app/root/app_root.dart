import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/asset_paths_cubit.dart';
import 'package:ruko/app/gallery/cubit/counts_cubit.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/core/limiters/throttler.dart';

@RoutePage()
class AppRootPage extends StatelessWidget {
  AppRootPage({super.key});
  final throttler = Throttler(3.seconds);

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => HiddenFoldersCubit()),
        BlocProvider(
          create: (context) =>
              AssetPathsCubit(hidden: context.read<HiddenFoldersCubit>()),
        ),
        BlocProvider(create: (context) => TrashCubit()),
        BlocProvider(create: (context) => KeptCubit()),
        BlocProvider(
          create: (context) => CountsCubit(trash: context.read<TrashCubit>()),
        ),
        BlocProvider(
          create: (context) => AlbumsCubit(
            hidden: context.read<HiddenFoldersCubit>(),
          )..loadAlbums(),
          lazy: false,
        ),
      ],
      child: const AutoRouter(),
    );
  }
}
