import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/session.dart';
import '../../core/widgets.dart';

String joinPrivacySeenKey(String userId, String tripId) => 'yaadein_join_seen_${userId}_$tripId';

/// Shown right after joining a trip: explains personal album privacy and offers optional
/// trip-only selfie matching, with a clear Skip option that preserves manual tagging.
Future<void> showJoinAlbumPrivacySheet(
  BuildContext context,
  WidgetRef ref, {
  required String tripId,
  required String tripTitle,
}) async {
  if (!context.mounted) return;
  try {
    final userId = ref.read(sessionProvider).userId;
    if (userId.isNotEmpty) {
      await ref.read(prefsProvider).setBool(joinPrivacySeenKey(userId, tripId), true);
    }
  } catch (_) {}
  if (!context.mounted) return;
  await showSafarSheet<void>(
    context,
    builder: (c) => _JoinPrivacyBody(tripId: tripId, tripTitle: tripTitle),
  );
}

class _JoinPrivacyBody extends ConsumerWidget {
  const _JoinPrivacyBody({required this.tripId, required this.tripTitle});
  final String tripId;
  final String tripTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.safar;
    final statusAsync = ref.watch(faceProfileProvider(tripId));
    final available = statusAsync.valueOrNull?['available'] == true;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SafarSheetHeader(
        title: 'Welcome to $tripTitle',
        subtitle: 'How personal trip albums work on SAFAR Yaadein.',
      ),
      SafarCard(
        padding: const EdgeInsets.all(14),
        radius: 18,
        color: palette.jadeSoft.withValues(alpha: 0.45),
        borderColor: palette.jade.withValues(alpha: 0.3),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.lock_outline, size: 18, color: palette.jade),
            const SizedBox(width: 8),
            Text('Private by default', style: context.texts.titleSmall),
          ]),
          const SizedBox(height: 6),
          Text(
            'Uploaded photos stay private to the photographer until they confirm recipients. '
            'Your finished album only includes photos confirmed for you or shared trip scenery.',
            style: context.texts.bodySmall?.copyWith(height: 1.45),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      if (available) ...[
        FilledButton.icon(
          onPressed: () async {
            Navigator.pop(context);
            await showFaceMatchSheet(context, tripId: tripId);
          },
          icon: const Icon(Icons.face_retouching_natural_outlined, size: 18),
          label: const Text('Optional: Set up trip selfie matching'),
        ),
        const SizedBox(height: 8),
      ],
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: Text(available ? 'Skip — use manual tags & shared scenes' : 'Got it'),
      ),
    ]);
  }
}

Future<void> showFaceMatchSheet(BuildContext context, {required String tripId}) async {
  await showSafarSheet<void>(
    context,
    builder: (_) => FaceMatchSheet(tripId: tripId),
  );
}

class FaceMatchSheet extends ConsumerStatefulWidget {
  const FaceMatchSheet({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<FaceMatchSheet> createState() => _FaceMatchSheetState();
}

class _FaceMatchSheetState extends ConsumerState<FaceMatchSheet> {
  final _picker = ImagePicker();
  bool _consent = false;
  bool _busy = false;

  Future<void> _enroll(ImageSource source) async {
    if (!_consent) {
      toast(context, 'Please confirm consent before enrolling', error: true);
      return;
    }
    XFile? file;
    try {
      file = await _picker.pickImage(source: source, maxWidth: 1280, imageQuality: 88);
    } catch (e) {
      if (mounted) toast(context, 'Could not pick selfie: $e', error: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      final form = FormData()
        ..fields.add(const MapEntry('consent_accepted', 'true'))
        ..fields.add(const MapEntry('consent_version', 'v1'))
        ..files.add(MapEntry('selfie', MultipartFile.fromBytes(bytes, filename: 'selfie.jpg')));
      await ref.read(apiProvider).upload('/trips/${widget.tripId}/album/me/face-profile', form, method: 'PUT');
      ref.invalidate(faceProfileProvider(widget.tripId));
      ref.invalidate(photoReviewProvider((tripId: widget.tripId, status: 'pending')));
      if (mounted) {
        toast(context, 'Trip-only matching enabled. Your source selfie was deleted.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withdraw() async {
    setState(() => _busy = true);
    try {
      await ref.read(apiProvider).delete('/trips/${widget.tripId}/album/me/face-profile');
      ref.invalidate(faceProfileProvider(widget.tripId));
      ref.invalidate(photoReviewProvider((tripId: widget.tripId, status: 'pending')));
      if (mounted) {
        toast(context, 'Matching withdrawn and pending suggestions cleared');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final statusAsync = ref.watch(faceProfileProvider(widget.tripId));
    return statusAsync.when(
      loading: () => const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
      error: (e, _) => InfoBanner(text: '$e', tone: ChipTone.rose),
      data: (st) {
        final enrolled = st['enrolled'] == true;
        final available = st['available'] == true;
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SafarSheetHeader(
            title: 'Trip-only selfie matching',
            subtitle: 'Helps uploaders spot you in group photos faster.',
          ),
          InfoBanner(
            text: 'Processed locally for this trip only. Your selfie is deleted right after enrollment, '
                'templates expire after the trip, and only the photographer confirms who gets a photo.',
            icon: Icons.verified_user_outlined,
            tone: ChipTone.jade,
          ),
          const SizedBox(height: 14),
          if (!available)
            const InfoBanner(
              text: 'Face matching is currently turned off on the server. Manual tagging works as normal.',
              tone: ChipTone.neutral,
            )
          else if (enrolled) ...[
            SafarCard(
              padding: const EdgeInsets.all(14),
              radius: 16,
              color: palette.emberSoft.withValues(alpha: 0.4),
              child: Row(children: [
                Icon(Icons.check_circle_outline, color: palette.ember),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Active for this trip (${st['model_version']}). Pending suggestions will be cleared if you withdraw.',
                    style: context.texts.bodySmall,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy ? null : _withdraw,
              icon: Icon(Icons.delete_outline, color: palette.rose),
              label: Text(_busy ? 'Withdrawing…' : 'Withdraw & delete template', style: TextStyle(color: palette.rose)),
            ),
          ] else ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _consent,
              onChanged: _busy ? null : (v) => setState(() => _consent = v == true),
              title: Text('I agree to trip-only local matching for my photos', style: context.texts.bodyMedium),
              subtitle: Text('You can withdraw anytime. Never shared with AI text services.', style: context.texts.bodySmall),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _enroll(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Pick selfie'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _enroll(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(_busy ? 'Saving…' : 'Take selfie'),
                ),
              ),
            ]),
          ],
        ]);
      },
    );
  }
}
