# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This App Does

**Ruko** is a Flutter mobile app that gamifies camera roll cleanup. Users swipe right to keep and left to delete photos/videos — dating-app mechanics applied to photo management. Currently released on iOS; Android coming soon.

## Commands

```bash
# Install dependencies
flutter pub get
cd ios && pod install && cd ..

# Run in development
flutter run --target=lib/main_development.dart

# Code generation (routes, freezed, json) — watch mode
dart run build_runner watch

# Code generation — one shot
dart run build_runner build --delete-conflicting-outputs

# Build iOS release (from pubspec scripts)
flutter build ipa --obfuscate --split-debug-info=debug-info --target=lib/main_production.dart

# Lint (no separate lint command — analysis runs via IDE or)
flutter analyze

# Tests (photo library faked in test/fake_library.dart)
flutter test
```

**Entry points:** `lib/main_development.dart` and `lib/main_production.dart` (build flavors: development, staging, production via `lib/core/flavors.dart`).

## Architecture

### Layer Structure

```
UI Layer         → lib/app/**/ui/          (pages, widgets)
State Layer      → lib/app/**/cubit/       (Cubits with Freezed states)
Core/Infra       → lib/core/               (DI, routing, theme, utilities)
```

### Key Cubits (State Management via `flutter_bloc`)

| Cubit | Scope | Purpose |
|---|---|---|
| `AlbumsCubit` | Root (preloaded, `lazy: false`) | Album list with thumbnails |
| `AssetPathsCubit` | Root | Album path entities from photo library |
| `AssetsPaginatorCubit` | Per swiper page | Thread-safe paginated photo stream (uses `Mutex`) |
| `TrashCubit` | Root, persisted | Ruko's own trash bin: swiped away assets, untouched on the device until the bin is emptied |
| `CountsCubit` | Root | What is in each album, to show how much is left |
| `HiddenFoldersCubit` | Root, persisted | Folders left out everywhere (Android 10+). Pass them to `FilterOptions` when loading paths, everything else follows |
| `KeptCubit` | Root, persisted | What was swiped right, so decks skip it. Also which kept WhatsApp media still has to be copied to the camera folder |

All states are immutable via `freezed`. `hydrated_bloc` persists `TrashCubit`, `KeptCubit` and `HiddenFoldersCubit` across restarts.

### Navigation (`auto_route`)

Routes are defined in `lib/core/router/router.dart` and **generated** into `router.gr.dart` (do not edit manually). All routes use fade transitions. Key routes:

- `SplashRouteRoute` → checks permissions → redirects to `HomeRoute` or `PermissionRequestRoute`
- `HomeRoute` → default all-photos swiper
- `GenericSwiperRoute` — reusable swiper for any album (albums, shuffled, videos, old-first, etc.)
- `CategoriesBottomSheetRoute` — modal for selecting cleanup mode
- `TrashRoute` — review, restore or empty the trash bin
- `FSAssetRoute` — full-screen photo/video detail
- `PickBestRoute` — compare the photos of a stack, pops with the ids to keep
- `FoldersRoute` — hide folders, like an archive; leaving it reloads through the splash screen
- `CopyToCameraRoute` — copy what was kept to `DCIM/Camera`, for those who only back that up: from any finished deck, or all WhatsApp media from the menu (`CameraCopier.kt`, Android 10+)
- `TrimVideoRoute` — cut off both ends of a video, opened from the full-screen view

### App Initialization Flow

`Bootstrap.production()` → `setupServiceLocator()` (GetIt) → `HydratedBloc.storage` init → `runApp(App())` → `SplashScreen`

### Dependency Injection

`get_it` service locator configured in `lib/core/di/service_locator.dart`. New services must be registered there.

### Photo Library Integration

`photo_manager` (v3.6.4) accesses the iOS photo library. `FilterOptions` in `lib/app/gallery/utils/filter_options.dart` defines preset `PMFilter` configurations. Use `newestFirst()`/`oldestFirst()`: the plugin's `createDate` order is by when a file was added to the phone on Android, not when it was taken. Deletion uses a native method channel (`photo_utils`) to check iOS deletability before allowing swipe-to-delete.

Always delete through `deleteAssets` in `lib/app/gallery/utils/system_trash.dart`: `PhotoManager.editor.deleteWithIds` is permanent on Android. Favorites are iOS only.

`photo_manager` loads thumbnails with Glide. Where that fails, `FallbackImage` asks Android itself (`PhotoPreview.kt`), and otherwise shows what is wrong with the file.

### Video Trimming

`lib/app/gallery/utils/video_trimmer.dart` talks to our own native code over the `video_trimmer` channel: `VideoTrimmer.kt` (Media3 Transformer) and `VideoTrimmer.swift` (`AVAssetExportSession`). Both save a new video with the date and location of the original, which `photo_manager.saveVideo` can't do. The original then goes into Ruko's trash bin, so a bad trim can be undone.

### Places

`PlacesCubit` groups photos by the closest town. It works offline on purpose: the app promises that nothing leaves the phone. `Towns` searches `assets/places/towns.gz`, which `tool/build_towns.py` builds from GeoNames (CC BY 4.0, credited on the about page). Android 10+ only has the location inside of each photo, so `PhotoLocations` reads it once and caches it in `HydratedBloc.storage`; videos have no location there. `GpsTag` shows on each card whether a photo has one; it never asks for access unless tapped.

### Photo Check

`tool/photo_check/photo_check.py` is for the archive on a computer, not part of the app: it reports missing dates, GPS, broken files and duplicates, and suggests what to fill in. With `--fix` it writes accepted suggestions, through a page in the browser. It may only add what is missing, never replace a tag, and swaps a photo only after checking that the picture in the new file is the same. Guessed positions are marked `ESTIMATED` and never used for other guesses. Needs ExifTool; test with `cd tool/photo_check && python3 -m unittest`.

### Similar Photos

With `stack: true`, `AssetsPaginatorCubit` groups neighbours in `state.stacks` that were taken within a minute and 100 m of each other (`lib/app/gallery/utils/similarity.dart`). What they look like doesn't matter. Without a location, or access to it, only the time counts. A card of `AssetSwiper` therefore holds one or more assets, and swiping applies to all of them. Shuffled decks don't stack, as they load the whole library at once.

Every page makes Android query the whole library, so `AssetPaginator` loads bigger ones while everything in them was already decided on. Nothing else may go through the library before a deck shows its first card.

### Cleanup Modes

All modes feed into `GenericSwiperPage`. Modes include: Camera (Android), WhatsApp received/sent (Android 10+, by folder), By Month, By Location, Screenshots, Videos Only, Shuffle, Oldest First, Albums.

## Code Generation

After modifying any file annotated with `@freezed`, `@RoutePage()`, or `@JsonSerializable()`, run build_runner to regenerate. Generated files (`*.freezed.dart`, `*.g.dart`, `router.gr.dart`) are committed to the repo.

## Key Utilities

- **`core_extensions.dart`** — `.let()`, `.letOrElse()`, `.withDefault()`, `.p()` (padding shorthand), `.blur()`
- **`Throttler` / `Debouncer`** — in `lib/core/limiters/`
- **`Paginator<T>`** — generic, mutex-protected pagination base class in `lib/core/paginator/`
- **`TaskStatus` enum** — `initial | running | success | error` for loading states
