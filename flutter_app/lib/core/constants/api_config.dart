/// Backend API base URL configuration.
/// Change `baseUrl` when deploying to production or testing on a real Android device
/// (e.g. http://192.168.1.10:5000 or https://api.yourdomain.com).
class ApiConfig {
  ApiConfig._();

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://vehicle-os.onrender.com',
  );

  static String get apiRoot => '$baseUrl/api';
  static const Duration timeout = Duration(seconds: 20);
}
