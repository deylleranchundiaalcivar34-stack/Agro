import 'package:flutter/services.dart';

import 'admin_report_encoder.dart';

abstract final class AdminReportFiles {
  static const _channel = MethodChannel('agro/admin_report_files');

  static Future<bool> save(
    String name,
    AdminReportFormat format,
    Uint8List data,
  ) => _write('save', name, format, data);

  static Future<bool> share(
    String name,
    AdminReportFormat format,
    Uint8List data,
  ) => _write('share', name, format, data);

  static Future<bool> _write(
    String method,
    String name,
    AdminReportFormat format,
    Uint8List data,
  ) async =>
      await _channel.invokeMethod<bool>(method, {
        'name': name,
        'mimeType': format.mimeType,
        'bytes': data,
      }) ??
      false;
}
