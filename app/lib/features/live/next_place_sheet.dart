import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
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

/// Road distance is roughly 1.3x the straight line in towns and hills (used until the real route loads).
double? roadKm(Json from, Json to) => _hasPos(from) && _hasPos(to)
    ? _km(from['lat'] as num, from['lon'] as num, to['lat'] as num, to['lon'] as num) * 1.3
    : null;

/// Google Maps directions from the place you are leaving to the next one.
String routeUrl(Json from, Json to, String mode) {
  String point(Json s) => _hasPos(s) ? '${s['lat']},${s['lon']}' : Uri.encodeComponent('${s['name']}, ${s['area'] ?? ''}');
  return 'https://www.google.com/maps/dir/?api=1&origin=${point(from)}&destination=${point(to)}&travelmode=$mode';
}

String durationText(num minutes) {
  final m = minutes.round();
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${m % 60 == 0 ? '' : '${m % 60} min'}'.trim();
}

String distanceText(num km) => km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';

/// "On to the next one": the next place, the real route, ways to get there, and good stops on the way.
class NextPlaceSheet extends ConsumerStatefulWidget {
  const NextPlaceSheet({
    super.key,
    required this.tripId,
    required this.day,
    required this.from,
    required this.to,
    required this.dayColor,
    required this.onInserted,
  });
  final String tripId;
  final int day;
  final Json from;
  final Json to;
  final Color dayColor;
  final ValueChanged<Json> onInserted;

  @override
  ConsumerState<NextPlaceSheet> createState() => _NextPlaceSheetState();
}

class _NextPlaceSheetState extends ConsumerState<NextPlaceSheet> {
  Json? _route;
  bool _loading = true;
  String? _mode;
  final Set<String> _added = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await ref.read(apiProvider).get('/trips/${widget.tripId}/route', query: {
        'day': widget.day,
        'from_index': widget.from['index'],
        'to_index': widget.to['index'],
      });
      if (!mounted) return;
      final route = Map<String, dynamic>.from(res as Map);
      final modes = (route['modes'] as List?) ?? const [];
      setState(() {
        _route = route;
        _mode = modes.isEmpty ? null : '${(modes.first as Map)['key']}';
      });
    } catch (_) {
      // No route (no coordinates or offline): the Google Maps button still works.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addStop(Json stop) async {
    try {
      final res = await ref.read(apiProvider).post('/trips/${widget.tripId}/stops/${widget.day}/insert', data: {
        'after_index': widget.from['index'],
        'name': stop['name'],
        'lat': stop['lat'],
        'lon': stop['lon'],
        'group': stop['group'],
      });
      if (!mounted) return;
      setState(() => _added.add('${stop['name']}'));
      widget.onInserted(Map<String, dynamic>.from(res as Map));
      toast(context, "➕ ${stop['name']} added. It's your next stop!");
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(child: SingleChildScrollView(child: _routeDetails(context))),
      const SizedBox(height: 14),
      OutlinedButton(onPressed: () => Navigator.pop(context, true), child: Text(widget.from['leading'] == true ? 'Go together' : "I'm going")),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
    ]);
  }

  Widget _routeDetails(BuildContext context) {
    final palette = context.safar;
    final to = widget.to;
    final route = _route;
    final modes = ((route?['modes'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final mode = modes.where((m) => m['key'] == _mode).firstOrNull;
    final stops = ((route?['on_the_way'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final rides = Json.from((route?['rides'] as Map?) ?? const {});
    final km = (route?['distance_km'] as num?) ?? roadKm(widget.from, to);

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
      const SizedBox(height: 14),
      _NextCard(to: to, color: widget.dayColor, km: km, minutes: mode?['minutes'] as num?, emoji: '${mode?['emoji'] ?? '🚗'}'),
      if (route != null && ((route['line'] as List?) ?? const []).length >= 2) ...[
        const SizedBox(height: 12),
        _RouteMap(route: route, stops: stops, color: widget.dayColor),
      ],
      const SizedBox(height: 14),
      if (_loading)
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator(minHeight: 2))
      else if (modes.isNotEmpty) ...[
        Text('How to get there', style: context.texts.titleSmall),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in modes)
              _ModeTile(mode: m, selected: m['key'] == _mode, color: widget.dayColor, onTap: () => setState(() => _mode = '${m['key']}')),
          ]),
        ),
        const SizedBox(height: 4),
        Text(
          route?['source'] == 'osrm' ? 'Times include usual traffic. Fares are approx.' : 'Rough estimate. Fares are approx.',
          style: context.texts.labelSmall?.copyWith(color: palette.faint),
        ),
      ],
      const SizedBox(height: 12),
      ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: widget.dayColor, foregroundColor: Colors.white),
          onPressed: () => openExternal('${mode?['maps_url'] ?? routeUrl(widget.from, to, 'driving')}'),
          icon: const Icon(Icons.map_outlined),
          label: const Text('Open route in Google Maps', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
        ),
      ),
      if (rides.isNotEmpty) ...[
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => openExternal('${rides['ola']}'), child: const Text('🚕  Book Ola'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: () => openExternal('${rides['uber']}'), child: const Text('🚘  Book Uber'))),
        ]),
      ],
      if (stops.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text('Good stops on the way ✨', style: context.texts.titleSmall),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final stop in stops) ...[
                _StopCard(
                  stop: stop,
                  added: _added.contains('${stop['name']}'),
                  onAdd: () => _addStop(stop),
                ),
                const SizedBox(width: 10),
              ],
            ]),
          ),
        ),
      ],
    ]);
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.to, required this.color, this.km, this.minutes, required this.emoji});
  final Json to;
  final Color color;
  final num? km;
  final num? minutes;
  final String emoji;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final image = '${to['image'] ?? ''}';
    return Container(
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        SizedBox(
          width: 104,
          height: 112,
          child: image.isNotEmpty
              ? NetImage(image, label: '${to['name']}')
              : Container(
                  color: color.withValues(alpha: 0.15),
                  alignment: Alignment.center,
                  child: Text(emojiForType('${to['type']}'), style: const TextStyle(fontSize: 42)),
                ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NEXT · ${to['time'] ?? ''}',
                  style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1.2)),
              const SizedBox(height: 3),
              Text('${to['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: kSerif, fontSize: 17, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2)),
              if (km != null) ...[
                const SizedBox(height: 6),
                Text('$emoji  ${distanceText(km!)}${minutes != null ? ' · ~${durationText(minutes!)}' : ''}',
                    style: context.texts.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.mode, required this.selected, required this.color, required this.onTap});
  final Json mode;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final cost = mode['cost'] as num? ?? 0;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          constraints: const BoxConstraints(minWidth: 92),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.16) : palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? color : palette.line, width: selected ? 1.6 : 0.8),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${mode['emoji']}', style: const TextStyle(fontSize: 20)),
            Text(durationText(mode['minutes'] as num? ?? 0), style: context.texts.labelMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(cost == 0 ? 'Free' : '≈ ₹$cost', style: context.texts.labelSmall?.copyWith(color: palette.muted)),
          ]),
        ),
      ),
    );
  }
}

class _StopCard extends StatelessWidget {
  const _StopCard({required this.stop, required this.added, required this.onAdd});
  final Json stop;
  final bool added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final tint = switch ('${stop['group']}') {
      'worth' => palette.ember,
      'food' => palette.jade,
      _ => palette.muted,
    };
    return Container(
      width: math.max(150.0, 60 + MediaQuery.textScalerOf(context).scale(12) * 7.5),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${stop['emoji']}', style: const TextStyle(fontSize: 26)),
        const SizedBox(height: 4),
        Text('${stop['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(height: 1.2)),
        Text('${stop['km_from_start']} km in', style: context.texts.labelSmall?.copyWith(color: palette.muted)),
        const SizedBox(height: 8),
        const Spacer(),
        Row(children: [
          InkWell(
            onTap: () => openExternal('${stop['maps_url']}'),
            borderRadius: BorderRadius.circular(99),
            child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.near_me_outlined, size: 18, color: tint)),
          ),
          const Spacer(),
          added
              ? Text('Added ✓', style: TextStyle(color: tint, fontWeight: FontWeight.w800, fontSize: 12))
              : InkWell(
                  onTap: onAdd,
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(99)),
                    child: const Text('+ Add', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                  ),
                ),
        ]),
      ]),
    );
  }
}

/// Small map with the road and the stops along it.
class _RouteMap extends StatelessWidget {
  const _RouteMap({required this.route, required this.stops, required this.color});
  final Json route;
  final List<Json> stops;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final line = ((route['line'] as List?) ?? const [])
        .map((p) => LatLng(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()))
        .toList();
    final distinct = line.map((p) => '${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}').toSet();
    Widget pin(String emoji, {double size = 30}) => Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: color, width: 2)),
          child: Text(emoji, style: TextStyle(fontSize: size * 0.5)),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 150,
        child: IgnorePointer(
          child: FlutterMap(
            options: distinct.length < 2
                ? MapOptions(initialCenter: line.first, initialZoom: 15)
                : MapOptions(
                    initialCameraFit: CameraFit.bounds(
                      bounds: LatLngBounds.fromPoints(line),
                      padding: const EdgeInsets.all(28),
                      maxZoom: 16,
                    ),
                  ),
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.safar.safar'),
              PolylineLayer(polylines: [
                Polyline(points: line, strokeWidth: 5, color: color, borderStrokeWidth: 2, borderColor: Colors.white),
              ]),
              MarkerLayer(markers: [
                for (final s in stops)
                  Marker(
                    point: LatLng((s['lat'] as num).toDouble(), (s['lon'] as num).toDouble()),
                    width: 24,
                    height: 24,
                    child: pin('${s['emoji']}', size: 24),
                  ),
                Marker(point: line.first, width: 30, height: 30, child: pin('👋')),
                Marker(point: line.last, width: 30, height: 30, child: pin('📍')),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// The same "next place" view as a full screen, so a link or reminder can open it directly.
class NextPlaceScreen extends ConsumerStatefulWidget {
  const NextPlaceScreen({super.key, required this.tripId, required this.day, required this.from, required this.to});
  final String tripId;
  final int day;
  final int from;
  final int to;

  @override
  ConsumerState<NextPlaceScreen> createState() => _NextPlaceScreenState();
}

class _NextPlaceScreenState extends ConsumerState<NextPlaceScreen> {
  Json? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    ref.read(apiProvider).get('/trips/${widget.tripId}/live', query: {'day': widget.day}).then((res) {
      if (mounted) setState(() => _data = Map<String, dynamic>.from(res as Map));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = '$e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final stops = ((_data?['stops'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final ok = widget.from >= 0 && widget.from < stops.length && widget.to >= 0 && widget.to < stops.length;
    return Scaffold(
      appBar: AppBar(leading: const SafarBackButton(), title: const Text('Next place')),
      body: _data == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : !ok
              ? const SafarEmpty(title: 'That place is not in the plan anymore')
              : Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
                  child: NextPlaceSheet(
                    tripId: widget.tripId,
                    day: widget.day,
                    from: stops[widget.from],
                    to: stops[widget.to],
                    dayColor: context.safar.day(widget.day),
                    onInserted: (_) {},
                  ),
                ),
    );
  }
}
