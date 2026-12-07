import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

/// Lightweight, non-blocking client crash & unhandled-exception reporter.
class CrashReporter {
  static const String _baseUrl = 'https://arefazad.ir/mini-racer/api.php';
  static const String _appVersion = '1.0.0+1';
  static const int _maxReportsPerSession = 8;

  static final Set<String> _sentSignatures = <String>{};
  static int _sentCount = 0;
  static bool _installed = false;

  /// Installs global Flutter and platform error hooks.
  static void install() {
    if (_installed) return;
    _installed = true;

    final prevFlutterError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      if (kDebugMode) {
        if (prevFlutterError != null) {
          prevFlutterError(details);
        } else {
          FlutterError.presentError(details);
        }
      }
      report(
        details.exception,
        details.stack ?? StackTrace.current,
        context: details.context?.toDescription(),
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      if (kDebugMode) {
        debugPrint('Uncaught platform error: $error\n$stack');
      }
      report(error, stack, context: 'PlatformDispatcher.onError');
      return true;
    };
  }

  /// Sends a deduplicated crash payload to the backend without throwing.
  static void report(Object error, StackTrace stack, {String? context}) {
    if (_sentCount >= _maxReportsPerSession) return;
    final errText = error.toString();
    final stackLines = stack.toString().split('\n').take(14).join('\n');
    final sig = '${errText.hashCode}:${stackLines.split('\n').take(2).join('|')}';
    if (!_sentSignatures.add(sig)) return;
    _sentCount++;

    unawaited(_sendAsync(errText, stackLines, context));
  }

  static Future<void> _sendAsync(String errorText, String stackText, String? context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final player = prefs.getString('mr_name') ?? '';
      final deviceHash = await ApiService.getDeviceHash();
      await http
          .post(
            Uri.parse('$_baseUrl?action=report_error'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'app_version': _appVersion,
              'platform': defaultTargetPlatform.name,
              'debug': kDebugMode,
              'player': player,
              'device_hash': deviceHash,
              'context': (context ?? '').trim(),
              'error': errorText.length > 500 ? errorText.substring(0, 500) : errorText,
              'stack': stackText.length > 1800 ? stackText.substring(0, 1800) : stackText,
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
}
