import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart';
import '../../core/widgets.dart';

const nearbyKinds = <String, (String, IconData)>{
  'food': ('Food', Icons.restaurant_outlined),
  'cafe': ('Cafés', Icons.local_cafe_outlined),
  'atm': ('ATMs', Icons.local_atm_outlined),
  'pharmacy': ('Pharmacy', Icons.local_pharmacy_outlined),
  'hospital': ('Hospital', Icons.local_hospital_outlined),
  'police': ('Police', Icons.local_police_outlined),
  'fuel': ('Fuel', Icons.local_gas_station_outlined),
  'parking': ('Parking', Icons.local_parking),
  'charging': ('EV charging', Icons.ev_station),
  'shopping': ('Markets', Icons.storefront),
  'stay': ('Stays', Icons.hotel),
  'sights': ('Local sights', Icons.landscape),
  'toilets': ('Toilets', Icons.wc_outlined),
};

/// Essentials around you (or around the trip) from OpenStreetMap.
class NearbyScreen extends ConsumerStatefulWidget {
  const NearbyScreen({super.key, this.tripId});
  final String? tripId;

  @override
  ConsumerState<NearbyScreen> createState() => _NearbyScreenState();
}

class _NearbyScreenState extends ConsumerState<NearbyScreen> {
  String _kind = 'food';
  LatLng? _centre;
  String _centreLabel = '';
  List<Json>? _places;
  String? _error;
  bool _loading = true;
  final _map = MapController();

  @override
  void initState() {
    super.initState();
    _locate();
  }

  bool _adding = false;
  Future<void> _insert(Json place) async {
    if (_adding) return;
    setState(() => _adding = true);
    try {
      final api = ref.read(apiProvider);
      final id = widget.tripId!;
      final d = await api.get('/trips/$id/live');
      if (!mounted) return;
      final day = d['day']['day'];
      final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        title: Text("Add ${place['name']} to day $day for the group?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add stop'))
        ],
      ));
      if (ok != true || !mounted) return;
      await api.post('/trips/$id/stops/$day/insert', data: {
        'after_index': d['current_index'] ?? ((d['next_index'] ?? d['stops'].length) - 1),
        'name': place['name'], 'lat': place['lat'], 'lon': place['lon'],
        'group': ['food','cafe'].contains(place['kind']) ? 'food' : 'worth',
      });
      if (mounted) {
        ref.invalidate(tripProvider(id));
        toast(context,'Added to day $day');
      }
    } catch(e) {
      if (mounted) toast(context,e.toString(),error:true);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _locate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final pos = await currentPosition();
    if (pos != null) {
      _centre = LatLng(pos.latitude, pos.longitude);
      _centreLabel = 'Around you';
    } else if (widget.tripId != null) {
      final trip = await ref.read(tripProvider(widget.tripId!).future).catchError((_) => <String, dynamic>{});
      if (trip['lat'] != null) {
        _centre = LatLng((trip['lat'] as num).toDouble(), (trip['lon'] as num).toDouble());
        _centreLabel = 'Around ${trip['destination']}';
      }
    }
    if (_centre == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Turn on location to see what\'s nearby.';
        });
      }
      return;
    }
    await _search();
  }

  Future<void> _search() async {
    final c = _centre;
    if (c == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ref.read(apiProvider).get('/nearby', query: {'lat': c.latitude, 'lon': c.longitude, 'kind': _kind}) as List;
      if (!mounted) return;
      setState(() {
        _places = rows.map((e) => Json.from(e as Map)).toList();
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  String _distance(num m) => m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final canInsert=widget.tripId != null && ref.watch(tripProvider(widget.tripId!)).valueOrNull?['my_role']=='owner';
    final places = _places ?? const <Json>[];
    return Scaffold(
      appBar: AppBar(
        leading: SafarBackButton(fallback: widget.tripId != null ? '/trip/${widget.tripId}' : '/home'),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Nearby'),
          if (_centreLabel.isNotEmpty) Text(_centreLabel, style: context.texts.bodySmall),
        ]),
        actions: [
          IconButton(tooltip: 'Use my location', onPressed: _locate, icon: const Icon(Icons.my_location)),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            children: [
              for (final e in nearbyKinds.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: Icon(e.value.$2, size: 16),
                    label: Text(e.value.$1),
                    selected: _kind == e.key,
                    onSelected: (_) {
                      setState(() => _kind = e.key);
                      _search();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (_centre != null)
          SizedBox(
            height: 200,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: FlutterMap(
                  mapController: _map,
                  options: MapOptions(initialCenter: _centre!, initialZoom: 14.5),
                  children: [
                    TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.safar'),
                    MarkerLayer(markers: [
                      Marker(
                        point: _centre!,
                        width: 22,
                        height: 22,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.blue,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 3),
                          ),
                        ),
                      ),
                      for (final p in places.take(30))
                        Marker(
                          point: LatLng((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()),
                          width: 30,
                          height: 30,
                          child: Icon(Icons.location_on, color: palette.ember, size: 30),
                        ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const SkeletonList(count: 4)
              : _error != null
                  ? SafarErrorView(message: _error!, onRetry: _centre == null ? _locate : _search)
                  : places.isEmpty
                      ? SafarEmpty(
                          icon: nearbyKinds[_kind]!.$2,
                          title: 'Nothing found close by',
                          message: 'No ${nearbyKinds[_kind]!.$1.toLowerCase()} on OpenStreetMap within 1.5 km.',
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                          itemCount: places.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final p = places[i];
                            final sub = [p['address'], p['opening_hours']].where((v) => '${v ?? ''}'.isNotEmpty).join(' · ');
                            return SafarCard(
                              onTap: () {
                                _map.move(LatLng((p['lat'] as num).toDouble(), (p['lon'] as num).toDouble()), 16);
                              },
                              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                              radius: 16,
                              child: Row(children: [
                                IconBox(nearbyKinds[_kind]!.$2, size: 36),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text('${p['name']}', style: context.texts.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    Text(
                                      sub.isEmpty ? _distance(p['distance_m'] as num) : '${_distance(p['distance_m'] as num)} · $sub',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.texts.bodySmall,
                                    ),
                                  ]),
                                ),
                                if (canInsert)
                                  IconButton(tooltip: 'Add to trip', onPressed: _adding ? null : () => _insert(p), icon: const Icon(Icons.add_location_alt_outlined)),
                                if ('${p['phone'] ?? ''}'.isNotEmpty)
                                  IconButton(onPressed: () => openExternal('tel:${p['phone']}'), icon: const Icon(Icons.call_outlined, size: 20)),
                                IconButton(
                                  tooltip: 'Directions',
                                  onPressed: () => openExternal('${p['maps_url']}'),
                                  icon: Icon(Icons.directions_outlined, color: palette.ember),
                                ),
                              ]),
                            );
                          },
                        ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('Data © OpenStreetMap contributors', style: context.texts.labelSmall),
        ),
      ]),
    );
  }
}
