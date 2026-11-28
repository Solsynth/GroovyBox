/// Structured error emitted by a platform MusicKit backend (native SDK or
/// MusicKit JS WebView bridge).
class MusicKitError {
  const MusicKitError({
    required this.code,
    required this.message,
    this.details,
  });

  /// Machine-readable error code, e.g. `ERR_DRM_FAILURE`, `ERR_NETWORK`,
  /// `ERR_SUBSCRIPTION_EXPIRED`, `ERR_OFFLINE_UNAVAILABLE`,
  /// `ERR_ANDROID_SDK_MISSING`, `ERR_AUTH_EXPIRED`.
  final String code;

  /// Human-readable description of the error.
  final String message;

  /// Optional platform-specific diagnostic payload.
  final Object? details;

  factory MusicKitError.fromMap(Map<String, dynamic> map) {
    return MusicKitError(
      code: map['code']?.toString() ?? 'ERR_UNKNOWN',
      message: map['message']?.toString() ?? 'Unknown Apple Music error',
      details: map['details'],
    );
  }

  Map<String, dynamic> toMap() => {
        'code': code,
        'message': message,
        if (details != null) 'details': details,
      };

  @override
  String toString() => 'MusicKitError($code: $message)';
}
