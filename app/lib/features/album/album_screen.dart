import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'album_pdf.dart';

const _paper = Color(0xFFFAF6EF);

class AlbumScreen extends ConsumerStatefulWidget {
  const AlbumScreen({super.key, required this.albumId});
  final String albumId;

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen> {
  bool _exporting = false;

  Future<void> _export(Json album) async {
    setState(() => _exporting = true);
    try {
      await exportAlbumPdf(ref.read(apiProvider), album);
    } catch (e) {
      if (mounted) toast(context, 'PDF export failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(albumProvider(widget.albumId));
    return Scaffold(
      backgroundColor: _paper,
      body: AsyncBody(
        value: data,
        onRetry: () => ref.invalidate(albumProvider(widget.albumId)),
        data: (res) {
          final album = res['album'] == null ? null : Json.from(res['album'] as Map);
          if (album == null) {
            return EmptyState(icon: Icons.hourglass_top, title: 'Album not ready', message: '${res['stage']}');
          }
          final chapters = ((album['chapters'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
          final cover = album['cover'] as Map?;
          return CustomScrollView(slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: MediaQuery.sizeOf(context).height * 0.62,
              backgroundColor: SafarColors.ink,
              foregroundColor: Colors.white,
              actions: [
                IconButton(
                  tooltip: 'Share as PDF',
                  onPressed: _exporting ? null : () => _export(album),
                  icon: _exporting
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.picture_as_pdf_outlined),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(fit: StackFit.expand, children: [
                  if (cover != null) NetImage('${cover['url']}'),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.45, 1.0],
                        colors: [Colors.black38, Colors.transparent, Colors.black87],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: 32,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${album['destination'] ?? ''}'.toUpperCase(),
                          style: const TextStyle(color: Colors.white70, letterSpacing: 3, fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Text('${album['title']}', style: displayFont(size: 38, color: Colors.white)),
                      const SizedBox(height: 8),
                      Text('${album['subtitle']}', style: const TextStyle(color: Colors.white70, fontSize: 15)),
                    ]),
                  ),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 32, 28, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${album['intro']}',
                      style: displayFont(size: 19, weight: FontWeight.w400).copyWith(height: 1.6, fontStyle: FontStyle.italic)),
                  const SizedBox(height: 18),
                  _Stats(stats: Json.from((album['stats'] as Map?) ?? const {}), ai: Json.from((album['ai'] as Map?) ?? const {})),
                ]),
              ),
            ),
            for (var i = 0; i < chapters.length; i++) SliverToBoxAdapter(child: _Chapter(index: i + 1, chapter: chapters[i])),
            SliverToBoxAdapter(child: _JourneyMap(chapters: chapters)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 60),
                child: Column(children: [
                  const Icon(Icons.favorite, color: SafarColors.coral),
                  const SizedBox(height: 8),
                  Text((album['members'] as List? ?? const []).join(' · '),
                      textAlign: TextAlign.center, style: const TextStyle(color: SafarColors.muted)),
                  const SizedBox(height: 4),
                  Text('${album['dates'] ?? ''}', style: const TextStyle(color: SafarColors.muted, fontSize: 12)),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _exporting ? null : () => _export(album),
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(_exporting ? 'Building PDF…' : 'Share album as PDF'),
                  ),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.stats, required this.ai});
  final Json stats;
  final Json ai;

  @override
  Widget build(BuildContext context) {
    final removed = (stats['dropped_blurry'] as int? ?? 0) + (stats['dropped_duplicates'] as int? ?? 0);
    return Wrap(spacing: 6, runSpacing: 6, children: [
      Pill('${stats['selected']} of ${stats['uploaded']} photos', icon: Icons.photo_library_outlined),
      if (removed > 0)
        Pill('${stats['dropped_duplicates']} duplicates · ${stats['dropped_blurry']} blurry removed',
            icon: Icons.cleaning_services_outlined, color: SafarColors.coral),
      Pill('${stats['contributors']} photographer(s)', icon: Icons.group_outlined, color: Colors.indigo),
      Pill('Words: ${(ai['writing'] as List? ?? const ['templates']).join(', ')}', icon: Icons.auto_awesome, color: Colors.purple),
    ]);
  }
}

class _Chapter extends StatelessWidget {
  const _Chapter({required this.index, required this.chapter});
  final int index;
  final Json chapter;

  @override
  Widget build(BuildContext context) {
    final photos = ((chapter['photos'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final date = parseDate(chapter['date']);
    final rows = <Widget>[];
    var i = 0;
    while (i < photos.length) {
      final layout = photos[i]['layout'];
      if (layout == 'half' && i + 1 < photos.length) {
        rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _AlbumPhoto(photo: photos[i], aspect: 0.8)),
          const SizedBox(width: 10),
          Expanded(child: _AlbumPhoto(photo: photos[i + 1], aspect: 0.8)),
        ]));
        i += 2;
      } else if (layout == 'third' && i + 2 < photos.length) {
        rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < 3; k++) ...[
            if (k > 0) const SizedBox(width: 8),
            Expanded(child: _AlbumPhoto(photo: photos[i + k], aspect: 1, small: true)),
          ],
        ]));
        i += 3;
      } else {
        rows.add(_AlbumPhoto(photo: photos[i], aspect: layout == 'hero' ? 4 / 3 : 16 / 9));
        i += 1;
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('CHAPTER $index', style: const TextStyle(letterSpacing: 3, fontSize: 12, color: SafarColors.coral, fontWeight: FontWeight.w700)),
          const SizedBox(width: 10),
          const Expanded(child: Divider(color: SafarColors.line)),
        ]),
        const SizedBox(height: 10),
        Text('${chapter['title']}', style: displayFont(size: 30)),
        const SizedBox(height: 6),
        Text(
          [
            if ('${chapter['place'] ?? ''}'.isNotEmpty) '${chapter['place']}',
            if (date != null) DateFormat('EEEE, d MMMM').format(date),
            if ('${chapter['time_range'] ?? ''}'.isNotEmpty) '${chapter['time_range']}',
          ].join('  ·  '),
          style: const TextStyle(color: SafarColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        Text('${chapter['story']}', style: const TextStyle(fontSize: 16, height: 1.6)),
        const SizedBox(height: 18),
        for (final r in rows) ...[r, const SizedBox(height: 16)],
      ]),
    );
  }
}

class _AlbumPhoto extends StatelessWidget {
  const _AlbumPhoto({required this.photo, required this.aspect, this.small = false});
  final Json photo;
  final double aspect;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => showDialog(
        context: context,
        builder: (c) => GestureDetector(
          onTap: () => Navigator.pop(c),
          child: Container(
            color: Colors.black,
            alignment: Alignment.center,
            child: InteractiveViewer(child: NetImage('${photo['url']}', fit: BoxFit.contain)),
          ),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(small ? 8 : 12),
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: AspectRatio(
            aspectRatio: aspect,
            child: NetImage('${photo['url']}', borderRadius: BorderRadius.circular(small ? 8 : 12)),
          ),
        ),
        if ('${photo['caption'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('${photo['caption']}',
              maxLines: small ? 3 : 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: small ? 11 : 13, color: SafarColors.muted, fontStyle: FontStyle.italic, height: 1.35)),
        ],
      ]),
    );
  }
}

class _JourneyMap extends StatelessWidget {
  const _JourneyMap({required this.chapters});
  final List<Json> chapters;

  @override
  Widget build(BuildContext context) {
    final points = <LatLng>[];
    final markers = <Marker>[];
    for (var i = 0; i < chapters.length; i++) {
      final lat = (chapters[i]['lat'] as num?)?.toDouble();
      final lon = (chapters[i]['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final p = LatLng(lat, lon);
      points.add(p);
      markers.add(Marker(
        point: p,
        width: 28,
        height: 28,
        child: Container(
          decoration: BoxDecoration(color: SafarColors.coral, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          alignment: Alignment.center,
          child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
        ),
      ));
    }
    final distinct = points.map((p) => '${p.latitude.toStringAsFixed(3)},${p.longitude.toStringAsFixed(3)}').toSet();
    if (points.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 36, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('The journey', style: displayFont(size: 26)),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 260,
            child: FlutterMap(
              options: distinct.length < 2
                  ? MapOptions(initialCenter: points.first, initialZoom: 12)
                  : MapOptions(
                      initialCameraFit: CameraFit.bounds(bounds: LatLngBounds.fromPoints(points), padding: const EdgeInsets.all(36)),
                    ),
              children: [
                TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'app.safar.safar'),
                PolylineLayer(polylines: [Polyline(points: points, color: SafarColors.coral, strokeWidth: 3)]),
                MarkerLayer(markers: markers),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
