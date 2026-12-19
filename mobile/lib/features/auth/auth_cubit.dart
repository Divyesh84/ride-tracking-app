import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ride_tracking_app/core/api/api_client.dart';
import 'package:ride_tracking_app/core/api/api_exception.dart';
import 'package:ride_tracking_app/core/session/session_store.dart';

enum AuthStatus { checking, signedOut, signedIn }

class AuthState extends Equatable {
  const AuthState({this.status = AuthStatus.checking, this.rider, this.busy = false, this.error});

  final AuthStatus status;
  final Rider? rider;
  final bool busy;
  final String? error;

  @override
  List<Object?> get props => [status, rider?.id, busy, error];
}

class AuthCubit extends Cubit<AuthState> {
  AuthCubit({required ApiClient api, required SessionStore session})
      : _api = api,
        _session = session,
        super(const AuthState());

  final ApiClient _api;
  final SessionStore _session;

  /// Signs the saved rider straight back in, so the app works offline, then
  /// checks the token in the background.
  Future<void> restore() async {
    final rider = _session.rider;
    if (_session.token == null || rider == null) {
      emit(const AuthState(status: AuthStatus.signedOut));
      return;
    }
    emit(AuthState(status: AuthStatus.signedIn, rider: rider));
    try {
      await _api.me();
    } on ApiException catch (error) {
      if (error.kind == ApiFailureKind.unauthorized) await sessionExpired();
    }
  }

  Future<void> signIn({required String email, required String password}) =>
      _authenticate(() => _api.login(email: email, password: password));

  Future<void> register({required String name, required String email, required String password}) =>
      _authenticate(() => _api.register(name: name, email: email, password: password));

  Future<void> sessionExpired() async {
    await _session.clear();
    emit(const AuthState(status: AuthStatus.signedOut, error: 'Your session expired. Please sign in again.'));
  }

  Future<void> signOut() async {
    await _session.clear();
    emit(const AuthState(status: AuthStatus.signedOut));
  }

  Future<void> _authenticate(Future<AuthSession> Function() request) async {
    emit(AuthState(status: AuthStatus.signedOut, busy: true));
    try {
      final session = await request();
      await _session.save(session);
      emit(AuthState(status: AuthStatus.signedIn, rider: session.rider));
    } on ApiException catch (error) {
      final message = error.kind == ApiFailureKind.network
          ? "Can't reach the server. Check your connection and the server address."
          : error.message;
      emit(AuthState(status: AuthStatus.signedOut, error: message));
    }
  }
}
