import 'package:flutter/material.dart';

import '../../core/widgets.dart';

/// How a trip is travelled. Changes the AI plan style and which tools the app shows.
class TripType {
  const TripType(this.key, this.icon, this.label, this.caption);
  final String key;
  final IconData icon;
  final String label;
  final String caption;

  static const solo = TripType('solo', Icons.person_outline, 'Solo', 'Just me. Safe stays, easy to meet people');
  static const friends = TripType('friends', Icons.groups_2_outlined, 'With friends', 'People I know. I\'ll share a code');
  static const open = TripType('open', Icons.public, 'Open to travellers', 'Others can ask to join. I approve');
  static const all = [solo, friends, open];

  static TripType of(dynamic key) => all.firstWhere((t) => t.key == key, orElse: () => friends);
}

bool isSolo(Map trip) => trip['trip_type'] == 'solo';

/// Three tappable cards: Solo / With friends / Open to travellers.
class TripTypePicker extends StatelessWidget {
  const TripTypePicker({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return Column(children: [
      for (final t in TripType.all)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SafarCard(
            onTap: () => onChanged(t.key),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            radius: 16,
            color: t.key == value ? palette.emberSoft.withValues(alpha: 0.6) : null,
            borderColor: t.key == value ? palette.ember : null,
            child: Row(children: [
              IconBox(t.icon, size: 36, color: t.key == value ? palette.ember : palette.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.label, style: context.texts.titleSmall),
                  Text(t.caption, style: context.texts.bodySmall),
                ]),
              ),
              Icon(
                t.key == value ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 20,
                color: t.key == value ? palette.ember : palette.muted,
              ),
            ]),
          ),
        ),
    ]);
  }
}
