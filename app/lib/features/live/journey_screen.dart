import 'dart:async';
import '../../core/offline_photos.dart';


import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/travel_sync.dart';
import '../../core/api.dart';
import '../../core/data.dart';
import '../../core/device.dart' show serverTime;
import '../../core/session.dart';
import '../../core/widgets.dart';
import '../trip/expenses_screen.dart' show AddExpenseSheet;
import 'next_place_sheet.dart';
import 'journey_tools.dart';
import 'place_polaroid.dart';

/// The live trip: today's plan as a trail of polaroids you follow place by place.
class JourneyScreen extends ConsumerStatefulWidget {
  const JourneyScreen({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<JourneyScreen> createState() => _JourneyScreenState();
}

class _JourneyScreenState extends ConsumerState<JourneyScreen> {
  Json? _data;
  int? _day;
  bool _busy = false;
  String? _error;
  Timer? _tick;
  int _request = 0;
  bool _refreshing = false;
  bool _outOfSync = false;

  String get _id => widget.tripId;

  @override
  void initState() {
    super.initState();
    _load();
    // Refresh the "here for 32 min" timer and pick up friends' progress.
    _tick = Timer.periodic(const Duration(seconds: 10), (timer) {
      if (!_busy && !_refreshing && (_data?['status'] == 'live' || timer.tick % 4 == 0) &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true) {
        _load(quiet: true);
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (_busy) return;
    final request = ++_request;
    _refreshing = true;
    try {
      final res = await ref.read(apiProvider).get('/trips/$_id/live', query: {if (_day != null) 'day': _day});
      if (!mounted || request != _request) return;
      setState(() {
        _outOfSync = false;
        _data = Map<String, dynamic>.from(res as Map);
        _day = _data!['day']['day'] as int?;
        _error = null;
      });
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          _outOfSync = true;
          if (!quiet) _error = e.toString();
        });
      }
    } finally {
      if (request == _request) _refreshing = false;
    }
  }

  Future<Json?> _post(String path, {Object? data, String method = 'post'}) async {
    if (_busy) return null;
    ++_request;
    _refreshing = false;
    setState(() => _busy = true);
    try {
      final api = ref.read(apiProvider);
      final res = method == 'patch' ? await api.patch(path, data: data) : await api.post(path, data: data);
      final json = Map<String, dynamic>.from(res as Map);
      if (mounted) {
        setState(() {
          _data = json;
          _day = json['day']['day'] as int;
          _outOfSync = false;
        });
      }
      return json;
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act(Json stop, String action) async {
    final day = _data!['day']['day'];
    final res = await _post('/trips/$_id/stops/$day/${stop['index']}/$action',
        data: {'journey_version': stop['journey_version']});
    if (res == null && mounted && !_busy) await _load(quiet: true);
    if (res == null || !mounted) return;
    if (action == 'reach' || action == 'leave') HapticFeedback.mediumImpact();
    ref.invalidate(tripProvider(_id));
    if (action == 'leave') await _afterLeaving(stop, res);
    if (action == 'reach' && mounted) toast(context, '📍 Stamped! Enjoy ${stop['name']}');
  }

  Future<void> _afterLeaving(Json left, Json data) async {
    final stops = _stops(data);
    final nextIndex = data['next_index'] as int?;
    if (nextIndex == null) {
      if (mounted) toast(context, '🎉 That was the last place today!');
      return;
    }
    final go = await showSafarSheet<bool>(
      context,
      builder: (_) => NextPlaceSheet(
        tripId: _id,
        day: data['day']['day'] as int,
        from: left,
        to: stops[nextIndex],
        dayColor: _color,
        // A stop added from "on the way" becomes the next place.
        onInserted: (fresh) {
          ++_request;
          _refreshing = false;
          if (mounted) setState(() => _data = fresh);
        },
      ),
    );
    final latest = _data;
    final target = latest?['next_index'] as int?;
    if (go == true && mounted && latest != null && target != null) await _act(_stops(latest)[target], 'go');
  }

  List<Json> _stops(Json data) => personalStops(data);

  Color get _color => context.safar.day(_day ?? 1);

  // ---------------------------------------------------------------- place actions

  Future<void> _photos(Json stop) async {
    final day=_data!['day']['day'];
    final title=_data!['title']??'Trip';
    final cache=TravelCache(ref.read(sessionProvider));
    final api=ref.read(apiProvider);
    final picker = ImagePicker();
    final source = await showSafarSheet<ImageSource>(
      context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(title: 'Photos at ${stop['name']}', subtitle: 'They go into the trip album, tagged to this place.'),
        ListTile(leading: const Text('📷', style: TextStyle(fontSize: 24)), title: const Text('Take a photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(leading: const Text('🖼️', style: TextStyle(fontSize: 24)), title: const Text('Pick from gallery'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ]),
    );
    if (source == null) return;
    List<XFile> files;
    try {
      files = source == ImageSource.camera
          ? [if (await picker.pickImage(source: ImageSource.camera, imageQuality: 92) case final f?) f]
          : await picker.pickMultiImage(requestFullMetadata: true);
    } catch (e) {
      if (mounted) toast(context, 'Could not open photos: $e', error: true);
      return;
    }
    if (files.isEmpty || !mounted) return;
    try {
      final ids=await cache.stagePhotos(_id,title,files,camera:source==ImageSource.camera,
          stop:{'stop_day':day,'stop_index':stop['index'],'expected_stop':stop['name']});
      if(mounted && ids.isNotEmpty) toast(context,'Saved on this phone · Trying upload');
      final sent=await cache.sendPhotos(api,only:ids);
      if(!mounted)return;
      toast(context,photoSummary(files.length,ids.length,sent));
      if(sent>0){
        ref.invalidate(photosProvider(_id));
        ref.invalidate(photoReviewProvider((tripId:_id,status:'pending')));
        ref.invalidate(myGalleryProvider((tripId:_id,filter:'all')));
        await _load(quiet:true);
      }
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _expense(Json stop,{bool scan=false}) async {
    final trip = await ref.read(tripProvider(_id).future);
    if (!mounted) return;
    final members = ((trip['members'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
    final body = await showSafarSheet<Json>(
      context,
      builder: (_) => AddExpenseSheet(members: members, tripId:_id,owner:trip['my_role']=='owner',scanOnOpen:scan, me: ref.read(sessionProvider).userId, initialTitle: stop['name']??''),
    );
    if (body == null||!mounted) return;
    try {
      final sent=await TravelCache(ref.read(sessionProvider)).submit(ref.read(apiProvider),_id,body);
      if(!mounted)return;
      if(!sent){toast(context,'Expense queued. Check Offline trips.');return;}
      ref.invalidate(expensesProvider(_id));
      ref.invalidate(balancesProvider(_id));
      if (mounted) toast(context, '💸 Expense added');
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _checklist(Json stop) async {
    await showSafarSheet<void>(
      context,
      builder: (_) => _StopChecklist(tripId: _id, day: _data!['day']['day'] as int, stop: stop),
    );
    await _load(quiet: true);
  }

  void _tip(Json stop) {
    final tip = '${stop['tip'] ?? ''}'.trim();
    final about = '${stop['description'] ?? ''}'.trim();
    showSafarSheet<void>(
      context,
      builder: (_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(title: '${stop['name']}'),
        if (about.isNotEmpty) ...[Text(about, style: context.texts.bodyMedium?.copyWith(height: 1.5)), const SizedBox(height: 16)],
        StickyNote(title: '💡 Local tip', text: tip.isEmpty ? 'Ask a local what they love here!' : tip),
        const SizedBox(height: 8),
      ]),
    );
  }

  Future<void> _rate(Json stop) async {
    int? picked;
    await showSafarSheet<void>(
      context,
      builder: (c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(title: 'How was ${stop['name']}?', subtitle: 'Your hearts help the album pick its best moments.'),
        HeartPicker(
          initial: stop['my_rating'] as int?,
          onPick: (v) {
            picked = v;
            Future.delayed(const Duration(milliseconds: 350), () {
              if (c.mounted) Navigator.pop(c);
            });
          },
        ),
        const SizedBox(height: 12),
      ]),
    );
    if (picked != null) {
      await _post('/trips/$_id/stops/${_data!['day']['day']}/${stop['index']}', data: {'rating': picked}, method: 'patch');
    }
  }

  Future<void> _note(Json stop) async {
    final text = await askText(
      context,
      title: 'A memory from ${stop['name']}',
      subtitle: 'One line you want to remember. It shows up on the polaroid.',
      hint: 'Best sunset ever 🌅',
      action: 'Save note',
      maxLines: 2,
    );
    if (text == null) return;
    await _post('/trips/$_id/stops/${_data!['day']['day']}/${stop['index']}', data: {'note': text}, method: 'patch');
  }

  StopActions _actionsFor(Json stop) => StopActions(
        onGo: () => _act(stop, 'go'),
        onReach: () => _act(stop, 'reach'),
        onLeave: () => _act(stop, 'leave'),
        onSkip: () => _act(stop, 'skip'),
        onUndo: () => _act(stop, 'undo'),
        onPhotos: () => _photos(stop),
        onExpense: () => _expense(stop),
        onChecklist: () => _checklist(stop),
        onTip: () => _tip(stop),
        onRate: () => _rate(stop),
        onNote: () => _note(stop),
      );

  // ---------------------------------------------------------------- start / end

  Future<void> _start() async {
    final res = await _post('/trips/$_id/start');
    if (res == null || !mounted) return;
    HapticFeedback.heavyImpact();
    ref.invalidate(tripProvider(_id));
    ref.invalidate(myTripsProvider);
    toast(context, '🚀 Trip started! Everyone has been told.');
  }

  Future<void> _end() async {
    final left = _data?['places_left_today'] as int? ?? 0;
    final days = _data?['days_left'] as int? ?? 0;
    final early = left > 0 || days > 0;
    final what = [
      if (left > 0) '$left place${left == 1 ? '' : 's'} today',
      if (days > 0) '$days more day${days == 1 ? '' : 's'}',
    ].join(' and ');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(early ? 'End the trip early?' : 'End the trip?'),
        content: Text(
          '${early ? 'You still have $what planned. ' : ''}'
          'The trip moves to Memories and everyone gets a note to settle up and make the album.'
          '${early ? '\n\nEnded by mistake? You can resume it while the dates are on.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not yet')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('End trip 🏁')),
        ],
      ),
    );
    if (ok != true) return;
    final res = await _post('/trips/$_id/end');
    if (res == null || !mounted) return;
    HapticFeedback.mediumImpact();
    ref.invalidate(tripProvider(_id));
    ref.invalidate(myTripsProvider);
    toast(context, "🏁 Trip ended. It's in your Memories now.");
  }

  Future<void> _resume() async {
    final res = await _post('/trips/$_id/resume');
    if (res == null || !mounted) return;
    ref.invalidate(tripProvider(_id));
    ref.invalidate(myTripsProvider);
    toast(context, '▶️ Trip resumed. Welcome back!');
  }

  void _switchDay(int day) {
    if (_busy) return;
    setState(() => _day = day);
    _load();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    ref.listen(updatesProvider(_id), (_, update) {
      if (update.hasValue && !_busy) _load(quiet: true);
    });
    final data = _data;
    if (data == null) {
      return Scaffold(
        appBar: AppBar(leading: const SafarBackButton()),
        body: Center(
          child: _error == null
              ? const CircularProgressIndicator()
              : Padding(padding: const EdgeInsets.all(24), child: InfoBanner(text: _error!, tone: ChipTone.rose)),
        ),
      );
    }
    final stops = _stops(data);
    final live = data['status'] == 'live';
    final next = data['next_index'] as int?;
    final total = data['total_days'] as int? ?? 1;
    final day = data['day']['day'] as int? ?? 1;

    return Scaffold(
      backgroundColor: palette.paper,
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(slivers: [
          SliverAppBar(
            pinned: true,
            leading: const SafarBackButton(),
            title: Text('${data['title']}', maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              if(live)IconButton(tooltip:'Expenses',onPressed:()=>context.push('/trip/$_id/expenses'),icon:const Icon(Icons.account_balance_wallet_outlined)),
              IconButton(tooltip: 'Trip dashboard', icon: const Icon(Icons.dashboard_outlined),
                  onPressed: () => context.push('/trip/$_id/today')),
              if (live)
                Padding(
                  padding: EdgeInsets.only(right: data['is_owner'] == true ? 0 : 14),
                  child: _LivePill(color: palette.rose),
                ),
              if (live && data['is_owner'] == true)
                PopupMenuButton<String>(
                  onSelected: (v) => v == 'end' ? _end() : null,
                  itemBuilder: (_) => const [PopupMenuItem(value: 'end', child: Text('🏁  End trip'))],
                ),
            ],
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 40),
            sliver: SliverList.list(children: [
              if(live) Wrap(spacing:8,children:[
                FilledButton.tonalIcon(onPressed:()=>context.push('/trip/$_id/expenses'),icon:const Icon(Icons.account_balance_wallet_outlined),label:const Text('Expenses')),
                OutlinedButton.icon(onPressed:()=>_expense({},scan:true),icon:const Icon(Icons.document_scanner_outlined),label:const Text('Scan bill')),
                TextButton.icon(onPressed:()=>_expense({}),icon:const Icon(Icons.add),label:const Text('Add expense')),
              ]),
              if(live)JourneyTools(key:ValueKey(_id),data:data,api:ref.read(apiProvider),busy:_busy||_outOfSync,
                arrive:(s)=>_act(s,'reach'),refresh:()=>_load(quiet:true)),
              _DayHeader(data: data, color: _color),
              const SizedBox(height: 12),
              if (total > 1)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var d = 1; d <= total; d++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          selected: d == day,
                          onSelected: (_) => _switchDay(d),
                          label: Text(d == data['today_day'] && live ? 'Day $d · today' : 'Day $d'),
                        ),
                      ),
                  ]),
                ),
              const SizedBox(height: 14),
              if (data['status'] == 'ended')
                _EndedCard(
                  data: data,
                  onResume: data['is_owner'] == true && data['can_resume'] == true ? _resume : null,
                  onAlbum: () => context.push('/trip/$_id/albums'),
                  onSettle: () => context.push('/trip/$_id/expenses'),
                )
              else if (!live)
                _StartCard(data: data, color: _color, onStart: _start),
              if (_outOfSync)
                const Text('Updates paused. Pull down to refresh before relying on these check-ins.'),
              if (live && (data['travellers'] as List? ?? []).length > 1)
                GroupCheckIns(
                  data: data,
                  onToggle: _busy ? null : () async {
                    final mode = data['following'] == true ? 'independent' : 'together';
                    await _post('/trips/$_id/live/$day/mode/$mode');
                  },
                ),
              if (live) _Footsteps(done: data['progress']['done'] as int, total: data['progress']['total'] as int, color: _color),
              const SizedBox(height: 18),
              for (var i = 0; i < stops.length; i++) ...[
                if (i > 0)
                  _TrailLink(
                    fromLeft: (i - 1).isEven,
                    color: _color,
                    walker: live && i == next && (stops[i - 1]['status'] == 'left' || stops[i - 1]['status'] == 'skipped'),
                    driving: stops[i]['status'] == 'on_way',
                  ),
                Padding(
                  padding: EdgeInsets.only(left: i.isEven ? 0 : 34, right: i.isEven ? 34 : 0),
                  child: PlacePolaroid(
                    key: ValueKey('stop-$day-$i'),
                    stop: stops[i],
                    look: lookFor(stops[i], isNext: live && i == next),
                    dayColor: _color,
                    tilt: i.isEven ? -0.022 : 0.022,
                    live: live,
                    actions: _actionsFor(stops[i]),
                  ),
                ),
              ],
              if (live && data['day_complete'] == true) ...[
                const SizedBox(height: 26),
                _DayComplete(
                  data: data,
                  color: _color,
                  onNextDay: data['has_next_day'] == true ? () => _switchDay(day + 1) : null,
                  onEnd: data['is_owner'] == true && data['has_next_day'] != true ? _end : null,
                  onPhotos: () => context.push('/trip/$_id/photos'),
                ),
              ],
              if (stops.isEmpty) const SafarEmpty(icon: Icons.map_outlined, title: 'No places planned for this day'),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ header bits

class _LivePill extends StatefulWidget {
  const _LivePill({required this.color});
  final Color color;

  @override
  State<_LivePill> createState() => _LivePillState();
}

class _LivePillState extends State<_LivePill> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: widget.color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          FadeTransition(
            opacity: Tween(begin: 0.3, end: 1.0).animate(_pulse),
            child: Container(width: 8, height: 8, decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 6),
          Text('LIVE', style: TextStyle(color: widget.color, fontWeight: FontWeight.w900, fontSize: 11.5, letterSpacing: 1.5)),
        ]),
      );
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.data, required this.color});
  final Json data;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final day = Json.from(data['day'] as Map);
    final image = '${day['image'] ?? ''}';
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: 150,
        child: Stack(fit: StackFit.expand, children: [
          if (image.isNotEmpty)
            NetImage(image, label: '${day['base']}')
          else
            Container(color: color.withValues(alpha: 0.25)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xCC000000)],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                'DAY ${day['day']} OF ${data['total_days']}${'${day['base'] ?? ''}'.isNotEmpty ? ' · ${'${day['base']}'.toUpperCase()}' : ''}',
                style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: 1.4),
              ),
              const SizedBox(height: 4),
              Text('${day['title']}',
                  maxLines: 2,
                  style: const TextStyle(fontFamily: kSerif, color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, height: 1.15)),
            ]),
          ),
          if ('${day['image_credit'] ?? ''}'.isNotEmpty)
            Positioned(
              right: 10,
              top: 10,
              child: Text('Photo: ${day['image_credit']}',
                  style: TextStyle(color: palette.paper.withValues(alpha: 0.8), fontSize: 9)),
            ),
        ]),
      ),
    );
  }
}

List<Json> personalStops(Json data) => ((data['stops'] as List?) ?? const [])
    .map((e) => Json.from(e as Map)
      ..['status'] = e['my_status'] ?? ''
      ..['following'] = data['following'] == true
      ..['leading'] = data['leading'] == true)
    .toList();

class GroupCheckIns extends StatelessWidget {
  const GroupCheckIns({super.key, required this.data, this.onToggle});
  final VoidCallback? onToggle;
  final Json data;

  String _report(Json person) {
    final minutes = person['minutes_ago'] as int?;
    if (minutes == null) return 'No update for this day';
    final action = switch (person['status']) {
      'on_way' => 'Heading to',
      'reached' => 'Arrived at',
      'skipped' => 'Skipped',
      _ => 'Left',
    };
    final age = minutes == 0 ? 'just now' : minutes < 60 ? '$minutes min ago' : '${minutes ~/ 60}h ago';
    final prefix = person['stale'] == true ? 'Last update: ' : '';
    return '$prefix$action ${person['place']} - $age';
  }

  @override
  Widget build(BuildContext context) {
    final people = (data['travellers'] as List).cast<Json>();
    final following = data['following'] == true;
    final host = data['is_leader'] == true || data['leading'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SafarCard(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (data['together_count'] != null) ...[
            const SizedBox(height: 14),
            Text(host ? "You're leading" : following ? "Following ${data['host_name']}" : 'Travelling separately',
                style: context.texts.titleMedium),
            const SizedBox(height: 4),
            Text(host
                ? "Your stop updates move ${data['together_count']} of ${people.length} people, including you."
                : following ? 'Your leader updates stops for you. Staying back?'
                : 'Only your own updates move you.'),
            if (!host)
              OutlinedButton.icon(
                onPressed: onToggle,
                icon: Icon(following ? Icons.directions_walk : Icons.groups_outlined),
                label: Text(following ? 'Travel separately' : 'Rejoin group'),
              ),
          ],
          ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('Group check-ins (${people.length})'),
          subtitle: Text("${data['group_done']} of ${data['progress']['total']} stops finished by everyone"),
          children: [
            for (final person in people)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(person['is_me'] == true ? 'You' : person['name']),
                subtitle: Text([
                  if (person['independent'] == true) 'Separate',
                  if (person['via_host'] == true) 'Via leader',
                  _report(person),
                ].join(' - ')),
              ),
          ],
        ),
        ]),
      ),
    );
  }
}

class _Footsteps extends StatelessWidget {
  const _Footsteps({required this.done, required this.total, required this.color});
  final int done;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    return SafarCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 16,
      child: Row(children: [
        Expanded(
          child: Wrap(spacing: 2, runSpacing: 2, children: [
            for (var i = 0; i < total; i++)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Text(
                  i < done ? '👣' : '○',
                  key: ValueKey('$i-${i < done}'),
                  style: TextStyle(fontSize: i < done ? 17 : 15, color: palette.faint),
                ),
              ),
          ]),
        ),
        Text(done == total && total > 0 ? 'All done! 🎉' : '$done of $total places',
            style: context.texts.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

/// Dotted, curving path between two polaroids. A walker sits on it while you travel.
class _TrailLink extends StatelessWidget {
  const _TrailLink({required this.fromLeft, required this.color, this.walker = false, this.driving = false});
  final bool fromLeft;
  final Color color;
  final bool walker;
  final bool driving;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 54,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(child: CustomPaint(painter: _TrailPainter(fromLeft: fromLeft, color: color.withValues(alpha: 0.55)))),
          if (walker || driving)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: -6, end: 0),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutBack,
              builder: (_, y, child) => Transform.translate(offset: Offset(0, y), child: child),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: context.safar.raised, shape: BoxShape.circle, border: Border.all(color: color, width: 1.5)),
                child: Text(driving ? '🚗' : '🚶', style: const TextStyle(fontSize: 18)),
              ),
            ),
        ]),
      );
}

class _TrailPainter extends CustomPainter {
  _TrailPainter({required this.fromLeft, required this.color});
  final bool fromLeft;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final startX = fromLeft ? size.width * 0.38 : size.width * 0.62;
    final endX = fromLeft ? size.width * 0.62 : size.width * 0.38;
    final path = Path()
      ..moveTo(startX, 0)
      ..cubicTo(startX, size.height * 0.6, endX, size.height * 0.4, endX, size.height);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 3.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.fromLeft != fromLeft || old.color != color;
}

// ------------------------------------------------------------------ start / complete cards

class _StartCard extends StatelessWidget {
  const _StartCard({required this.data, required this.color, required this.onStart});
  final Json data;
  final Color color;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final ended = data['status'] == 'ended';
    final canStart = data['can_start'] == true;
    final host = data['is_owner'] == true;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [color.withValues(alpha: 0.22), palette.raised]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ended ? '🏁' : '🚀', style: const TextStyle(fontSize: 34)),
        const SizedBox(height: 8),
        Text(
          ended ? 'This trip is over' : canStart ? 'Ready when you are!' : 'Your journey preview',
          style: TextStyle(fontFamily: kSerif, fontSize: 21, fontWeight: FontWeight.w700, color: palette.ink),
        ),
        const SizedBox(height: 4),
        Text(
          ended
              ? 'Here is how it went, place by place.'
              : canStart
                  ? host
                      ? 'Start the trip and SAFAR walks with you: mark places as reached, add photos, and get the route to the next one.'
                      : 'The host will start the trip. You will get a notification.'
                  : 'The Start button appears the day before your trip.',
          style: context.texts.bodySmall?.copyWith(height: 1.45),
        ),
        if (!ended && canStart && host) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
              onPressed: onStart,
              child: const Text('Start trip  🚀', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Shown once the trip is over: the trail below stays as a read-only memory.
class _EndedCard extends StatelessWidget {
  const _EndedCard({required this.data, required this.onAlbum, required this.onSettle, this.onResume});
  final Json data;
  final VoidCallback onAlbum;
  final VoidCallback onSettle;
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final ended = serverTime(data['ended_at']);
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [palette.jade.withValues(alpha: 0.2), palette.raised]),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.jade.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🏁 📖', style: TextStyle(fontSize: 30)),
        const SizedBox(height: 8),
        Text('This trip is a memory now',
            style: TextStyle(fontFamily: kSerif, fontSize: 21, fontWeight: FontWeight.w700, color: palette.ink)),
        const SizedBox(height: 4),
        Text(
          '${ended != null ? 'Ended on ${ended.day} ${months[ended.month - 1]}. ' : ''}'
          'Your stamps, photos and notes are kept below. Turn them into an album!',
          style: context.texts.bodySmall?.copyWith(height: 1.45),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: FilledButton(onPressed: onAlbum, child: const Text('📖 Make album'))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton(onPressed: onSettle, child: const Text('💸 Settle up'))),
        ]),
        if (onResume != null)
          Center(child: TextButton(onPressed: onResume, child: const Text('Ended by mistake? Resume trip'))),
      ]),
    );
  }
}

class _DayComplete extends StatelessWidget {
  const _DayComplete({required this.data, required this.color, this.onNextDay, this.onEnd, required this.onPhotos});
  final Json data;
  final Color color;
  final VoidCallback? onNextDay;
  final VoidCallback? onEnd;
  final VoidCallback onPhotos;

  @override
  Widget build(BuildContext context) {
    final palette = context.safar;
    final stops = personalStops(data);
    final visited = stops.where((s) => s['status'] == 'left').length;
    final photos = stops.fold<int>(0, (n, s) => n + (s['photo_count'] as int? ?? 0));
    final hearts = stops.where((s) => s['my_rating'] != null).map((s) => s['my_rating'] as int).toList();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.elasticOut,
      builder: (_, s, child) => Transform.scale(scale: s, child: child),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: palette.raised,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: color, width: 1.5),
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Column(children: [
          const Text('🎉 ✨ 🎊', style: TextStyle(fontSize: 30)),
          const SizedBox(height: 8),
          Text('Day ${data['day']['day']} complete!',
              style: TextStyle(fontFamily: kSerif, fontSize: 24, fontWeight: FontWeight.w700, color: palette.ink)),
          const SizedBox(height: 4),
          Text('What a day. Here is your passport page.', style: context.texts.bodySmall),
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
            for (final s in stops.where((s) => s['status'] == 'left'))
              Transform.rotate(
                angle: (s['index'] as int).isEven ? -0.12 : 0.1,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: color, width: 2)),
                  child: Text('${emojiForType('${s['type']}')} ${s['name']}',
                      style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11)),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _Stat(value: '$visited', label: 'places')),
            Expanded(child: _Stat(value: '$photos', label: 'photos')),
            Expanded(
              child: _Stat(
                value: hearts.isEmpty ? '—' : (hearts.reduce((a, b) => a + b) / hearts.length).toStringAsFixed(1),
                label: 'avg ❤️',
              ),
            ),
          ]),
          const SizedBox(height: 16),
          if (onNextDay != null)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
                onPressed: onNextDay,
                child: Text('See Day ${(data['day']['day'] as int) + 1}  ➜'),
              ),
            ),
          if (onEnd != null)
            SizedBox(width: double.infinity, child: FilledButton(onPressed: onEnd, child: const Text('End trip  🏁'))),
          TextButton(onPressed: onPhotos, child: const Text('📸 Add today\'s photos')),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(children: [
        Text(value, style: TextStyle(fontFamily: kSerif, fontSize: 24, fontWeight: FontWeight.w700, color: context.safar.ink)),
        Text(label, style: context.texts.labelSmall),
      ]);
}

// ------------------------------------------------------------------ checklist for one place

class _StopChecklist extends ConsumerStatefulWidget {
  const _StopChecklist({required this.tripId, required this.day, required this.stop});
  final String tripId;
  final int day;
  final Json stop;

  @override
  ConsumerState<_StopChecklist> createState() => _StopChecklistState();
}

class _StopChecklistState extends ConsumerState<_StopChecklist> {
  late List<Json> _items = ((widget.stop['checklist'] as List?) ?? const []).map((e) => Json.from(e as Map)).toList();
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _toggle(Json item, bool done) async {
    setState(() => item['done'] = done);
    try {
      await ref.read(apiProvider).patch('/checklist/${item['id']}', data: {'done': done});
      ref.invalidate(checklistProvider(widget.tripId));
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> _add() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    try {
      final item = await ref.read(apiProvider).post('/trips/${widget.tripId}/checklist', data: {
        'text': text,
        'stop_day': widget.day,
        'stop_name': '${widget.stop['name']}',
      }) as Map;
      _text.clear();
      ref.invalidate(checklistProvider(widget.tripId));
      setState(() => _items = [..._items, {'id': item['id'], 'text': item['text'], 'done': false}]);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SafarSheetHeader(title: '✅ At ${widget.stop['name']}', subtitle: 'Things to remember at this place.'),
        if (_items.isEmpty) Text('Nothing yet. Add a reminder like "buy tickets" or "carry ID".', style: context.texts.bodySmall),
        for (final item in _items)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: item['done'] == true,
            onChanged: (v) => _toggle(item, v ?? false),
            title: Text('${item['text']}',
                style: TextStyle(decoration: item['done'] == true ? TextDecoration.lineThrough : null)),
          ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _text,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Add a reminder for this place'),
              onSubmitted: (_) => _add(),
            ),
          ),
          IconButton.filled(onPressed: _add, icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 8),
      ]);
}
