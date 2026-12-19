import 'package:dio/dio.dart';
import 'package:ride_tracking_app/core/api/api_exception.dart';
import 'package:ride_tracking_app/core/session/session_store.dart';
import 'package:ride_tracking_app/features/rides/models.dart';
import 'package:ride_tracking_app/features/sync/sync_worker.dart';

/// Talks to the Django backend. Every failure becomes an [ApiException].
class ApiClient implements RideApi {
  ApiClient({required String baseUrl, required SessionStore session})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl,
            connectTimeout: const Duration(seconds: 10),
            sendTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 20),
            contentType: Headers.jsonContentType,
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = session.token;
          if (token != null) options.headers['Authorization'] = 'Token $token';
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;

  Future<AuthSession> register({required String name, required String email, required String password}) {
    return _call(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/auth/register/',
        data: {'name': name, 'email': email, 'password': password},
      );
      return AuthSession.fromJson(response.data!);
    });
  }

  Future<AuthSession> login({required String email, required String password}) {
    return _call(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/auth/login/',
        data: {'email': email, 'password': password},
      );
      return AuthSession.fromJson(response.data!);
    });
  }

  /// Checks that the saved token still works.
  Future<Rider> me() {
    return _call(() async {
      final response = await _dio.get<Map<String, dynamic>>('/api/auth/me/');
      return Rider.fromJson(response.data!);
    });
  }

  @override
  Future<void> upsertRide(LocalRide ride) {
    return _call(() => _dio.put<void>('/api/rides/${ride.id}/', data: ride.toApiJson()));
  }

  @override
  Future<void> uploadPoints(String rideId, List<StoredPoint> points) {
    return _call(
      () => _dio.post<void>(
        '/api/rides/$rideId/points/',
        data: {
          'points': [for (final point in points) point.fix.toApiJson()],
        },
      ),
    );
  }

  Future<T> _call<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on DioException catch (error) {
      throw _toApiException(error);
    }
  }

  static ApiException _toApiException(DioException error) {
    final response = error.response;
    if (response == null) {
      return const ApiException(ApiFailureKind.network, "Can't reach the server.");
    }
    final status = response.statusCode ?? 0;
    final message = _messageFrom(response.data) ?? 'The server answered $status.';
    if (status == 401) return ApiException(ApiFailureKind.unauthorized, message);
    if (status == 404) return ApiException(ApiFailureKind.notFound, message);
    if (status >= 500) return ApiException(ApiFailureKind.server, message);
    return ApiException(ApiFailureKind.rejected, message);
  }

  /// The first human-readable message in a DRF error body, if there is one.
  static String? _messageFrom(Object? data) {
    if (data is Map) {
      for (final value in data.values) {
        if (value is String) return value;
        if (value is List && value.isNotEmpty) return value.first.toString();
      }
    }
    return null;
  }
}

class Rider {
  const Rider({required this.id, required this.email, required this.name});

  factory Rider.fromJson(Map<String, dynamic> json) => Rider(
        id: json['id'] as int,
        email: json['email'] as String,
        name: json['name'] as String,
      );

  final int id;
  final String email;
  final String name;

  Map<String, Object?> toJson() => {'id': id, 'email': email, 'name': name};
}

class AuthSession {
  const AuthSession({required this.token, required this.rider});

  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
        token: json['token'] as String,
        rider: Rider.fromJson(json['rider'] as Map<String, dynamic>),
      );

  final String token;
  final Rider rider;
}
