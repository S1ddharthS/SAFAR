import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets.dart';

class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.albumId});
  final String albumId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const SafarBackButton(fallback: '/trips'),
        title: const Text('Album'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SafarEmpty(
            icon: Icons.auto_stories_outlined,
            title: 'Personal albums replaced shared albums',
            message: 'Each trip member now has their own permission-filtered Yaadein album inside the trip.',
            action: FilledButton.icon(
              onPressed: () => context.go('/trips'),
              icon: const Icon(Icons.luggage_outlined),
              label: const Text('Go to My Trips'),
            ),
          ),
        ),
      ),
    );
  }
}
