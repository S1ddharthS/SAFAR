import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

IconData iconForType(String type) {
  switch (type) {
    case 'food':
      return Icons.restaurant;
    case 'stay':
      return Icons.hotel;
    case 'transport':
      return Icons.directions_car;
    case 'nature':
      return Icons.park;
    case 'shopping':
      return Icons.shopping_bag;
    case 'activity':
      return Icons.local_activity;
    default:
      return Icons.photo_camera;
  }
}

/// Full read-only view of an AI plan: overview, day-by-day timeline, stays, budget and a map.
class PlanView extends StatefulWidget {
  const PlanView({super.key, required this.plan, this.header, this.bottomPadding = 100});

  final Json plan;
  final Widget? header;
  final double bottomPadding;

  @override
  State<PlanView> createState() => _PlanViewState();
}

class _PlanViewState extends State<PlanView> {
  int _tab = 0; // 0 = overview, 1..n = day, n+1 = map

  List<Json> get _days => ((widget.plan['days'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();

  @override
  Widget build(BuildContext context) {
    final days = _days;
    final tabs = ['Overview', for (final d in days) 'Day ${d['day']}', 'Map'];
    if (_tab >= tabs.length) _tab = 0;
    Widget body;
    if (_tab == 0) {
      body = _Overview(plan: widget.plan);
    } else if (_tab == tabs.length - 1) {
      body = PlanMap(days: days);
    } else {
      body = _DayTimeline(day: days[_tab - 1], currency: '${widget.plan['currency'] ?? 'INR'}');
    }
    final isMap = _tab == tabs.length - 1;
    return Column(children: [
      if (widget.header != null) widget.header!,
      SizedBox(
        height: 46,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          itemCount: tabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (context, i) => ChoiceChip(
            label: Text(tabs[i]),
            selected: i == _tab,
            onSelected: (_) => setState(() => _tab = i),
            avatar: i == tabs.length - 1 ? const Icon(Icons.map_outlined, size: 16) : null,
          ),
        ),
      ),
      Expanded(
        child: isMap
            ? body
            : SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16, 8, 16, widget.bottomPadding),
                child: body,
              ),
      ),
    ]);
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.plan});
  final Json plan;

  @override
  Widget build(BuildContext context) {
    final currency = '${plan['currency'] ?? 'INR'}';
    final budget = Json.from((plan['budget_breakdown'] as Map?) ?? const {});
    final stays = ((plan['stays'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final days = ((plan['days'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final meta = Json.from((plan['_meta'] as Map?) ?? const {});
    List<String> strings(String key) => ((plan[key] as List?) ?? const []).map((e) => '$e').toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${plan['title'] ?? ''}', style: displayFont(size: 26)),
      const SizedBox(height: 6),
      Text('${plan['summary'] ?? ''}', style: const TextStyle(color: SafarColors.muted, height: 1.45)),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        Pill('${days.length} days', icon: Icons.calendar_month_outlined),
        Pill('${plan['travellers'] ?? 1} travellers', icon: Icons.group_outlined),
        if (budget['total'] != null) Pill('≈ ${money(budget['total'] as num, currency)} total', icon: Icons.payments_outlined, color: SafarColors.coral),
        if ('${plan['region'] ?? ''}'.isNotEmpty) Pill('${plan['region']}', icon: Icons.place_outlined, color: Colors.indigo),
      ]),
      const SectionTitle('Day by day'),
      for (final d in days)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              radius: 14,
              backgroundColor: SafarColors.forDay(d['day'] as int),
              child: Text('${d['day']}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${d['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  ((d['items'] as List?) ?? const [])
                      .where((i) => (i as Map)['type'] != 'transport')
                      .map((i) => (i as Map)['name'])
                      .take(4)
                      .join(' · '),
                  style: const TextStyle(color: SafarColors.muted, fontSize: 13),
                ),
              ]),
            ),
          ]),
        ),
      if (stays.isNotEmpty) ...[
        const SectionTitle('Where to stay'),
        for (final s in stays)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.hotel, size: 20)),
              title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${s['area']} · ${s['nights']} night(s) · ${s['category']}\n${s['why']}'),
              isThreeLine: true,
              trailing: Text('${money(s['price_per_night'] as num?, currency)}\n/night',
                  textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
              onTap: () => launchUrl(
                Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${s['name']}, ${s['area']}')}'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
      ],
      if (budget.isNotEmpty) ...[
        const SectionTitle('Budget estimate'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              for (final key in ['stay', 'food', 'transport', 'activities'])
                if (budget[key] != null) _BudgetRow(label: key, value: budget[key] as num, total: (budget['total'] as num?) ?? 1, currency: currency),
              const Divider(),
              Row(children: [
                const Expanded(child: Text('Total (whole group)', style: TextStyle(fontWeight: FontWeight.w700))),
                Text(money(budget['total'] as num?, currency), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ]),
          ),
        ),
      ],
      if ('${plan['getting_there'] ?? ''}'.isNotEmpty) ...[
        const SectionTitle('Getting there & around'),
        Text('${plan['getting_there']}', style: const TextStyle(height: 1.45)),
        for (final t in strings('transport_tips')) _Bullet(t),
      ],
      if (strings('packing_tips').isNotEmpty) ...[
        const SectionTitle('Pack this'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final p in strings('packing_tips')) Chip(label: Text(p))]),
      ],
      if ('${plan['best_time_note'] ?? ''}'.isNotEmpty) ...[
        const SectionTitle('Best time to go'),
        Text('${plan['best_time_note']}', style: const TextStyle(height: 1.45)),
      ],
      const SizedBox(height: 18),
      Row(children: [
        const Icon(Icons.info_outline, size: 16, color: SafarColors.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '${meta['disclaimer'] ?? 'AI-suggested plan. Verify before booking.'}'
            '${meta['provider'] != null ? '  ·  by ${meta['provider']}' : ''}',
            style: const TextStyle(color: SafarColors.muted, fontSize: 12),
          ),
        ),
      ]),
    ]);
  }
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({required this.label, required this.value, required this.total, required this.currency});
  final String label;
  final num value;
  final num total;
  final String currency;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          SizedBox(width: 86, child: Text(label[0].toUpperCase() + label.substring(1))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : (value / total).clamp(0, 1).toDouble(),
                minHeight: 8,
                backgroundColor: SafarColors.line,
              ),
            ),
          ),
          SizedBox(width: 90, child: Text(money(value, currency), textAlign: TextAlign.right)),
        ]),
      );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('•  ', style: TextStyle(color: SafarColors.teal, fontWeight: FontWeight.w700)),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
        ]),
      );
}

class _DayTimeline extends StatelessWidget {
  const _DayTimeline({required this.day, required this.currency});
  final Json day;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final items = ((day['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final color = SafarColors.forDay(day['day'] as int);
    final date = parseDate(day['date']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Day ${day['day']}${date != null ? ' · ${dateRange(day['date'], null)}' : ''}',
          style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text('${day['title']}', style: displayFont(size: 24)),
      if ('${day['base'] ?? ''}'.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Night in ${day['base']}', style: const TextStyle(color: SafarColors.muted)),
        ),
      const SizedBox(height: 14),
      for (var i = 0; i < items.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 52,
              child: Text('${items[i]['time']}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            ),
            Column(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(iconForType('${items[i]['type']}'), size: 16, color: color),
              ),
              if (i < items.length - 1) Expanded(child: Container(width: 2, color: color.withValues(alpha: 0.2))),
            ]),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: _ItemCard(item: items[i], currency: currency),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.currency});
  final Json item;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final cost = item['est_cost'] as num? ?? 0;
    final minutes = item['duration_min'] as num? ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('${item['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      Text('${item['area']}', style: const TextStyle(color: SafarColors.muted, fontSize: 13)),
      const SizedBox(height: 4),
      Text('${item['description']}', style: const TextStyle(height: 1.4)),
      if ('${item['tip'] ?? ''}'.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: const Color(0xFFFFF4E5), borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.lightbulb_outline, size: 15, color: Color(0xFFB26A00)),
            const SizedBox(width: 6),
            Expanded(child: Text('${item['tip']}', style: const TextStyle(fontSize: 13, color: Color(0xFF7A4A00)))),
          ]),
        ),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (minutes > 0) Pill(minutes >= 60 ? '${(minutes / 60).toStringAsFixed(minutes % 60 == 0 ? 0 : 1)} h' : '$minutes min', icon: Icons.schedule),
        Pill(cost == 0 ? 'Free' : money(cost, currency), icon: Icons.payments_outlined, color: SafarColors.coral),
        if ('${item['maps_url'] ?? ''}'.isNotEmpty)
          InkWell(
            onTap: () => launchUrl(Uri.parse('${item['maps_url']}'), mode: LaunchMode.externalApplication),
            child: const Pill('Open in Maps', icon: Icons.near_me_outlined, color: Colors.indigo),
          ),
      ]),
    ]);
  }
}

/// OpenStreetMap with a numbered pin per plan item, coloured by day.
class PlanMap extends StatelessWidget {
  const PlanMap({super.key, required this.days});
  final List<Json> days;

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[];
    final lines = <Polyline>[];
    final points = <LatLng>[];
    for (final day in days) {
      final color = SafarColors.forDay(day['day'] as int);
      final dayPoints = <LatLng>[];
      final items = ((day['items'] as List?) ?? const []).map((e) => Json.from(e as Map));
      var n = 0;
      for (final item in items) {
        final lat = (item['lat'] as num?)?.toDouble();
        final lon = (item['lon'] as num?)?.toDouble();
        if (lat == null || lon == null || (lat == 0 && lon == 0) || item['type'] == 'transport') continue;
        n++;
        final p = LatLng(lat, lon);
        dayPoints.add(p);
        points.add(p);
        markers.add(Marker(
          point: p,
          width: 30,
          height: 30,
          child: Tooltip(
            message: 'Day ${day['day']}: ${item['name']}',
            child: Container(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
              ),
              alignment: Alignment.center,
              child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ),
        ));
      }
      if (dayPoints.length > 1) {
        lines.add(Polyline(points: dayPoints, color: color.withValues(alpha: 0.7), strokeWidth: 3));
      }
    }
    if (points.isEmpty) {
      return const EmptyState(icon: Icons.map_outlined, title: 'No map pins yet', message: 'Locations appear once the plan has coordinates.');
    }
    final camera = points.length == 1
        ? MapOptions(initialCenter: points.first, initialZoom: 12)
        : MapOptions(
            initialCameraFit: CameraFit.bounds(bounds: LatLngBounds.fromPoints(points), padding: const EdgeInsets.all(40)),
          );
    return Stack(children: [
      FlutterMap(
        options: camera,
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.safar.safar'),
          PolylineLayer(polylines: lines),
          MarkerLayer(markers: markers),
          const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
        ],
      ),
      Positioned(
        left: 12,
        top: 12,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final d in days)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  CircleAvatar(radius: 5, backgroundColor: SafarColors.forDay(d['day'] as int)),
                  const SizedBox(width: 6),
                  Text('Day ${d['day']}', style: const TextStyle(fontSize: 12)),
                ]),
            ]),
          ),
        ),
      ),
    ]);
  }
}
