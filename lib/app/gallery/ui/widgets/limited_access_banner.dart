import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/button.dart';
import 'package:ruko/core/theme/text_extension.dart';

/// Tells users who only shared some photos how to share all of them, and
/// starts over once they did.
class LimitedAccessBanner extends StatefulWidget {
  const LimitedAccessBanner({super.key});

  @override
  State<LimitedAccessBanner> createState() => _LimitedAccessBannerState();
}

class _LimitedAccessBannerState extends State<LimitedAccessBanner> {
  late final AppLifecycleListener _lifecycle;
  bool _limited = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    _check();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final permission = await PhotoManager.getPermissionState(
      requestOption: const PermissionRequestOption(),
    );
    if (!mounted) return;
    if (_limited && permission.isAuth) {
      context.read<AlbumsCubit>().loadAlbums();
      context.router.replaceAll([const SplashRouteRoute()]);
      return;
    }
    setState(() => _limited = permission == PermissionState.limited);
  }

  @override
  Widget build(BuildContext context) {
    if (!_limited) {
      // The page leaves the space of the navigation bar to its bottom widget.
      return SizedBox(height: MediaQuery.paddingOf(context).bottom);
    }
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            "ruko only sees the photos you picked",
            textAlign: TextAlign.center,
          ).bodySmall(fontSize: 8, opacity: 0.75),
          StyledButton.filled(
            title: "allow all photos",
            fullWidth: true,
            onPressed: openAppSettings,
          ),
        ],
      ).p(all: 12),
    );
  }
}
