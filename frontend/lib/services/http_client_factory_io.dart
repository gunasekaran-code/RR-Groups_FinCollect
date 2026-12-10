import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Mobile / desktop client with bounded TCP connect timeout and pooled
/// Keep-Alive sockets so bursts of requests don't trigger server throttling
/// or stall for ~2 minutes on OS socket timeouts.
http.Client createPlatformHttpClient() {
  final ioClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12)
    ..idleTimeout = const Duration(seconds: 30)
    ..maxConnectionsPerHost = 6;
  return IOClient(ioClient);
}
