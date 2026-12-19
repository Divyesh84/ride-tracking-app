import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/app.dart';
import 'package:ride_tracking_app/core/dependencies.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configureDependencies();
  runApp(const RideTrackingApp());
}
