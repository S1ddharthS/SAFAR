import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'theme.dart';
import 'widgets.dart';

/// Opens the interactive ThreeUI Theme Studio bottom sheet allowing users to
/// switch between all 8 curated atmospheres and toggle Light / Dark / Auto mode.
Future<void> showSafarThemeStudio(BuildContext context) {
  return showSafarSheet<void>(
    context,
    builder: (ctx) => const _ThemeStudioBody(),
  );
}

class _ThemeStudioBody extends ConsumerWidget {
  const _ThemeStudioBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final currentPreset = ref.watch(themePresetProvider);
    final currentMode = ref.watch(themeModeProvider);

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SafarSheetHeader(
            title: 'Theme Studio',
            subtitle: 'Pick a live shader atmosphere & surface brightness.',
          ),
          SafarSegmentedBar<ThemeMode>(
            selected: currentMode,
            onSelected: (m) => ref.read(themeModeProvider.notifier).set(m),
            items: const [
              SafarTabItem(value: ThemeMode.system, label: 'Auto', icon: Icons.brightness_auto_outlined),
              SafarTabItem(value: ThemeMode.light, label: 'Light', icon: Icons.light_mode_outlined),
              SafarTabItem(value: ThemeMode.dark, label: 'Dark', icon: Icons.dark_mode_outlined),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 10.0;
              final tileWidth = (constraints.maxWidth - gap) / 2;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final preset in SafarThemePreset.values)
                    SizedBox(
                      width: tileWidth,
                      child: _PresetTile(
                        preset: preset,
                        selected: preset == currentPreset,
                        onTap: () => ref
                            .read(themePresetProvider.notifier)
                            .set(preset, applyPreferredMode: true),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          ThreeTactileButton(
            label: 'Done',
            accent: palette.ember,
            height: 48,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final SafarThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return ThreeGlassCard(
      padding: const EdgeInsets.all(10),
      radius: 16,
      glowBorder: selected,
      accent: preset.swatchAccent,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Live shader color swatch banner
          Container(
            height: 36,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: preset.swatchBg,
              border: Border.all(
                color: selected ? preset.swatchAccent : palette.line,
                width: selected ? 1.3 : 0.8,
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  preset.swatchBg,
                  Color.lerp(preset.swatchBg, preset.swatchAccent, 0.28)!,
                  Color.lerp(preset.swatchBg, preset.swatchSecondary, 0.22)!,
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [preset.swatchAccent, preset.swatchSecondary],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: preset.swatchAccent.withValues(alpha: 0.55),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    width: 28,
                    height: 10,
                    decoration: BoxDecoration(
                      color: preset.swatchCard,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                if (selected)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Icon(
                      Icons.check_circle,
                      size: 14,
                      color: preset.swatchAccent,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            preset.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.titleSmall?.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 1),
          Text(
            preset.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.texts.bodySmall?.copyWith(fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}
