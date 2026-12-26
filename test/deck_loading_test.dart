import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/kept_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';
import 'package:ruko/core/paginator/paginator.dart';

import 'fake_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  /// How often the library is asked until there is something to see.
  Future<(int, AssetsPaginatorCubit)> open(
    FakeLibrary library, {
    int trashed = 0,
    int kept = 0,
  }) async {
    library.delay = const Duration(milliseconds: 5);
    final cubit = AssetsPaginatorCubit(
      library.path,
      trash: TrashCubit()
        ..addAll([for (var i = 0; i < trashed; i++) library.asset('$i')]),
      kept: KeptCubit()
        ..keep([
          for (var i = trashed; i < trashed + kept; i++) library.asset('$i'),
        ]),
      stack: true,
    );
    final loading = cubit.loadNextPage();
    await cubit.stream.firstWhere((e) => e.assets.isNotEmpty);
    final requests = library.requests;
    await loading;
    return (requests, cubit);
  }

  test('gets past thousands of decided photos quickly', () async {
    final (requests, cubit) = await open(
      FakeLibrary(6000),
      trashed: 4000,
      kept: 1500,
    );
    expect(cubit.state.assets.first.id, '5500');
    expect(requests, lessThan(20));
    await cubit.close();
  });

  test('shows something with thousands of the same time', () async {
    final library = FakeLibrary(5000);
    library.createdAt.updateAll((_, _) => 1000);
    final (requests, cubit) = await open(library);
    expect(cubit.state.cards.first.length, lessThanOrEqualTo(30));
    expect(requests, lessThan(20));
    await cubit.close();
  });

  test('fails instead of loading forever, and can try again', () async {
    final library = FakeLibrary(3)..failLoad = true;
    final cubit = AssetsPaginatorCubit(library.path, trash: TrashCubit());
    await cubit.loadNextPage();
    await pumpEventQueue();
    expect(cubit.state.status, PaginatorStatus.error);
    library.failLoad = false;
    await cubit.loadNextPage();
    expect(cubit.state.assets, hasLength(3));
    expect(cubit.state.isDone, isTrue);
    await cubit.close();
  });

  test('finds every photo once, with pages of different sizes', () async {
    final library = FakeLibrary(1000);
    final cubit = AssetsPaginatorCubit(
      library.path,
      trash: TrashCubit()
        ..addAll([
          for (var i = 0; i < 1000; i++)
            if (i < 300 || (i > 400 && i < 800)) library.asset('$i'),
        ]),
      stack: true,
    );
    while (!cubit.state.isDone) {
      await cubit.loadNextPage();
    }
    expect(cubit.state.assets.map((e) => e.id), [
      for (var i = 300; i <= 400; i++) '$i',
      for (var i = 800; i < 1000; i++) '$i',
    ]);
    await cubit.close();
  });
}
