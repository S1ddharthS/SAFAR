import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../core/api.dart';
import '../../core/data.dart';

/// Only a sustained, accurate fix counts. Ignore a drive past a stop.
class ArrivalGate {
  String? target;
  DateTime? since;
  void reset() {
    target = null;
    since = null;
  }

  bool sample(
      String key, DateTime time, double metres, double accuracy, double speed) {
    if (!metres.isFinite ||
        metres > 100 ||
        accuracy <= 0 ||
        accuracy > 40 ||
        !accuracy.isFinite ||
        speed > 4) {
      reset();
      return false;
    }
    if (target != key ||
        since == null ||
        time.difference(since!).inSeconds > 45) {
      target = key;
      since = time;
      return false;
    }
    if (time.difference(since!).inSeconds < 8) return false;
    reset();
    return true;
  }
}

class JourneyTools extends StatefulWidget {
  const JourneyTools(
      {super.key,
      required this.data,
      required this.api,
      required this.arrive,
      required this.refresh,
      required this.busy});
  final Json data;
  final Api api;
  final Future<void> Function(Json) arrive;
  final Future<void> Function() refresh;
  final bool busy;
  @override
  State<JourneyTools> createState() => _ToolsState();
}

class _ToolsState extends State<JourneyTools>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final gate = ArrivalGate();
  Timer? timer;
  String? stream;
  bool first = true,
      automatic = false,
      traffic = false,
      polling = false,
      checking = false;
  String status = '', trafficText = '', demoText = '';
  String? checked;
  int generation = 0;
  Json get d => widget.data;
  String get base => "/trips/${d['trip_id']}";
  int get day => d['day']['day'];
  int? get index => d['next_index'];
  Json? get next => index == null ? null : d['stops'][index];
  bool get eligible =>
      d['following'] != true &&
      day == d['today_day'] &&
      d['current_index'] == null &&
      next != null;
  bool get enabled => stream != null || automatic;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(JourneyTools old) {
    super.didUpdateWidget(old);
    if (d['following'] == true || day != d['today_day']) automatic = false;
    if (old.data['next_index'] != index || old.data['day']['day'] != day) {
      gate.reset();
      demoText = '';
      trafficText = '';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) checkLeg();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (enabled)
        setState(() {
          stop();
          status = 'GPS stopped in background. Turn it on again to resume.';
        });
    }
  }

  Future<void> clear(Api api, String path, String key) async {
    try {
      await api.post('$path/coordination',
          data: {'action': 'stop_pin', 'tracking': true, 'stream': key});
    } catch (_) {}
  }

  void stopShare() {
    final old = stream;
    stream = null;
    if (old != null) unawaited(clear(widget.api, base, old));
  }

  void stop() {
    generation++;
    timer?.cancel();
    gate.reset();
    automatic = false;
    stopShare();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  void toggle(bool share, bool value) {
    setState(() {
      generation++;
      gate.reset();
      timer?.cancel();
      status = '';
      if (share) {
        if (value) {
          stream = DateTime.now().microsecondsSinceEpoch.toString();
          first = true;
        } else {
          stopShare();
        }
      } else {
        automatic = value;
      }
      if (enabled)
        timer = Timer.periodic(const Duration(seconds: 12), (_) => fix());
    });
    if (enabled) fix();
  }

  Future<void> fix() async {
    if (!enabled ||
        polling ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    polling = true;
    final run = generation, api = widget.api, path = base;
    try {
      if (!await Geolocator.isLocationServiceEnabled())
        throw Exception('Enable location services first.');
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (!mounted || generation != run) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          stop();
          status =
              'Allow location access to use GPS. Manual arrival still works.';
        });
        return;
      }
      final p = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 10)));
      if (!mounted || generation != run) return;
      if (DateTime.now().difference(p.timestamp).inSeconds.abs() > 20 ||
          p.accuracy > 100 ||
          p.accuracy <= 0) {
        gate.reset();
        setState(() => status = 'Waiting for a more accurate location…');
        return;
      }
      final s = next;
      final key = stream;
      final dist = s?['lat'] is num && s?['lon'] is num
          ? Geolocator.distanceBetween(p.latitude, p.longitude,
              s!['lat'].toDouble(), s['lon'].toDouble())
          : null;
      setState(() => status = dist == null
          ? 'GPS active · No mapped next stop'
          : "${dist.round()} m to ${s!['name']} · ±${p.accuracy.round()} m");
      if (automatic &&
          eligible &&
          dist != null &&
          !widget.busy &&
          ModalRoute.of(context)?.isCurrent == true) {
        if (gate.sample("$day:$index:${s!['journey_version']}", p.timestamp,
            dist, p.accuracy, p.speed)) {
          setState(() => status = 'Arrival detected · Checking in…');
          await widget.arrive(s);
          if (!mounted || generation != run) return;
          setState(
              () => status = 'GPS active · Manual arrival remains available.');
        }
      } else {
        gate.reset();
      }
      if (key != null) {
        await api.post('$path/coordination', data: {
          'action': 'pin',
          'tracking': true,
          'stream': key,
          'start': first,
          'lat': p.latitude,
          'lon': p.longitude
        });
        if (!mounted || stream != key) {
          await clear(api, path, key);
          return;
        }
        first = false;
      }
    } catch (e) {
      if (mounted && run == generation)
        setState(() {
          gate.reset();
          if (e is ApiError && e.status == 409) {
            stopShare();
            status = e.message;
          } else {
            status = 'GPS or connection unavailable. Retrying…';
          }
        });
    } finally {
      polling = false;
      if (!enabled) timer?.cancel();
    }
  }

  void checkLeg() {
    if (!traffic ||
        d['is_owner'] != true ||
        checking ||
        day != d['today_day'] ||
        d['current_index'] != null ||
        index == null ||
        index == 0) return;
    final previous = d['stops'][index! - 1];
    final token = "$day:$index:${previous['left_at']}";
    if (previous['my_status'] != 'left' || checked == token) return;
    checked = token;
    check(false);
  }

  Future<void> check(bool demo) async {
    if (checking || index == null) return;
    final current = day;
    setState(() => checking = true);
    try {
      final result = await widget.api.post('$base/days/$day/traffic',
          data: {'demo': demo, 'index': index});
      if (!mounted || day != current) return;
      setState(() => trafficText = [
            result['message'],
            for (final c in result['changes'] ?? [])
              "${c['name']} · ${c['before']} → ${c['time']}"
          ].join('\n'));
      if (result['applied'] == true) await widget.refresh();
    } catch (e) {
      if (mounted) setState(() => trafficText = e.toString());
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = next;
    return Card(
        child: ExpansionTile(
            maintainState: true,
            leading: const Icon(Icons.gps_fixed),
            title: const Text('GPS & traffic'),
            subtitle: Text([
              if (stream != null) 'Sharing location',
              if (automatic) 'Auto arrival',
              if (traffic) 'Auto traffic',
              if (!enabled && !traffic) 'Optional · Try demo'
            ].join(' · ')),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Share live GPS'),
              subtitle: const Text(
                  'Trip members see your latest position on Dashboard. Updates about every 12 seconds while this journey is open in the foreground. Pins expire after 75 seconds.'),
              value: stream != null,
              onChanged: (v) => toggle(true, v)),
          if (d['following'] != true && day == d['today_day'])
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(d['leading'] == true
                    ? 'Auto-arrive for group'
                    : 'Auto-arrive'),
                subtitle: const Text(
                    'Two accurate fixes within 100 m while stopped or walking. Works on this screen without sharing GPS. Manual arrival stays available.'),
                value: automatic,
                onChanged: (v) => toggle(false, v)),
          if (status.isNotEmpty) Text(status),
          if (d['is_owner'] == true)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-adjust for car traffic'),
                subtitle: Text(d['traffic_available'] == true
                    ? 'Checks TomTom on departure today. Sends stop coordinates. Shifts unlocked times for everyone. Undo from Dashboard.'
                    : 'Add TOMTOM_API_KEY on the backend for real traffic. Demo works without it.'),
                value: traffic,
                onChanged: d['traffic_available'] == true
                    ? (v) {
                        setState(() => traffic = v);
                        checkLeg();
                      }
                    : null),
          if (s != null)
            Wrap(spacing: 6, children: [
              OutlinedButton(
                  onPressed: () {
                    final test = ArrivalGate(), now = DateTime.now();
                    test.sample('demo', now, 75, 10, 0);
                    final detected = test.sample('demo',
                        now.add(const Duration(seconds: 12)), 25, 10, 0);
                    setState(() => demoText = detected
                        ? "Demo · Arrival detected at ${s['name']} (75 m → 25 m). No check-in saved."
                        : 'Try again');
                  },
                  child: const Text('Demo arrival')),
              if (d['is_owner'] == true)
                OutlinedButton(
                    onPressed: checking ? null : () => check(true),
                    child: const Text('Demo delay +20 min'))
            ]),
          if (demoText.isNotEmpty) Text(demoText),
          if (checking) const LinearProgressIndicator(),
          if (trafficText.isNotEmpty) Text(trafficText)
        ]));
  }
}
