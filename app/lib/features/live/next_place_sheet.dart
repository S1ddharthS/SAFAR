import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/data.dart' show Json;
import '../../core/device.dart';
import '../../core/widgets.dart';
import 'place_polaroid.dart';

double _km(num lat1, num lon1, num lat2, num lon2) {
  const r = 6371.0;
  double rad(num d) => d * math.pi / 180;
  final a = math.pow(math.sin(rad(lat2 - lat1) / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(rad(lon2 - lon1) / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

bool _hasPos(Json s) => s['lat'] is num && s['lon'] is num && s['lat'] != 0;

/// Road distance is roughly 1.3x the straight line in towns and hills.
double? roadKm(Json from, Json to) => _hasPos(from) && _hasPos(to)
    ? _km(from['lat'] as num, from['lon'] as num, to['lat'] as num, to['lon'] as num) * 1.3
    : null;

/// Google Maps directions from the place you are leaving to the next one.
String routeUrl(Json from, Json to, String mode) {
  String point(Json s) => _hasPos(s) ? '${s['lat']},${s['lon']}' : Uri.encodeComponent('${s['name']}, ${s['area'] ?? ''}');
  return 'https://www.google.com/maps/dir/?api=1&origin=${point(from)}&destination=${point(to)}&travelmode=$mode';
}

class TravelMode {
  const TravelMode(this.key, this.emoji, this.label, this.kmh);
  final String key; // Google Maps travelmode
  final String emoji;
  final String label;
  final double kmh;
}

const kModes = [
  TravelMode('driving', '🚗', 'Drive / cab', 28),
  TravelMode('two-wheeler', '🛵', 'Bike / auto', 24),
  TravelMode('walking', '🚶', 'Walk', 4.5),
  TravelMode('transit', '🚌', 'Bus', 16),
];

String durationText(double minutes) {
  final m = minutes.round();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${m % 60 == 0 ? '' : '${m % 60} min'}'.trim();
}

/// "On to the next one": the next place, its route in Google Maps, and how to get there.
class NextPlaceSheet extends StatefulWidget {
  const NextPlaceSheet({super.key, required this.from, required this.to, required this.dayColor});
  final Json from;
  final Json to;
  final Color dayColor;

  @override
  State<NextPlaceSheet> createState() => _NextPlaceSheetState();
}

class _NextPlaceSheetState extends State<NextPlaceSheet> {
  late final double? _km = roadKm(widget.from, widget.to);
  late String _mode = _km != null && _km < 1.6 ? 'walking' : 'driving';

  List<TravelMode> get _modes => [
        for (final m in kModes)
          if (m.key != 'walking' || _km == null || _km < 3) m,
      ];

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final to = widget.to;
    final image = '${to['image'] ?? ''}';
    final mode = kModes.firstWhere((m) => m.key == _mode);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Text('👋', style: TextStyle(fontSize: 26)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('On to the next one!', style: TextStyle(fontFamily: kSerif, fontSize: 22, fontWeight: FontWeight.w700, color: palette.ink)),
            Text('Bye ${widget.from['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.bodySmall),
          ]),
        ),
      ]),
      const SizedBox(height: 16),
      Container(
        decoration: BoxDecoration(
          color: palette.raised,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: widget.dayColor.withValues(alpha: 0.5)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 130,
            width: double.infinity,
            child: image.isNotEmpty
                ? NetImage(image, label: '${to['name']}')
                : Container(
                    color: widget.dayColor.withValues(alpha: 0.15),
                    alignment: Alignment.center,
                    child: Text(emojiForType('${to['type']}'), style: const TextStyle(fontSize: 54)),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NEXT · ${to['time'] ?? ''}',
                  style: TextStyle(color: widget.dayColor, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: 1.2)),
              const SizedBox(height: 4),
              Text('${to['name']}', style: TextStyle(fontFamily: kSerif, fontSize: 19, fontWeight: FontWeight.w700, color: palette.ink)),
              Text('${to['area'] ?? ''}', style: context.texts.bodySmall),
              if (_km != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${mode.emoji}  about ${_km < 1 ? '${(_km * 1000).round()} m' : '${_km.toStringAsFixed(_km < 10 ? 1 : 0)} km'}'
                  ' · ~${durationText(_km / mode.kmh * 60)}',
                  style: context.texts.titleSmall,
                ),
              ],
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final m in _modes)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: m.key == _mode,
                onSelected: (_) => setState(() => _mode = m.key),
                label: Text('${m.emoji} ${m.label}'),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: widget.dayColor, foregroundColor: Colors.white),
          onPressed: () => openExternal(routeUrl(widget.from, to, _mode)),
          icon: const Icon(Icons.map_outlined),
          label: const Text('Open route in Google Maps', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('🚗  I\'m going'),
      ),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
    ]);
  }
}
