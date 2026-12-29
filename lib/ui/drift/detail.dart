// Driftline • local per-mountain map downloads.
part of 'hub.dart';

extension on _DriftHubState {
  Future<void> mapDetail(Relief current) async {
    stop();
    final r = current.region!;
    Relief? next;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      useSafeArea: true,
      backgroundColor: ink,
      builder: (_) => _Details(current, (a) => next = a),
    );
    final fresh = next;
    if (fresh == null) return;
    if (!mounted || loaded != current) {
      fresh.release();
      return;
    }
    change(() {
      loaded = fresh;
      land = Future.value(fresh);
      choice = null;
      camera = null;
      if (mode == Surface.satellite && fresh.aerial == null) {
        mode = Surface.snow;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (loaded?.region == r || !mounted) current.release();
    });
  }
}

class _Details extends StatefulWidget {
  final Relief initial;
  final ValueChanged<Relief> replace;
  const _Details(this.initial, this.replace);
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  late Relief a = widget.initial;
  Region get r => a.region!;
  CancelClient? client;
  bool busy = false, partial = false;
  String status = '';
  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    try {
      final disk = await DetailStore.local();
      if (mounted) setState(() => partial = disk.hasAny(r));
    } catch (_) {}
  }

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  Future<void> run(bool remove) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = remove ? 'Removing saved layers…' : 'Connecting to USGS…';
    });
    final session = CancelClient();
    client = session;
    try {
      final disk = await DetailStore.local();
      if (remove) {
        await disk.remove(r);
      } else {
        await disk.download(r, session, (step) {
          if (mounted && !session.stopped) setState(() => status = step);
        });
      }
      if (!mounted) return;
      client = null;
      setState(() => status = 'Preparing terrain…');
      final fresh = await atlasPack(r);
      if (!mounted) {
        fresh.release();
        return;
      }
      if (a != widget.initial) a.release();
      a = fresh;
      widget.replace(a);
      partial = disk.hasAny(r);
      final done =
          r.canada || (!canAddPhoto(r) || a.detailPhoto) && a.detailElevation;
      status = remove
          ? 'Built-in map restored.'
          : done
          ? 'Ready offline.'
          : session.stopped
          ? 'Stopped. Completed files kept.'
          : 'Some data was unavailable. Retry on Wi-Fi. Completed files stay on this phone.';
    } catch (_) {
      status = 'Could not update the map. Check free space and retry.';
    } finally {
      session.close();
      client = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done =
        r.canada || (!canAddPhoto(r) || a.detailPhoto) && a.detailElevation;
    final photo = a.aerial;
    final missing = canAddPhoto(r) && !a.detailPhoto;
    return PopScope(
      canPop: !busy,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Offline detail',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                '${r.name}  /  ${r.states.join(' · ')}',
                style: const TextStyle(color: ice, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 18),
              Text(
                'Terrain   ·   ${a.detailElevation ? 'Saved' : 'Built in'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                '${a.n} × ${a.n} grid   /   ${a.spacing.toStringAsFixed(1)} m spacing',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 14),
              Text(
                'Aerial   ·   ${photo == null
                    ? (missing ? 'Not saved' : 'Unavailable')
                    : a.detailPhoto
                    ? 'Saved'
                    : 'Built in'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                photo == null
                    ? (missing
                          ? (LocalOnly.active?'No local image': '${2 * tileSize(r)} × ${2 * tileSize(r)} px available to request')
                          : 'No aerial imagery for this region')
                    : '${photo.width} × ${photo.height} px   /   historical, not live',
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
              Text(
                LocalOnly.active?'Bundled and previously saved layers only. No new downloads. Removing a layer cannot be undone in this edition.':done
                    ? 'Saved layers open automatically without signal.'
                    : 'On Wi-Fi, keep this open for a few minutes. Allow 40 MB free. Requests ${missing ? 'aerial photos and ' : ''}USGS elevation up to 2,001 × 2,001 where available.',
                style: const TextStyle(height: 1.4),
              ),
              const SizedBox(height: 10),
              Text(
                r.canada
                    ? 'Canadian terrain and mapped lines are included offline. Grid spacing is not survey accuracy.'
                    : 'Source detail varies. Grid spacing isn’t accuracy. Don’t use these layers to rule out cliffs or hazards.',
                style: const TextStyle(color: muted, fontSize: 13, height: 1.4),
              ),
              if (status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 15),
                  child: Text(status, style: const TextStyle(color: ice)),
                ),
              const SizedBox(height: 16),
              if (busy) ...[
                const LinearProgressIndicator(),
                if (client != null)
                  TextButton(
                    onPressed: () {
                      client?.close();
                      setState(() => status = 'Stopping…');
                    },
                    child: const Text('Stop download'),
                  ),
              ] else ...[
                if (!LocalOnly.active && !done)
                  FilledButton.icon(
                    onPressed: () => run(false),
                    icon: const Icon(Icons.download_outlined),
                    label: Text(
                      partial || status.isNotEmpty
                          ? 'Retry missing layers'
                          : 'Download HD',
                    ),
                  ),
                if (partial || a.detailPhoto || a.detailElevation)
                  TextButton(
                    onPressed: () => run(true),
                    child: const Text('Remove downloads'),
                  ),
                if (status.isNotEmpty || done)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Back to map'),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
