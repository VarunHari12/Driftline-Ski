// Part of the inspection UI. The preview is a draft until Save is pressed.
part of 'inspect3d.dart';

class RiderLocker extends StatefulWidget {
  const RiderLocker({super.key});
  @override
  State<RiderLocker> createState() => _RiderLockerState();
}

class _RiderLockerState extends State<RiderLocker>
    with SingleTickerProviderStateMixin {
  late final AnimationController loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();
  SkiKit kit = Locker.worn.value.copy();
  final slots = Locker.slots.map((s) => s?.copy()).toList();
  int tab = 0, piece = 0;
  double angle = 1.03, elevation = .22;
  bool chair = false, saving = false;
  final undo = <SkiKit>[];
  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }

  void remember() {
    if (undo.length > 30) undo.removeAt(0);
    undo.add(kit.copy());
  }

  void edit(VoidCallback callback) => setState(() {
    remember();
    callback();
  });
  Future<void> save() async {
    setState(() => saving = true);
    final ok = await Locker.save(kit, slots);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save on this phone.')),
      );
    }
  }

  void shuffle() => edit(() {
    final r = math.Random();
    kit.colors = List.generate(
      gearLabels.length,
      (_) => r.nextInt(pigments.length),
    );
    kit.pattern = r.nextInt(4);
    kit.cam = r.nextBool();
    kit.scarf = r.nextBool();
    kit.pack = r.nextBool();
  });
  Widget sport() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
    child: SizedBox(
      width: double.infinity,
      child: SegmentedButton<bool>(
        key: const ValueKey('sport'),
        showSelectedIcon: false,
        style: SegmentedButton.styleFrom(
          foregroundColor: Colors.white,
          selectedForegroundColor: ink,
          selectedBackgroundColor: ice,
        ),
        segments: const [
          ButtonSegment(
            value: false,
            icon: Icon(Icons.downhill_skiing),
            label: Text('Skier'),
          ),
          ButtonSegment(
            value: true,
            icon: Icon(Icons.snowboarding),
            label: Text('Snowboarder'),
          ),
        ],
        selected: {kit.board},
        onSelectionChanged: (v) => edit(() => kit.board = v.first),
      ),
    ),
  );
  Widget label(String text) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 7),
    child: Text(
      text,
      style: const TextStyle(
        color: muted,
        fontSize: 12,
        letterSpacing: 1.2,
        fontWeight: FontWeight.bold,
      ),
    ),
  );
  Widget chip(String text, bool selected, VoidCallback onTap, {Color? color}) =>
      ChoiceChip(
        showCheckmark: false,
        label: Text(text),
        selected: selected,
        selectedColor: ice,
        labelStyle: TextStyle(
          color: selected ? ink : Colors.white,
          fontWeight: FontWeight.w600,
        ),
        avatar: color == null
            ? null
            : CircleAvatar(radius: 9, backgroundColor: color),
        onSelected: (_) => onTap(),
      );
  Widget line(List<Widget> items) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(spacing: 7, children: items),
  );
  Widget options(
    List<String> names,
    int selected,
    ValueChanged<int> onChange,
  ) => Wrap(
    spacing: 6,
    children: [
      for (int i = 0; i < names.length; i++)
        chip(names[i], selected == i, () => edit(() => onChange(i))),
    ],
  );
  Widget sizeBar(
    String text,
    double value,
    double low,
    double high,
    ValueChanged<double> onChange,
  ) => Row(
    children: [
      SizedBox(width: 82, child: Text(text)),
      Expanded(
        child: Slider(
          activeColor: ice,
          value: value,
          min: low,
          max: high,
          divisions: ((high - low) * 20).round(),
          onChangeStart: (_) => remember(),
          onChanged: (v) => setState(() => onChange(v)),
        ),
      ),
      SizedBox(
        width: 46,
        child: Text(
          '${(value * 100).round()}%',
          style: const TextStyle(color: ice),
        ),
      ),
    ],
  );
  Widget editor() => Column(
    children: [
      sport(),
      line([
        for (final (i, t) in ['Outfit', 'Rider', 'Gear', 'Saved'].indexed)
          TextButton(
            onPressed: () => setState(() => tab = i),
            child: Text(
              t,
              style: TextStyle(
                fontSize: 16,
                color: tab == i ? ice : muted,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
      ]),
      Expanded(
        child: ListView(
          key: ValueKey('kit-$tab'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            if (tab == 0) ...[
              label('COLOR SETS'),
              line([
                for (final item in outfits.entries)
                  chip(
                    item.key,
                    listEquals(item.value, kit.colors),
                    () => edit(() => kit.colors = List.of(item.value)),
                    color: Color(0xff000000 | pigments[item.value.first]),
                  ),
              ]),
              label(
                'EDIT   /   ${kit.gear(piece).toUpperCase()}   •   ${pigmentNames[kit.colors[piece]].toUpperCase()}',
              ),
              line([
                for (int i = 0; i < gearLabels.length; i++)
                  chip(
                    kit.gear(i),
                    i == piece,
                    () => setState(() => piece = i),
                    color: Color(0xff000000 | kit.rgb(i)),
                  ),
              ]),
              LayoutBuilder(
                builder: (context, box) {
                  final w = math.min(54.0, box.maxWidth / 8);
                  return Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      for (int i = 0; i < pigments.length; i++)
                        IconButton(
                          tooltip: pigmentNames[i],
                          constraints: BoxConstraints.tightFor(
                            width: w,
                            height: w,
                          ),
                          padding: const EdgeInsets.all(4),
                          onPressed: () => edit(() => kit.colors[piece] = i),
                          icon: Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xff000000 | pigments[i]),
                              border: Border.all(
                                color: kit.colors[piece] == i
                                    ? Colors.white
                                    : Colors.white24,
                                width: kit.colors[piece] == i ? 2.5 : 1,
                              ),
                            ),
                            child: kit.colors[piece] == i
                                ? const Center(
                                    child: Icon(
                                      Icons.check,
                                      color: Colors.white,
                                      shadows: [Shadow(blurRadius: 4)],
                                    ),
                                  )
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
              label('JACKET'),
              options(
                ['Alpine', 'Solid', 'Blocks', 'Stripes'],
                kit.pattern,
                (i) => kit.pattern = i,
              ),
            ] else if (tab == 1) ...[
              label('MAP & REPLAY SIZE'),
              options(
                ['Small', 'Medium', 'Large'],
                kit.scalePreset,
                (i) => kit.scalePreset = i,
              ),
              sizeBar('Fine tune', kit.size, .55, 1.55, (v) => kit.size = v),
              label('GENDER   /   PRIVATE'),
              options(['Unset', 'Woman', 'Man', 'Nonbinary'], kit.identity, (
                i,
              ) {
                kit.identity = i;
                kit.cut = i == 3 ? 0 : i;
              }),
              label('FIT   /   INDEPENDENT OF GENDER'),
              options(
                ['Classic', 'Shaped', 'Broad', 'Boxy'],
                kit.cut,
                (i) => kit.cut = i,
              ),

              sizeBar('Height', kit.stature, .85, 1.15, (v) => kit.stature = v),
              sizeBar('Build', kit.build, .8, 1.25, (v) => kit.build = v),
              label('HAIR'),
              options(
                ['Tucked', 'Ponytail', 'Braids', 'Short'],
                kit.hair,
                (i) => kit.hair = i,
              ),
              const Text(
                'Marker size affects the map and replay, not GPS or this fitting view.',
                style: TextStyle(color: muted),
              ),
            ] else if (tab == 2) ...[
              label('EQUIPMENT'),
              if (kit.board) ...[
                sizeBar(
                  'Board',
                  kit.boardLength,
                  .85,
                  1.15,
                  (v) => kit.boardLength = v,
                ),
                label('STANCE'),
                options(
                  ['Regular', 'Goofy'],
                  kit.goofy ? 1 : 0,
                  (i) => kit.goofy = i == 1,
                ),
              ] else
                sizeBar(
                  'Ski length',
                  kit.length,
                  .8,
                  1.15,
                  (v) => kit.length = v,
                ),
              label('FOOTWEAR'),
              options(
                ['Boots', 'Sandals'],
                kit.sandals ? 1 : 0,
                (i) => kit.sandals = i == 1,
              ),
              for (final item in <(String, bool, ValueChanged<bool>)>[
                if (!kit.board) ('Ski poles', kit.poles, (v) => kit.poles = v),
                ('Backpack', kit.pack, (v) => kit.pack = v),
                ('Helmet camera', kit.cam, (v) => kit.cam = v),
                ('Scarf', kit.scarf, (v) => kit.scarf = v),
              ])
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(item.$1),
                  value: item.$2,
                  onChanged: (v) => edit(() => item.$3(v)),
                ),
              const Text(
                'Skis and board keep separate settings. Sandals and the camera are only for looks.',
                style: TextStyle(color: muted),
              ),
            ] else ...[
              label('THREE LOCAL LOOKS'),
              const Text(
                'Store your current look or wear a previous one. Save applies changes on this phone.',
                style: TextStyle(color: muted),
              ),
              for (int i = 0; i < slots.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Look ${i + 1}'),
                  subtitle: slots[i] == null
                      ? const Text('Empty')
                      : Row(
                          children: [
                            for (int j = 0; j < 5; j++)
                              CircleAvatar(
                                radius: 9,
                                backgroundColor: Color(
                                  slots[i]!.rgb(j) | 0xff000000,
                                ),
                              ),
                          ],
                        ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: slots[i] == null
                            ? null
                            : () => edit(() => kit = slots[i]!.copy()),
                        child: const Text('Wear'),
                      ),
                      TextButton(
                        onPressed: () => setState(() => slots[i] = kit.copy()),
                        child: Text(slots[i] == null ? 'Store' : 'Replace'),
                      ),
                    ],
                  ),
                ),
              TextButton.icon(
                onPressed: () => edit(() => kit = SkiKit()),
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset to original'),
              ),
            ],
          ],
        ),
      ),
    ],
  );
  Widget stage() => Container(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        colors: [Color(0xff395977), Color(0xff11273d)],
        radius: .85,
      ),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) => setState(() {
            angle += d.delta.dx * .014;
            elevation = (elevation - d.delta.dy * .006).clamp(.03, 1.28);
          }),
          child: AnimatedBuilder(
            animation: loop,
            builder: (_, _) => CustomPaint(
              painter: InspectionPainter(
                SkiPose(
                  azimuth: angle,
                  elevation: elevation,
                  phase: loop.value * math.pi * 2,
                  chair: chair,
                  speed: chair ? 0 : 11,
                ),
                kit: kit,
              ),
            ),
          ),
        ),
        Positioned(
          top: 6,
          left: 8,
          child: IconButton(
            tooltip: 'Spin around',
            onPressed: () => setState(() => angle += math.pi),
            icon: const Icon(Icons.threed_rotation, color: Colors.white),
          ),
        ),
        Positioned(
          bottom: 6,
          left: 8,
          child: IconButton(
            tooltip: 'Toggle movement',
            onPressed: () => setState(() {
              if (loop.isAnimating) {
                loop.stop();
              } else {
                loop.repeat();
              }
            }),
            icon: Icon(
              loop.isAnimating ? Icons.pause : Icons.play_arrow,
              color: Colors.white,
            ),
          ),
        ),
        Positioned(
          bottom: 6,
          right: 8,
          child: IconButton(
            tooltip: 'Change pose',
            onPressed: () => setState(() => chair = !chair),
            icon: Icon(
              chair
                  ? (kit.board ? Icons.snowboarding : Icons.downhill_skiing)
                  : Icons.airline_seat_recline_normal,
              color: Colors.white,
            ),
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ink,
    appBar: AppBar(
      title: const Text('Locker'),
      backgroundColor: ink,
      actions: [
        IconButton(
          tooltip: 'Undo',
          onPressed: undo.isEmpty
              ? null
              : () => setState(() => kit = undo.removeLast()),
          icon: const Icon(Icons.undo),
        ),
        IconButton(
          tooltip: 'Shuffle outfit',
          onPressed: shuffle,
          icon: const Icon(Icons.shuffle),
        ),
        TextButton(
          onPressed: saving ? null : save,
          child: const Text(
            'Save',
            style: TextStyle(color: ice, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: saving,
        child: LayoutBuilder(
          builder: (_, b) => Flex(
            direction: b.maxWidth > b.maxHeight
                ? Axis.horizontal
                : Axis.vertical,
            children: [
              Expanded(flex: 44, child: stage()),
              Expanded(flex: 56, child: editor()),
            ],
          ),
        ),
      ),
    ),
  );
}
