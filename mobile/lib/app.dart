import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/api/api_client.dart';
import 'package:ride_tracking_app/core/dependencies.dart';
import 'package:ride_tracking_app/core/session/session_store.dart';
import 'package:ride_tracking_app/core/theme.dart';
import 'package:ride_tracking_app/features/auth/auth_cubit.dart';
import 'package:ride_tracking_app/features/auth/login_screen.dart';
import 'package:ride_tracking_app/features/home/home_screen.dart';
import 'package:ride_tracking_app/features/rides/ride_store.dart';
import 'package:ride_tracking_app/features/sync/sync_cubit.dart';
import 'package:ride_tracking_app/features/sync/sync_worker.dart';
import 'package:ride_tracking_app/features/tracking/location_service.dart';
import 'package:ride_tracking_app/features/tracking/tracking_cubit.dart';

class RideTrackingApp extends StatelessWidget {
  const RideTrackingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthCubit(api: getIt<ApiClient>(), session: getIt<SessionStore>())..restore(),
      child: MaterialApp(
        title: 'Ride Tracker',
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        home: const _AuthGate(),
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      buildWhen: (previous, current) =>
          previous.status != current.status || previous.rider?.id != current.rider?.id,
      builder: (context, state) {
        switch (state.status) {
          case AuthStatus.checking:
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          case AuthStatus.signedOut:
            return const LoginScreen();
          case AuthStatus.signedIn:
            return _SignedIn(key: ValueKey(state.rider?.id));
        }
      },
    );
  }
}

/// Everything that runs only while a rider is signed in. Signing out disposes
/// it, which stops location tracking and uploads.
class _SignedIn extends StatelessWidget {
  const _SignedIn({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<SyncCubit>(
          lazy: false,
          create: (context) => SyncCubit(
            worker: SyncWorker(store: getIt<RideStore>(), api: getIt<ApiClient>()),
            store: getIt<RideStore>(),
            connectivity: getIt<Connectivity>(),
            onUnauthorized: context.read<AuthCubit>().sessionExpired,
          )..start(),
        ),
        BlocProvider<TrackingCubit>(
          lazy: false,
          create: (context) => TrackingCubit(
            location: getIt<LocationService>(),
            store: getIt<RideStore>(),
            onRideChanged: context.read<SyncCubit>().syncNow,
          )..start(),
        ),
      ],
      child: const HomeScreen(),
    );
  }
}
