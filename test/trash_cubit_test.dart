import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:ruko/app/gallery/cubit/assets_paginator_cubit.dart';
import 'package:ruko/app/gallery/cubit/trash_cubit.dart';

import 'fake_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => HydratedBloc.storage = MemoryStorage());

  test('survives a restart', () {
    final library = FakeLibrary(3);
    TrashCubit()
      ..add(library.asset('0'))
      ..add(library.asset('1'))
      ..restore({'0'});

    expect(TrashCubit().state.items, {'1': 1100});
  });

  test('never deletes a different photo that reused the id', () async {
    final library = FakeLibrary(3);
    final trash = TrashCubit()
      ..add(library.asset('0'))
      ..add(library.asset('1'));
    library.createdAt['0'] = 99999;

    expect(await trash.empty(), isTrue);
    expect(library.deleteRequests, [
      ['1'],
    ]);
    expect(library.createdAt.keys, ['0', '2']);
    expect(trash.state.count, 0);
  });

  test('forgets missing photos, but not when access is revoked', () async {
    final library = FakeLibrary(3);
    final trash = TrashCubit()
      ..add(library.asset('0'))
      ..add(library.asset('1'));
    library.createdAt.remove('0');

    library.hasAccess = false;
    expect(await trash.loadAssets(), isEmpty);
    expect(trash.state.count, 2);

    library.hasAccess = true;
    expect((await trash.loadAssets()).map((e) => e.id), ['1']);
    expect(trash.state.items.keys, ['1']);
  });

  test('cancelling a later batch keeps the rest', () async {
    final library = FakeLibrary(5)..acceptedDeletes = 1;
    final trash = TrashCubit(deleteBatchSize: 2);
    for (final id in ['0', '1', '2', '3', '4']) {
      trash.add(library.asset(id));
    }

    expect(await trash.empty(), isTrue);
    expect(library.deleteRequests, hasLength(2));
    expect(trash.state.items.keys, ['0', '1', '2']);
  });

  test('a failed delete keeps everything', () async {
    final library = FakeLibrary(2)..failDelete = true;
    final trash = TrashCubit()..add(library.asset('0'));

    expect(await trash.empty(), isFalse);
    expect(trash.state.count, 1);
  });

  group('paginator', () {
    List<String> ids(AssetsPaginatorCubit cubit) =>
        cubit.state.assets.map((e) => e.id).toList();

    test('skips pages that are entirely in the trash', () async {
      final library = FakeLibrary(6);
      final trash = TrashCubit()
        ..add(library.asset('0'))
        ..add(library.asset('1'));
      final cubit = AssetsPaginatorCubit(
        library.path,
        trash: trash,
        pageSize: 2,
      );

      await cubit.loadNextPage();
      // Loads more at once after finding nothing.
      expect(ids(cubit), ['2', '3', '4', '5']);
    });

    test('does not skip photos after deleting shifted the pages', () async {
      final library = FakeLibrary(8);
      final trash = TrashCubit();
      final cubit = AssetsPaginatorCubit(
        library.path,
        trash: trash,
        pageSize: 2,
      );
      await cubit.loadNextPage();
      await cubit.loadNextPage();
      trash
        ..add(library.asset('0'))
        ..add(library.asset('1'));
      await trash.empty();
      await pumpEventQueue();
      expect(ids(cubit), ['2', '3']);

      while (!cubit.paginator.hasReachedMax) {
        await cubit.loadNextPage();
      }
      expect(ids(cubit), ['2', '3', '4', '5', '6', '7']);
    });
  });
}
