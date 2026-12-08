import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/api.dart';
import '../../core/data.dart';

/// Build a photo-book style PDF (cover, intro, one or more pages per chapter) with the
/// photos embedded, then open the system share sheet.
Future<void> exportAlbumPdf(Api api, Json album) async {
  final chapters = ((album['chapters'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();

  // Fonts with full Unicode (₹, –, accents). Falls back to Helvetica if offline.
  pw.Font? serif, sans, sansItalic;
  try {
    serif = await PdfGoogleFonts.playfairDisplayBold();
    sans = await PdfGoogleFonts.interRegular();
    sansItalic = await PdfGoogleFonts.interItalic();
  } catch (_) {}

  final cache = <String, pw.MemoryImage?>{};
  Future<pw.MemoryImage?> image(String? path) async {
    if (path == null || path.isEmpty) return null;
    if (cache.containsKey(path)) return cache[path];
    try {
      final res = await api.dio.get<List<int>>(api.url(path), options: Options(responseType: ResponseType.bytes));
      return cache[path] = pw.MemoryImage(Uint8List.fromList(res.data!));
    } catch (_) {
      return cache[path] = null;
    }
  }

  final doc = pw.Document(title: '${album['title']}', author: 'SAFAR');
  final theme = pw.ThemeData.withFont(base: sans, bold: serif, italic: sansItalic);
  const paper = PdfColor.fromInt(0xFFFAF6EF);
  const ink = PdfColor.fromInt(0xFF1D2A2F);
  const muted = PdfColor.fromInt(0xFF6B7A80);
  const coral = PdfColor.fromInt(0xFFFF6B4A);

  pw.TextStyle title(double size, {PdfColor color = ink}) => pw.TextStyle(font: serif, fontSize: size, color: color);

  // Cover
  final cover = await image((album['cover'] as Map?)?['url'] as String?);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    theme: theme,
    build: (_) => pw.Stack(children: [
      if (cover != null) pw.Positioned.fill(child: pw.Image(cover, fit: pw.BoxFit.cover)),
      pw.Positioned.fill(
        child: pw.Container(
          decoration: const pw.BoxDecoration(
            gradient: pw.LinearGradient(
              begin: pw.Alignment.topCenter,
              end: pw.Alignment.bottomCenter,
              colors: [PdfColor(0, 0, 0, 0), PdfColor(0, 0, 0, 0.75)],
            ),
          ),
        ),
      ),
      pw.Positioned(
        left: 48,
        right: 48,
        bottom: 64,
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text('${album['destination'] ?? ''}'.toUpperCase(),
              style: const pw.TextStyle(color: PdfColors.grey300, fontSize: 11, letterSpacing: 3)),
          pw.SizedBox(height: 10),
          pw.Text('${album['title']}', style: title(40, color: PdfColors.white)),
          pw.SizedBox(height: 10),
          pw.Text('${album['subtitle']}', style: const pw.TextStyle(color: PdfColors.grey200, fontSize: 13)),
        ]),
      ),
    ]),
  ));

  // Intro
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    theme: theme,
    margin: const pw.EdgeInsets.all(64),
    build: (_) => pw.Container(
      color: paper,
      alignment: pw.Alignment.center,
      child: pw.Column(mainAxisSize: pw.MainAxisSize.min, children: [
        pw.Text('${album['intro']}',
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(font: sansItalic, fontSize: 16, lineSpacing: 6, color: ink)),
        pw.SizedBox(height: 28),
        pw.Text((album['members'] as List? ?? const []).join('  ·  '), style: const pw.TextStyle(color: muted)),
        pw.SizedBox(height: 4),
        pw.Text('${album['dates'] ?? ''}', style: const pw.TextStyle(color: muted, fontSize: 10)),
      ]),
    ),
  ));

  // Chapters
  for (var c = 0; c < chapters.length; c++) {
    final chapter = chapters[c];
    final photos = ((chapter['photos'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final images = <pw.MemoryImage?>[];
    for (final p in photos) {
      images.add(await image(p['thumb_url'] as String? ?? p['url'] as String?));
    }

    pw.Widget photo(int i, double height) {
      final img = images[i];
      return pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.ClipRRect(
          horizontalRadius: 6,
          verticalRadius: 6,
          child: pw.SizedBox(
            height: height,
            width: double.infinity,
            child: img == null ? pw.Container(color: PdfColors.grey300) : pw.Image(img, fit: pw.BoxFit.cover),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text('${photos[i]['caption'] ?? ''}', maxLines: 2, style: pw.TextStyle(font: sansItalic, fontSize: 8.5, color: muted)),
      ]);
    }

    final blocks = <pw.Widget>[];
    var i = 0;
    while (i < photos.length) {
      final layout = photos[i]['layout'];
      if (layout == 'half' && i + 1 < photos.length) {
        blocks.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: photo(i, 210)),
          pw.SizedBox(width: 12),
          pw.Expanded(child: photo(i + 1, 210)),
        ]));
        i += 2;
      } else if (layout == 'third' && i + 2 < photos.length) {
        blocks.add(pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          for (var k = 0; k < 3; k++) ...[
            if (k > 0) pw.SizedBox(width: 10),
            pw.Expanded(child: photo(i + k, 140)),
          ],
        ]));
        i += 3;
      } else {
        blocks.add(photo(i, layout == 'hero' ? 300 : 240));
        i += 1;
      }
    }

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      margin: const pw.EdgeInsets.fromLTRB(44, 48, 44, 48),
      build: (_) => [
        pw.Text('CHAPTER ${c + 1}', style: const pw.TextStyle(color: coral, fontSize: 10, letterSpacing: 3)),
        pw.SizedBox(height: 6),
        pw.Text('${chapter['title']}', style: title(26)),
        pw.SizedBox(height: 4),
        pw.Text(
          [
            if ('${chapter['place'] ?? ''}'.isNotEmpty) '${chapter['place']}',
            '${chapter['date'] ?? ''}',
            '${chapter['time_range'] ?? ''}',
          ].where((s) => s.isNotEmpty).join('  ·  '),
          style: const pw.TextStyle(color: muted, fontSize: 10),
        ),
        pw.SizedBox(height: 12),
        pw.Text('${chapter['story']}', style: const pw.TextStyle(fontSize: 12, lineSpacing: 4, color: ink)),
        pw.SizedBox(height: 16),
        for (final b in blocks) ...[b, pw.SizedBox(height: 14)],
      ],
    ));
  }

  final bytes = await doc.save();
  final safeName = '${album['title']}'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  await Printing.sharePdf(bytes: bytes, filename: '$safeName.pdf');
}
