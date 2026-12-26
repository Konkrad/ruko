import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

class FilterOptions {
  /// [hidden] are folders to leave out, see `HiddenFoldersCubit`.
  static Future<PMFilter> newestFirst({
    Set<String> hidden = const {},
    bool videosOnly = false,
  }) async => await canUseFolders()
      ? _byTaken(isAsc: false, where: _notIn(hidden, videosOnly: videosOnly))
      : createdAtDesc;

  static Future<PMFilter> oldestFirst({
    Set<String> hidden = const {},
  }) async => await canUseFolders()
      ? _byTaken(isAsc: true, where: _notIn(hidden))
      : createdAtAsc;

  static final createdAtDesc = FilterOptionGroup(
    orders: [
      const OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  static final createdAtAsc = FilterOptionGroup(
    orders: [
      const OrderOption(type: OrderOptionType.createDate, asc: true),
    ],
  );

  /// On Android `createDate` sorts by when a file was added to the phone, while
  /// `createDateTime` is when it was taken. These are years apart on a new
  /// phone or after restoring a backup, so sort by the same date we show.
  static PMFilter _byTaken({
    required bool isAsc,
    required String where,
  }) => CustomFilter.sql(
    where: where,
    orderBy: [
      OrderByItem(
        'coalesce(nullif(datetaken, 0), date_added * 1000)',
        isAsc,
      ),
      // Keeps the pages stable for those of the same second.
      OrderByItem('_id', isAsc),
    ],
  );

  /// What was received or sent over WhatsApp, in whichever of its folders.
  /// Null if the phone can't tell.
  static Future<PMFilter?> whatsApp({
    required bool sent,
    Set<String> hidden = const {},
  }) async => !await canUseFolders()
      ? null
      : _byTaken(
          isAsc: false,
          where: [
            _photosAndVideos,
            _notEmpty,
            "relative_path LIKE '%whatsapp%'",
            "relative_path ${sent ? '' : 'NOT '}LIKE '%/sent/%'",
            ...hidden.map(_isNotIn),
          ].join(' AND '),
        );

  // The plugin only adds the types if there is no other condition.
  static const _photosAndVideos = 'media_type IN (1, 3)';
  static const _videos = 'media_type = 3';

  /// Files without anything in them, like after a copy that was interrupted.
  /// There is nothing to see or to decide on.
  static const _notEmpty = '(_size IS NULL OR _size > 0)';

  static String _notIn(Set<String> hidden, {bool videosOnly = false}) => [
    videosOnly ? _videos : _photosAndVideos,
    _notEmpty,
    ...hidden.map(_isNotIn),
  ].join(' AND ');

  // Unlike LIKE, this has no trouble with a % or _ in the name.
  static String _isNotIn(String folder) =>
      "substr(coalesce(relative_path, ''), 1, ${folder.runes.length}) "
      "!= '${folder.replaceAll("'", "''")}'";

  @visibleForTesting
  static set sortsByTaken(bool value) => _sortsByTaken = value;
  static bool _sortsByTaken = false;

  /// Whether photos can be filtered by folder, and sorted by when they were
  /// taken. Only Android has folders, and only tells either since Android 10.
  static Future<bool> canUseFolders() async {
    if (_sortsByTaken || !Platform.isAndroid) return _sortsByTaken;
    if (int.parse(await PhotoManager.systemVersion()) < 29) return false;
    try {
      // Rather have a strange order than no photos, should a phone refuse it.
      await PhotoManager.getAssetPathList(
        onlyAll: true,
        filterOption: _byTaken(isAsc: false, where: _notIn(const {})),
      );
      return _sortsByTaken = true;
    } on PlatformException {
      return false;
    }
  }
}
