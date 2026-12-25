import 'package:get_it/get_it.dart';
import 'package:ruko/app/gallery/utils/photo_locations.dart';

/// Global ServiceLocator instance
final GetIt sl = GetIt.instance;

/// Initialize service locator for production environment
Future<void> setupServiceLocator() async {
  sl.registerLazySingleton(PhotoLocations.new);
}
