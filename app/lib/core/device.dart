import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

/// Current position, or null if location is off, denied or slow.
Future<Position?> currentPosition({Duration timeout = const Duration(seconds: 8)}) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    return await Geolocator.getCurrentPosition().timeout(timeout);
  } catch (_) {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }
}

Future<bool> openExternal(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

String mapsLink(double lat, double lon) => 'https://maps.google.com/?q=${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';

/// wa.me needs digits only, with country code. Indian 10-digit numbers get +91.
String whatsappNumber(String phone) {
  var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 10) digits = '91$digits';
  return digits;
}

/// "Just now", "5 min", "3 h", "Yesterday", "12 Dec".
String timeAgo(dynamic iso) {
  final t = iso is String ? DateTime.tryParse(iso.endsWith('Z') || iso.contains('+') ? iso : '${iso}Z') : null;
  if (t == null) return '';
  final d = DateTime.now().difference(t.toLocal());
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min';
  if (d.inHours < 24) return '${d.inHours} h';
  if (d.inDays == 1) return 'Yesterday';
  if (d.inDays < 7) return '${d.inDays} days';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final l = t.toLocal();
  return '${l.day} ${months[l.month - 1]}';
}

/// Parse a server timestamp (naive UTC) into local time.
DateTime? serverTime(dynamic iso) {
  if (iso is! String || iso.isEmpty) return null;
  final t = DateTime.tryParse(iso.endsWith('Z') || iso.contains('+') ? iso : '${iso}Z');
  return t?.toLocal();
}
