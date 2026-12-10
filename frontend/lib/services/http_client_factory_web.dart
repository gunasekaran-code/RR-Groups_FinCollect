import 'package:http/http.dart' as http;

/// Web uses the browser's `fetch` stack via the default `http.Client`.
http.Client createPlatformHttpClient() => http.Client();
