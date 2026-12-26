import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pixelarticons/pixel.dart';
import 'package:ruko/app/gallery/cubit/albums_cubit.dart';
import 'package:ruko/app/gallery/cubit/hidden_folders_cubit.dart';
import 'package:ruko/app/gallery/utils/folders.dart';
import 'package:ruko/core/error_logger/error_log.dart';
import 'package:ruko/core/error_logger/error_logger.dart';
import 'package:ruko/core/extensions/core_extensions.dart';
import 'package:ruko/core/router/router.gr.dart';
import 'package:ruko/core/theme/text_extension.dart';
import 'package:ruko/core/widgets/custom_appbar.dart';

/// Lists all folders, to hide the ones the user is done with.
@RoutePage()
class FoldersPage extends StatefulWidget {
  const FoldersPage({super.key});

  @override
  State<FoldersPage> createState() => _FoldersPageState();
}

class _FoldersPageState extends State<FoldersPage> {
  late final Set<String> _hiddenBefore;
  List<Folder>? _folders;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _hiddenBefore = context.read<HiddenFoldersCubit>().state;
    _load();
  }

  Future<void> _load() async {
    try {
      final folders = await loadFolders();
      if (mounted) setState(() => _folders = folders);
    } catch (e, st) {
      ErrorLogger.instance.capture(
        message: 'Failed to load the folders.',
        source: ErrorSource.manual,
        severity: ErrorSeverity.error,
        error: e,
        stackTrace: st,
        context: 'FoldersPage',
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Everything that is open still has the photos of before.
  void _onLeave() {
    final hidden = context.read<HiddenFoldersCubit>().state;
    if (setEquals(hidden, _hiddenBefore)) return;
    final router = context.router;
    context.read<AlbumsCubit>().reload();
    // Not while the page is still closing.
    scheduleMicrotask(() => router.replaceAll([const SplashRouteRoute()]));
  }

  @override
  Widget build(BuildContext context) {
    final folders = _folders;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _onLeave();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: const CustomAppbar(title: "Folders"),
        body: SafeArea(
          child: _failed
              ? Center(child: const Text("couldn't load folders").bodySmall())
              : folders == null
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    const Text(
                      "tap a folder to hide it from ruko, with everything in "
                      "it. your photos stay where they are.",
                      textAlign: TextAlign.center,
                    ).bodySmall(fontSize: 10, opacity: 0.75).p(all: 12),
                    Expanded(
                      child: ListView.builder(
                        itemCount: folders.length,
                        itemBuilder: (_, index) => _FolderTile(folders[index]),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _FolderTile extends StatelessWidget {
  const _FolderTile(this.folder);

  final Folder folder;

  @override
  Widget build(BuildContext context) {
    final hidden = context.watch<HiddenFoldersCubit>().state;
    final isHidden = hidden.any(folder.path.startsWith);
    // Has to be shown from there.
    final byParent = hidden.any(
      (e) => e != folder.path && folder.path.startsWith(e),
    );
    return InkWell(
      onTap: byParent
          ? null
          : () {
              HapticFeedback.selectionClick();
              context.read<HiddenFoldersCubit>().toggle(folder.path);
            },
      child: Opacity(
        opacity: isHidden ? 0.4 : 1,
        child: Row(
          spacing: 12,
          children: [
            SizedBox(width: 16.0 * folder.depth.clamp(0, 6)),
            Icon(isHidden ? Pixel.eyeclosed : Pixel.eye, size: 20),
            Expanded(
              child: Text(
                folder.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ).bodySmall(fontSize: 10),
            ),
            Text(
              isHidden ? "hidden" : "${folder.count}",
            ).bodySmall(fontSize: 10, opacity: 0.75),
          ],
        ).p(horizontal: 12, vertical: 14),
      ),
    );
  }
}
