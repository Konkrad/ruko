import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';
import 'package:ruko/core/di/service_locator.dart';
import 'package:ruko/core/theme/text_extension.dart';

/// Tells whether the location is saved in a photo. Shows nothing as long as
/// that isn't known, and asks for access on tap where it's missing.
class GpsTag extends StatefulWidget {
  GpsTag(this.asset) : super(key: ValueKey('gps ${asset.id}'));

  final AssetEntity asset;

  @override
  State<GpsTag> createState() => _GpsTagState();
}

class _GpsTagState extends State<GpsTag> {
  final _locations = sl<PhotoLocations>();
  GpsStatus _status = GpsStatus.unknown;

  @override
  void initState() {
    super.initState();
    _locations.allowed.addListener(_check);
    _check();
  }

  @override
  void dispose() {
    _locations.allowed.removeListener(_check);
    super.dispose();
  }

  Future<void> _check() async {
    final status = await _locations.statusOf(widget.asset);
    if (mounted) setState(() => _status = status);
  }

  Future<void> _allow() async {
    // Android stops asking after the user declined twice.
    if (!await _locations.prepare() &&
        await Permission.accessMediaLocation.isPermanentlyDenied) {
      await openAppSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, opacity) = switch (_status) {
      GpsStatus.tagged => ("gps", 1.0),
      GpsStatus.untagged => ("no gps", 0.5),
      GpsStatus.notAllowed => ("gps?", 1.0),
      GpsStatus.unknown => (null, 0.0),
    };
    if (label == null) return const SizedBox.shrink();
    final tag = Container(
      padding: const EdgeInsets.all(4),
      color: Colors.black,
      child: Text(label).bodySmall(fontSize: 10, opacity: opacity),
    );
    return _status == GpsStatus.notAllowed
        ? GestureDetector(onTap: _allow, child: tag)
        : IgnorePointer(child: tag);
  }
}
