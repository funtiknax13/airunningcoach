import 'package:flutter_timezone/flutter_timezone.dart';

/// Use an IANA identifier, not DateTime.timeZoneName (which can be an abbreviation).
Future<String?> deviceTimezone() async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {
    // The profile keeps an editable timezone if a platform cannot report it.
    return null;
  }
}
