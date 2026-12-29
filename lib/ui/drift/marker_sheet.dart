part of 'replay_marker.dart';

Future<void> editReplayMarker(BuildContext context) async {
  final previous = ReplayStyles.current.value;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: ink,
    barrierColor: const Color(0x36000000),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (_) => const MarkerSheet(),
  );
  if (saved != true) ReplayStyles.current.value = previous;
}

class MarkerSheet extends StatefulWidget {
  const MarkerSheet({super.key});
  @override
  State<MarkerSheet> createState() => _MarkerSheetState();
}

class _MarkerSheetState extends State<MarkerSheet> {
  ReplayStyle draft = ReplayStyles.current.value.copy();
  bool writing = false, failed = false;
  void edit(void Function(ReplayStyle) update) {
    if (writing) return;
    final next = draft.copy();
    update(next);
    setState(() {
      draft = next;
      failed = false;
    });
    ReplayStyles.current.value = next;
  }

  Future<void> save() async {
    if (writing) return;
    setState(() => writing = true);
    final ok = await ReplayStyles.save(draft);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        failed = true;
        writing = false;
      });
    }
  }

  Widget title(String label) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(
      label,
      style: const TextStyle(
        color: muted,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: .8,
      ),
    ),
  );
  Widget tile(ReplayShape shape) {
    final selected = draft.shape == shape;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? const Color(0xff154444) : const Color(0xff142637),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? ice : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: InkWell(
          key: ValueKey('marker-${shape.name}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => edit((s) => s.shape = shape),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 7, 2, 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 34,
                  width: 48,
                  child: shape.model || shape == ReplayShape.hidden
                      ? Icon(
                          shapeIcon(shape),
                          color: selected ? ice : Colors.white,
                          size: 25,
                        )
                      : CustomPaint(
                          painter: ReplayGlyph(
                            ReplayStyle(
                              shape: shape,
                              pigment: draft.pigment,
                              scale: .82,
                            ),
                            Offset(24, shape == ReplayShape.pin ? 29 : 17),
                            bearing: -.89,
                          ),
                        ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    shape.title,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: selected ? ice : Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget options<T>(
    List<(T, String)> options,
    T chosen,
    void Function(ReplayStyle, T) update,
  ) => Wrap(
    spacing: 7,
    runSpacing: 3,
    children: [
      for (final (id, name) in options)
        ChoiceChip(
          selected: id == chosen,
          label: Text(name),
          showCheckmark: false,
          selectedColor: ice,
          labelStyle: TextStyle(color: id == chosen ? ink : Colors.white),
          onSelected: (_) => edit((s) => update(s, id)),
        ),
    ],
  );
  Widget slider(
    String name,
    String text,
    double v,
    double min,
    double max,
    int divisions,
    void Function(ReplayStyle, double) apply,
  ) => Row(
    children: [
      Text(name),
      Expanded(
        child: Slider(
          activeColor: ice,
          value: v,
          min: min,
          max: max,
          divisions: divisions,
          semanticFormatterCallback: (n) => n.toStringAsFixed(2),
          onChanged: (v) => edit((s) => apply(s, v)),
        ),
      ),
      SizedBox(
        width: 50,
        child: Text(
          text,
          textAlign: TextAlign.end,
          style: const TextStyle(color: ice, fontWeight: FontWeight.bold),
        ),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final shape = draft.shape;
    final symbol = !shape.model && shape != ReplayShape.hidden;
    return PopScope(
      canPop: !writing,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.min(520, MediaQuery.sizeOf(context).height * .85),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: const Color(0xff446074),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Cancel marker changes',
                      onPressed: writing
                          ? null
                          : () => Navigator.pop(context, false),
                      icon: const Icon(Icons.close),
                    ),
                    const Expanded(
                      child: Text(
                        'Replay marker',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: writing ? null : save,
                      style: FilledButton.styleFrom(
                        backgroundColor: ice,
                        foregroundColor: ink,
                      ),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ),
              if (failed)
                const Text(
                  'Could not save. Please try again.',
                  style: TextStyle(color: Colors.orange),
                ),
              Flexible(
                child: SingleChildScrollView(
                  key: const ValueKey('marker-scroll'),
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (symbol) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            height: 98,
                            child: CustomPaint(painter: _MarkerPreview(draft)),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      LayoutBuilder(
                        builder: (context, box) {
                          final count = box.maxWidth >= 540
                              ? 6
                              : box.maxWidth < 290
                              ? 3
                              : 4;
                          return Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              for (final item in ReplayShape.values)
                                SizedBox(
                                  width:
                                      (box.maxWidth - (count - 1) * 7) / count,
                                  child: tile(item),
                                ),
                            ],
                          );
                        },
                      ),
                      if (symbol) ...[
                        slider(
                          'Size',
                          '${(draft.scale * 100).round()}%',
                          draft.scale,
                          .5,
                          2,
                          30,
                          (s, v) => s.scale = v,
                        ),
                        title(
                          draft.bySpeed
                              ? 'COLOR   /   SPEED'
                              : 'COLOR   /   ${pigmentNames[draft.pigment].toUpperCase()}',
                        ),
                        LayoutBuilder(
                          builder: (context, box) {
                            final n = box.maxWidth < 310 ? 6 : 8;
                            return Wrap(
                              runSpacing: 3,
                              children: [
                                for (final (i, hex) in pigments.indexed)
                                  SizedBox(
                                    width: box.maxWidth / n,
                                    height: 44,
                                    child: Semantics(
                                      selected:
                                          !draft.bySpeed && i == draft.pigment,
                                      button: true,
                                      label: pigmentNames[i],
                                      child: InkWell(
                                        key: ValueKey('marker-color-$i'),
                                        onTap: () => edit((s) {
                                          s.pigment = i;
                                          s.bySpeed = false;
                                        }),
                                        child: Center(
                                          child: Container(
                                            width: 32,
                                            height: 32,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Color(0xff000000 | hex),
                                              border: Border.all(
                                                color:
                                                    !draft.bySpeed &&
                                                        i == draft.pigment
                                                    ? Colors.white
                                                    : Colors.white24,
                                                width:
                                                    !draft.bySpeed &&
                                                        i == draft.pigment
                                                    ? 2.5
                                                    : 1,
                                              ),
                                            ),
                                            child:
                                                !draft.bySpeed &&
                                                    i == draft.pigment
                                                ? Icon(
                                                    Icons.check,
                                                    size: 18,
                                                    color:
                                                        Color(
                                                              0xff000000 | hex,
                                                            ).computeLuminance() >
                                                            .4
                                                        ? ink
                                                        : Colors.white,
                                                  )
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Color by speed'),
                          subtitle: const Text(
                            'Red to gold to green as you speed up',
                          ),
                          value: draft.bySpeed,
                          onChanged: (v) => edit((s) => s.bySpeed = v),
                        ),
                        if (shape.directional)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Point along the route'),
                            subtitle: const Text(
                              'Off keeps the symbol facing up.',
                            ),
                            value: draft.course,
                            onChanged: (v) => edit((s) => s.course = v),
                          ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Halo'),
                          value: draft.halo,
                          onChanged: (v) => edit((s) => s.halo = v),
                        ),
                        title('OUTLINE'),
                        options(
                          [(0, 'None'), (1, 'Fine'), (2, 'Bold')],
                          draft.edge,
                          (s, i) => s.edge = i,
                        ),
                        title('REPLAY TAIL'),
                        options(
                          [
                            (TailStyle.off, 'Off'),
                            (TailStyle.fade, 'Fade'),
                            (TailStyle.dots, 'Dots'),
                          ],
                          draft.tail,
                          (s, id) => s.tail = id,
                        ),
                        if (draft.tail != TailStyle.off)
                          slider(
                            'Length',
                            '${draft.seconds} s',
                            draft.seconds.toDouble(),
                            1,
                            15,
                            14,
                            (s, n) => s.seconds = n.round(),
                          ),
                        const SizedBox(height: 8),
                        const Text(
                          'The tail uses recorded time. It stops at gaps in your track.',
                          style: TextStyle(color: muted),
                        ),
                        TextButton(
                          onPressed: () => edit((s) {
                            s.scale = 1;
                            s.pigment = 3;
                            s.bySpeed = false;
                            s.edge = 1;
                            s.halo = false;
                            s.course = true;
                            s.tail = TailStyle.off;
                            s.seconds = 6;
                          }),
                          child: const Text('Reset symbol style'),
                        ),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            shape.model
                                ? 'Uses your skier or snowboarder from Rider locker. Choose a symbol for color, size and trail controls.'
                                : 'Hide the marker but keep the route and replay controls.',
                            style: const TextStyle(color: muted, height: 1.4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkerPreview extends CustomPainter {
  final ReplayStyle style;
  _MarkerPreview(this.style);
  @override
  void paint(Canvas c, Size size) {
    final area = Offset.zero & size;
    c.drawRect(
      area,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xff244055), Color(0xff163043)],
        ).createShader(area),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white.withValues(alpha: .105)
      ..strokeWidth = 1;
    final w = size.width;
    for (int j = -5; j <= 8; j++) {
      final y = j * 15.0;
      c.drawPath(
        Path()
          ..moveTo(0, y + 8)
          ..cubicTo(w * .3, y - 67, w * .7, y + 55, w, y - 12),
        paint,
      );
    }
    final at = Offset(w * .54, style.shape == ReplayShape.pin ? 66 : 51);
    Offset point(double x) => at + Offset(x, -math.sin(x * .022) * 19);
    final p = Path()..moveTo(0, point(-at.dx).dy);
    for (double x = -at.dx; x < w; x += 2) {
      final v = point(x);
      p.lineTo(v.dx, v.dy);
    }
    c.drawPath(
      p,
      paint
        ..strokeWidth = 3
        ..color = const Color(0x88d2f2ff),
    );
    ReplayGlyph(
      style,
      at,
      bearing: -.40,
      velocity: 10,
      tail: [for (int i = 0; i <= style.seconds; i++) point(-i * 10.0)],
    ).paint(c, size);
  }

  @override
  bool shouldRepaint(_MarkerPreview old) => style != old.style;
}
