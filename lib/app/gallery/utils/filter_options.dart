import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

class FilterOptions {
  static Future<PMFilter> newestFirst() async =>
      await _canSortByTaken() ? takenDesc : createdAtDesc;

  static Future<PMFilter> oldestFirst() async =>
      await _canSortByTaken() ? takenAsc : createdAtAsc;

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

  static final takenDesc = _byTaken(isAsc: false);
  static final takenAsc = _byTaken(isAsc: true);

  /// On Android `createDate` sorts by when a file was added to the phone, while
  /// `createDateTime` is when it was taken. These are years apart on a new
  /// phone or after restoring a backup, so sort by the same date we show.
  static PMFilter _byTaken({
    required bool isAsc,
    String where = '',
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
  static Future<PMFilter?> whatsApp({required bool sent}) async =>
      !await _canSortByTaken()
      ? null
      : sent
      ? _whatsAppSent
      : _whatsAppReceived;

  // Photos and videos. The plugin only adds the types if there is no condition.
  static const _inWhatsApp =
      "media_type IN (1, 3) AND relative_path LIKE '%whatsapp%'";
  static final _whatsAppReceived = _byTaken(
    isAsc: false,
    where: "$_inWhatsApp AND relative_path NOT LIKE '%/sent/%'",
  );
  static final _whatsAppSent = _byTaken(
    isAsc: false,
    where: "$_inWhatsApp AND relative_path LIKE '%/sent/%'",
  );

  @visibleForTesting
  static set sortsByTaken(bool value) => _sortsByTaken = value;
  static bool _sortsByTaken = false;

  /// Android 9 and older don't tell when a photo was taken.
  static Future<bool> _canSortByTaken() async {
    if (_sortsByTaken || !Platform.isAndroid) return _sortsByTaken;
    if (int.parse(await PhotoManager.systemVersion()) < 29) return false;
    try {
      // Rather have a strange order than no photos, should a phone refuse it.
      await PhotoManager.getAssetPathList(
        onlyAll: true,
        filterOption: takenDesc,
      );
      return _sortsByTaken = true;
    } on PlatformException {
      return false;
    }
  }
}
