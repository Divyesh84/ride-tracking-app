import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:get_it/get_it.dart';
import 'package:ride_tracking_app/core/api/api_client.dart';
import 'package:ride_tracking_app/core/config.dart';
import 'package:ride_tracking_app/core/session/session_store.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/tracking/location_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final GetIt getIt = GetIt.instance;

/// Long-lived services. Cubits are created by the widgets that own them.
Future<void> configureDependencies() async {
  final session = SessionStore(await SharedPreferences.getInstance());
  final database = await LocalDatabase.open();
  getIt
    ..registerSingleton<SessionStore>(session)
    ..registerSingleton<RideStore>(SqfliteRideStore(database))
    ..registerSingleton<ApiClient>(ApiClient(baseUrl: AppConfig.apiBaseUrl, session: session))
    ..registerSingleton<LocationService>(LocationService())
    ..registerSingleton<Connectivity>(Connectivity());
}
