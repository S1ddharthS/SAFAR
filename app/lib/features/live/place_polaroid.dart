import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/data.dart' show Json;
import '../../core/device.dart';
import '../../core/widgets.dart';

/// Emoji for a plan item type, shown when a place has no photo.
String emojiForType(String type) => switch (type) {
      'food' => '🍛',
      'stay' => '🛏️',
      'transport' => '🚗',
      'nature' => '🌿',
      'shopping' => '🛍️',
      'activity' => '🎟️',
      _ => '🏛️',
    };

String clock(dynamic iso) {
  final t = serverTime(iso);
  if (t == null) return '';
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

/// How a place card looks right now.
enum StopLook { upcoming, next, onWay, here, visited, skipped }

StopLook lookFor(Json stop, {required bool isNext}) => switch ('${stop['status'] ?? ''}') {
      'reached' => StopLook.here,
      'left' => StopLook.visited,
      'skipped' => StopLook.skipped,
      'on_way' => StopLook.onWay,
      _ => isNext ? StopLook.next : StopLook.upcoming,
    };

/// The callbacks a card can fire. The journey screen does the API calls.
class StopActions {
  const StopActions({
    required this.onGo,
    required this.onReach,
    required this.onLeave,
    required this.onSkip,
    required this.onUndo,
    required this.onPhotos,
    required this.onExpense,
    required this.onChecklist,
    required this.onTip,
    required this.onRate,
    required this.onNote,
  });
  final VoidCallback onGo, onReach, onLeave, onSkip, onUndo, onPhotos, onExpense, onChecklist, onTip, onRate, onNote;
}

/// A place on the journey trail, drawn as a slightly tilted polaroid.
class PlacePolaroid extends StatelessWidget {
  const PlacePolaroid({
    super.key,
    required this.stop,
    required this.look,
    required this.dayColor,
    required this.actions,
    required this.tilt,
    this.live = true,
  });

  final Json stop;
  final StopLook look;
  final Color dayColor;
  final StopActions actions;
  final double tilt; // radians, alternates left/right along the trail
  final bool live;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final here = look == StopLook.here;
    final faded = look == StopLook.upcoming || look == StopLook.skipped;
    final image = '${stop['image'] ?? ''}';
    final people = ((stop['people'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final atHere = people.where((p) => p['status'] == 'reached' && p['stale'] != true).toList();

    final photo = SizedBox(
      height: here ? 170 : 128,
      child: Stack(fit: StackFit.expand, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: image.isNotEmpty
              ? ColorFiltered(
                  colorFilter: look == StopLook.skipped
                      ? const ColorFilter.mode(Colors.grey, BlendMode.saturation)
                      : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
                  child: NetImage(image, label: '${stop['name']}'),
                )
              : Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [dayColor.withValues(alpha: 0.28), dayColor.withValues(alpha: 0.08)],
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(emojiForType('${stop['type']}'), style: TextStyle(fontSize: here ? 64 : 48)),
                ),
        ),
        if (here)
          Positioned(left: 8, top: 8, child: _Ribbon(text: 'You\'re here! 📍', color: dayColor)),
        if (look == StopLook.onWay)
          Positioned(left: 8, top: 8, child: _Ribbon(text: 'On the way 🚗', color: palette.jade)),
        if (look == StopLook.next)
          Positioned(left: 8, top: 8, child: _Ribbon(text: 'Up next ✨', color: dayColor)),
        if (look == StopLook.visited)
          Positioned(
            right: 6,
            top: 6,
            child: VisitedStamp(
              key: ValueKey('stamp-${stop['index']}'),
              color: dayColor,
              from: clock(stop['reached_at']),
              to: clock(stop['left_at']),
            ),
          ),
        if (look == StopLook.skipped)
          Positioned(right: 8, top: 8, child: _Ribbon(text: 'Skipped', color: palette.muted)),
        if (atHere.isNotEmpty)
          Positioned(right: 8, bottom: 8, child: _Faces(people: atHere, color: dayColor)),
      ]),
    );

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(10, 10, 10, here ? 14 : 12),
      decoration: BoxDecoration(
        color: palette.raised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: here ? dayColor : palette.line, width: here ? 1.6 : 0.8),
        boxShadow: [
          BoxShadow(
            color: here ? dayColor.withValues(alpha: 0.35) : palette.shadow,
            blurRadius: here ? 22 : 10,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        photo,
        const SizedBox(height: 10),
        Row(children: [
          _TimeChip(text: '${stop['time'] ?? ''}', color: dayColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${stop['area'] ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.texts.labelSmall?.copyWith(color: palette.muted),
            ),
          ),
          if ((stop['my_rating'] as int?) != null) _Hearts(value: stop['my_rating'] as int, size: 12),
        ]),
        const SizedBox(height: 4),
        Text(
          '${stop['name']}',
          style: TextStyle(fontFamily: kSerif, fontSize: here ? 21 : 17, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2),
        ),
        if (look == StopLook.visited && ((stop['photos'] as List?) ?? const []).isNotEmpty) ...[
          const SizedBox(height: 8),
          _Thumbs(urls: ((stop['photos'] as List?) ?? const []).map((e) => '$e').toList(), total: stop['photo_count'] as int? ?? 0),
        ],
        if ('${stop['my_note'] ?? ''}'.isNotEmpty && look != StopLook.here) ...[
          const SizedBox(height: 6),
          Text('“${stop['my_note']}”', style: context.texts.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ],
        if (live) ..._controls(context),
      ]),
    );

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 300),
      opacity: faded ? 0.62 : 1,
      child: Transform.rotate(angle: here ? 0 : tilt, child: card),
    );
  }

  List<Widget> _controls(BuildContext context) {
    final palette = context.safar;
    final following = stop['following'] == true;
    final leading = stop['leading'] == true;
    if (following && look != StopLook.here && look != StopLook.visited) {
      return [];
    }
    switch (look) {
      case StopLook.here:
        final checklist = ((stop['checklist'] as List?) ?? const []);
        final open = checklist.where((c) => (c as Map)['done'] != true).length;
        return [
          const SizedBox(height: 6),
          _HereTimer(since: stop['reached_at']),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: RoundAction(emoji: '📸', label: 'Photos', badge: stop['photo_count'] as int? ?? 0, onTap: actions.onPhotos)),
            Expanded(child: RoundAction(emoji: '💸', label: 'Expense', onTap: actions.onExpense)),
            Expanded(child: RoundAction(emoji: '✅', label: 'Checklist', badge: open, onTap: actions.onChecklist)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: RoundAction(emoji: '💡', label: 'Local tip', onTap: actions.onTip)),
            Expanded(child: RoundAction(emoji: '❤️', label: 'Rate it', onTap: actions.onRate)),
            Expanded(child: RoundAction(emoji: '📝', label: 'Note', onTap: actions.onNote)),
          ]),
          if ('${stop['my_note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 10),
            StickyNote(text: '${stop['my_note']}'),
          ],
          if (!following) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: dayColor, foregroundColor: Colors.white),
              onPressed: actions.onLeave,
              child: Text(leading ? 'Leave together' : 'Leaving  ➜', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          Center(child: TextButton(onPressed: actions.onUndo, child: Text('Not here yet? Undo', style: TextStyle(color: palette.muted)))),
          ],
        ];
      case StopLook.next:
      case StopLook.onWay:
        return [
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: dayColor, foregroundColor: Colors.white),
              onPressed: actions.onReach,
              child: Text(leading ? 'Group arrived' : "I've reached", style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ),
          Wrap(alignment: WrapAlignment.center, children: [
            if (look == StopLook.next) TextButton(onPressed: actions.onGo, child: const Text('🚗 Heading there')),
            TextButton(onPressed: actions.onSkip, child: Text(leading ? 'Skip for group' : 'Skip', style: TextStyle(color: palette.muted))),
          ]),
        ];
      case StopLook.upcoming:
        return [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: actions.onReach, child: Text(leading ? 'Group arrived here?' : 'Reached already?')),
          ),
        ];
      case StopLook.visited:
      case StopLook.skipped:
        return [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: look == StopLook.visited ? actions.onPhotos : actions.onUndo,
              child: Text(look == StopLook.visited ? '📸 Add photos' : 'Undo skip'),
            ),
          ),
        ];
    }
  }
}

class _Ribbon extends StatelessWidget {
  const _Ribbon({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(99),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
        child: Text('⏰ $text', style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700)),
      );
}

/// Rotated passport-style stamp that drops onto a visited place.
class VisitedStamp extends StatelessWidget {
  const VisitedStamp({super.key, required this.color, required this.from, required this.to});
  final Color color;
  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    final stamp = Transform.rotate(
      angle: -0.21,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color, width: 2.6),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('VISITED', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 2.5)),
          if (from.isNotEmpty)
            Text(to.isNotEmpty ? '$from – $to' : from,
                style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 10.5, letterSpacing: 0.5)),
        ]),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: 2.2 - 1.2 * t, child: child),
      ),
      child: stamp,
    );
  }
}

class _Faces extends StatelessWidget {
  const _Faces({required this.people, required this.color});
  final List<Json> people;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(4).toList();
    return SizedBox(
      height: 28,
      width: 20.0 * shown.length + 10,
      child: Stack(children: [
        for (var i = 0; i < shown.length; i++)
          Positioned(
            left: i * 20.0,
            child: Container(
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
              child: SafarAvatar(name: '${shown[i]['name']}', size: 26),
            ),
          ),
      ]),
    );
  }
}

class _Thumbs extends StatelessWidget {
  const _Thumbs({required this.urls, required this.total});
  final List<String> urls;
  final int total;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final u in urls)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: SizedBox(width: 38, height: 38, child: NetImage(u, borderRadius: BorderRadius.circular(6))),
          ),
        if (total > urls.length) Text('+${total - urls.length}', style: context.texts.labelSmall),
      ]);
}

class _Hearts extends StatelessWidget {
  const _Hearts({required this.value, this.size = 14});
  final int value;
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Icon(i <= value ? Icons.favorite : Icons.favorite_border, size: size, color: const Color(0xFFE5486A)),
      ]);
}

class _HereTimer extends StatelessWidget {
  const _HereTimer({required this.since});
  final dynamic since;

  @override
  Widget build(BuildContext context) {
    final t = serverTime(since);
    if (t == null) return const SizedBox.shrink();
    final mins = math.max(0, DateTime.now().difference(t).inMinutes);
    final text = mins < 1 ? 'Just arrived' : mins < 60 ? 'Here for $mins min' : 'Here for ${mins ~/ 60} h ${mins % 60} min';
    return Text('⏱️ $text · since ${clock(since)}', style: context.texts.labelMedium?.copyWith(color: context.safar.muted));
  }
}

/// Round, friendly button used in the "you're here" grid.
class RoundAction extends StatelessWidget {
  const RoundAction({super.key, required this.emoji, required this.label, required this.onTap, this.badge = 0});
  final String emoji;
  final String label;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 50,
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: palette.surface,
                shape: BoxShape.circle,
                border: Border.all(color: palette.line),
              ),
              child: Text(emoji, style: const TextStyle(fontSize: 22)),
            ),
            if (badge > 0)
              Positioned(
                right: -4,
                top: -2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: palette.ember, borderRadius: BorderRadius.circular(99)),
                  child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
          const SizedBox(height: 5),
          Text(label, style: context.texts.labelSmall),
        ]),
      ),
    );
  }
}

/// Yellow sticky note for tips and memories.
class StickyNote extends StatelessWidget {
  const StickyNote({super.key, required this.text, this.title});
  final String text;
  final String? title;

  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: -0.012,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1A8),
            borderRadius: BorderRadius.circular(4),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 8, offset: const Offset(2, 4))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null)
              Text(title!, style: const TextStyle(color: Color(0xFF7A5B00), fontWeight: FontWeight.w800, fontSize: 12.5)),
            if (title != null) const SizedBox(height: 4),
            Text(text, style: const TextStyle(color: Color(0xFF4A3B00), fontSize: 14, height: 1.4)),
          ]),
        ),
      );
}

/// Hearts picker, used in the rate sheet.
class HeartPicker extends StatefulWidget {
  const HeartPicker({super.key, this.initial, required this.onPick});
  final int? initial;
  final ValueChanged<int> onPick;

  @override
  State<HeartPicker> createState() => _HeartPickerState();
}

class _HeartPickerState extends State<HeartPicker> {
  late int _value = widget.initial ?? 0;

  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 1; i <= 5; i++)
          IconButton(
            iconSize: 40,
            onPressed: () {
              setState(() => _value = i);
              widget.onPick(i);
            },
            icon: AnimatedScale(
              scale: i <= _value ? 1.15 : 1,
              duration: const Duration(milliseconds: 200),
              child: Icon(i <= _value ? Icons.favorite : Icons.favorite_border, color: const Color(0xFFE5486A)),
            ),
          ),
      ]);
}
