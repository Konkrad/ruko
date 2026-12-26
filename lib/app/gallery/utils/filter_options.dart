import 'dart:io';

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
  static PMFilter _byTaken({required bool isAsc}) => CustomFilter.sql(
    where: '',
    orderBy: [
      OrderByItem(
        'coalesce(nullif(datetaken, 0), date_added * 1000)',
        isAsc,
      ),
      // Keeps the pages stable for those of the same second.
      OrderByItem('_id', isAsc),
    ],
  );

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
