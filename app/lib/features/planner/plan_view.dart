import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/data.dart';
import '../../core/widgets.dart';

IconData iconForType(String type) => switch (type) {
      'food' => Icons.restaurant,
      'stay' => Icons.hotel,
      'transport' => Icons.directions_car,
      'nature' => Icons.park,
      'shopping' => Icons.shopping_bag,
      'activity' => Icons.local_activity,
      _ => Icons.photo_camera,
    };

void _openUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// Read-only view of an AI plan: overview, one screen per day, and a map.
class PlanView extends StatefulWidget {
  const PlanView({super.key, required this.plan, this.bottomPadding = 100, this.dayHeader});

  final Json plan;
  final double bottomPadding;

  /// Optional extra widget under each day's title (weather, rain plan…).
  final Widget Function(Json day)? dayHeader;

  @override
  State<PlanView> createState() => _PlanViewState();
}

class _PlanViewState extends State<PlanView> {
  int _tab = 0; // 0 = overview, 1..n = day, n+1 = map

  @override
  Widget build(BuildContext context) {
    final days = ((widget.plan['days'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final mapIndex = days.length + 1;
    if (_tab > mapIndex) _tab = 0;
    final Widget body;
    if (_tab == 0) {
      body = _Overview(plan: widget.plan, onDay: (d) => setState(() => _tab = d));
    } else if (_tab == mapIndex) {
      body = PlanMap(days: days);
    } else {
      body = _DayTimeline(day: days[_tab - 1], currency: '${widget.plan['currency'] ?? 'INR'}', header: widget.dayHeader);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SafarSegmentedBar<int>(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
        selected: _tab,
        onSelected: (i) => setState(() => _tab = i),
        items: [
          const SafarTabItem(value: 0, label: 'Overview', icon: Icons.dashboard_outlined),
          for (var i = 0; i < days.length; i++) SafarTabItem(value: i + 1, label: 'Day ${days[i]['day']}'),
          SafarTabItem(value: mapIndex, label: 'Map', icon: Icons.map_outlined),
        ],
      ),
      Expanded(
        child: _tab == mapIndex
            ? body
            : GestureDetector(onHorizontalDragEnd:(details){
               final velocity=details.primaryVelocity??0;
               if(velocity.abs()>300)setState(()=>_tab=(_tab+(velocity<0?1:-1)).clamp(0,mapIndex).toInt());
              },child: SingleChildScrollView(
                key: PageStorageKey(_tab),
                padding: EdgeInsets.fromLTRB(18, 4, 18, widget.bottomPadding),
                child: body,
              )),
      ),
    ]);
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.plan, required this.onDay});
  final Json plan;
  final ValueChanged<int> onDay;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final currency = '${plan['currency'] ?? 'INR'}';
    final budget = Json.from((plan['budget_breakdown'] as Map?) ?? const {});
    final stays = ((plan['stays'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final days = ((plan['days'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final meta = Json.from((plan['_meta'] as Map?) ?? const {});
    List<String> strings(String key) => ((plan[key] as List?) ?? const []).map((e) => '$e').toList();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      HeroPanel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Eyebrow('${plan['destination'] ?? plan['region'] ?? 'Your trip'}', color: palette.ember),
          const SizedBox(height: 8),
          Text('${plan['title'] ?? ''}', style: context.texts.headlineLarge),
          const SizedBox(height: 8),
          Text('${plan['summary'] ?? ''}', style: context.texts.bodySmall?.copyWith(height: 1.5)),
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [
            StatusChip('${days.length} days', icon: Icons.calendar_month_outlined),
            StatusChip('${plan['travellers'] ?? 1} travellers', icon: Icons.group_outlined),
            if (budget['total'] != null)
              StatusChip('≈ ${money(budget['total'] as num, currency)}', tone: ChipTone.ember, icon: Icons.payments_outlined),
          ]),
        ]),
      ),
      const SizedBox(height: 22),
      const SectionHeader(eyebrow: 'Schedule', title: 'Day by day'),
      for (final d in days)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SafarCard(
            onTap: () => onDay(days.indexOf(d) + 1),
            padding: const EdgeInsets.all(14),
            radius: 18,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _DayBadge(day: d['day'] as int? ?? 1),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['title']}', style: context.texts.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    ((d['items'] as List?) ?? const [])
                        .where((i) => (i as Map)['type'] != 'transport')
                        .map((i) => (i as Map)['name'])
                        .take(4)
                        .join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.texts.bodySmall,
                  ),
                ]),
              ),
              if ('${d['image'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(width: 10),
                CreditedImage(url: '${d['image']}', height: 58, width: 58, radius: 12, label: '${d['base'] ?? ''}'),
              ] else
                Icon(Icons.chevron_right, size: 18, color: palette.faint),
            ]),
          ),
        ),
      if (stays.isNotEmpty) ...[
        const SizedBox(height: 12),
        const SectionHeader(eyebrow: 'Stays', title: 'Where to stay'),
        for (final s in stays)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SafarCard(
              onTap: () => _openUrl(
                  'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent('${s['name']}, ${s['area']}')}'),
              padding: const EdgeInsets.all(14),
              radius: 18,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const IconBox(Icons.hotel_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${s['name']}', style: context.texts.titleSmall),
                    Text('${s['area']} · ${s['nights']} night(s) · ${s['category']}', style: context.texts.bodySmall),
                    if ('${s['why'] ?? ''}'.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('${s['why']}', style: context.texts.bodySmall?.copyWith(color: palette.ink)),
                    ],
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(s['price_per_night'] as num?, currency), style: context.texts.titleSmall),
                  Text('/night', style: context.texts.labelSmall),
                ]),
              ]),
            ),
          ),
      ],
      if (budget.isNotEmpty) ...[
        const SizedBox(height: 12),
        const SectionHeader(eyebrow: 'Money', title: 'Budget estimate'),
        SafarCard(
          child: Column(children: [
            for (final key in ['stay', 'food', 'transport', 'activities'])
              if (budget[key] != null)
                _BudgetRow(label: key, value: budget[key] as num, total: (budget['total'] as num?) ?? 1, currency: currency),
            const Divider(height: 22),
            Row(children: [
              Expanded(child: Text('Total (whole group)', style: context.texts.titleSmall)),
              Text(money(budget['total'] as num?, currency), style: context.texts.titleLarge),
            ]),
          ]),
        ),
      ],
      if ('${plan['getting_there'] ?? ''}'.isNotEmpty) ...[
        const SizedBox(height: 22),
        const SectionHeader(eyebrow: 'Transport', title: 'Getting there & around'),
        Text('${plan['getting_there']}', style: context.texts.bodyMedium?.copyWith(height: 1.5)),
        for (final t in strings('transport_tips')) _Bullet(t),
      ],
      if (strings('packing_tips').isNotEmpty) ...[
        const SizedBox(height: 22),
        const SectionHeader(eyebrow: 'Checklist', title: 'Pack this'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final p in strings('packing_tips')) StatusChip(p)]),
      ],
      if ('${plan['best_time_note'] ?? ''}'.isNotEmpty) ...[
        const SizedBox(height: 22),
        const SectionHeader(eyebrow: 'Season', title: 'Best time to go'),
        Text('${plan['best_time_note']}', style: context.texts.bodyMedium?.copyWith(height: 1.5)),
      ],
      const SizedBox(height: 22),
      InfoBanner(
        text: '${meta['disclaimer'] ?? 'AI-suggested plan. Verify before booking.'}'
            '${meta['provider'] != null ? '  ·  by ${meta['provider']}' : ''}',
        icon: Icons.info_outline,
      ),
    ]);
  }
}

class _DayBadge extends StatelessWidget {
  const _DayBadge({required this.day});
  final int day;

  @override
  Widget build(BuildContext context) {
    final color = context.safar.day(day);
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
      alignment: Alignment.center,
      child: Text('$day', style: TextStyle(fontFamily: kSerif, fontWeight: FontWeight.w700, fontSize: 16, color: color)),
    );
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
          SizedBox(width: 86, child: Text(titleCase(label), style: context.texts.bodySmall)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : (value / total).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: context.safar.raised,
                color: context.safar.jade,
              ),
            ),
          ),
          SizedBox(width: 90, child: Text(money(value, currency), textAlign: TextAlign.right, style: context.texts.labelMedium)),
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
          Text('•  ', style: TextStyle(color: context.safar.ember, fontWeight: FontWeight.w700)),
          Expanded(child: Text(text, style: context.texts.bodyMedium?.copyWith(height: 1.45))),
        ]),
      );
}

class _DayTimeline extends StatelessWidget {
  const _DayTimeline({required this.day, required this.currency, this.header});
  final Json day;
  final String currency;
  final Widget Function(Json day)? header;

  @override
  Widget build(BuildContext context) {
    final items = ((day['items'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final color = context.safar.day(day['day'] as int? ?? 1);
    final date = parseDate(day['date']);
    final dayImage = '${day['image'] ?? ''}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (dayImage.isNotEmpty) ...[
        CreditedImage(
          url: dayImage,
          credit: '${day['image_credit'] ?? ''}',
          height: 170,
          label: '${day['base'] ?? day['title']}',
          onTap: () => showPhotoViewer(context,
              url: dayImage, title: 'Day ${day['day']} · ${day['base'] ?? day['title']}', credit: '${day['image_credit'] ?? ''}'),
        ),
        const SizedBox(height: 14),
      ],
      Eyebrow('Day ${day['day']}${date != null ? ' · ${dateRange(day['date'], null)}' : ''}', color: color),
      const SizedBox(height: 6),
      Text('${day['title']}', style: context.texts.displaySmall),
      if ('${day['base'] ?? ''}'.isNotEmpty) ...[
        const SizedBox(height: 6),
        StatusChip('Night in ${day['base']}', icon: Icons.nights_stay_outlined),
      ],
      if (header != null) ...[const SizedBox(height: 10), header!(day)],
      const SizedBox(height: 18),
      for (var i = 0; i < items.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 48, child: Text('${items[i]['time']}', style: context.texts.labelMedium)),
            Column(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(iconForType('${items[i]['type']}'), size: 16, color: color),
              ),
              if (i < items.length - 1) Expanded(child: Container(width: 1.5, color: color.withValues(alpha: 0.25))),
            ]),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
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
    final maps = '${item['maps_url'] ?? ''}';
    final image = '${item['image'] ?? ''}';
    return SafarCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (image.isNotEmpty) ...[
          CreditedImage(
            url: image,
            credit: '${item['image_credit'] ?? ''}',
            height: 140,
            radius: 12,
            label: '${item['name']}',
            onTap: () => showPhotoViewer(context,
                url: image, title: '${item['image_title'] ?? item['name']}', credit: '${item['image_credit'] ?? ''}'),
          ),
          const SizedBox(height: 10),
        ],
        Text('${item['name']}', style: context.texts.titleSmall),
        Text('${item['area']}', style: context.texts.bodySmall),
        const SizedBox(height: 6),
        Text('${item['description']}', style: context.texts.bodyMedium?.copyWith(height: 1.45)),
        if ('${item['tip'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          InfoBanner(text: '${item['tip']}', icon: Icons.lightbulb_outline, tone: ChipTone.ember),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (minutes > 0)
            StatusChip(
              minutes >= 60 ? '${(minutes / 60).toStringAsFixed(minutes % 60 == 0 ? 0 : 1)} h' : '$minutes min',
              icon: Icons.schedule,
            ),
          StatusChip(cost == 0 ? 'Free' : money(cost, currency), tone: ChipTone.ember, icon: Icons.payments_outlined),
          if (maps.isNotEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(99),
              onTap: () => _openUrl(maps),
              child: StatusChip('Open in Maps', tone: ChipTone.jade, icon: Icons.near_me_outlined),
            ),
        ]),
      ]),
    );
  }
}

/// OpenStreetMap with a numbered pin per plan item, coloured by day.
class PlanMap extends StatelessWidget {
  const PlanMap({super.key, required this.days, this.road});
  final List<LatLng>? road;
  final List<Json> days;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final markers = <Marker>[];
    final lines = <Polyline>[];
    final points = <LatLng>[...?road];
    for (final day in days) {
      final color = palette.day(day['day'] as int? ?? 1);
      final dayPoints = <LatLng>[];
      var n = 0;
      for (final item in ((day['items'] as List?) ?? const []).map((e) => Json.from(e as Map))) {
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
        lines.add(Polyline(points: road??dayPoints, color: color.withValues(alpha: 0.7), strokeWidth: 3));
      }
    }
    if (points.isEmpty) {
      return const SafarEmpty(
        icon: Icons.map_outlined,
        title: 'No map pins yet',
        message: 'Locations appear once the plan has coordinates.',
      );
    }
    final distinct = points.map((p) => '${p.latitude.toStringAsFixed(4)},${p.longitude.toStringAsFixed(4)}').toSet();
    final camera = distinct.length < 2
        ? MapOptions(initialCenter: points.first, initialZoom: 12)
        : MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(points),
              padding: const EdgeInsets.all(40),
              maxZoom: 16,
            ),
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
        left: 14,
        top: 6,
        child: SafarCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          radius: 16,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final d in days)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(color: palette.day(d['day'] as int? ?? 1), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Text('Day ${d['day']}', style: context.texts.labelMedium),
                ]),
              ),
          ]),
        ),
      ),
    ]);
  }
}
