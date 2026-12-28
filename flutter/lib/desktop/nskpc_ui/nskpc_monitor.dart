import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'nskpc_sysinfo.dart';
import 'nskpc_theme.dart';

/// Сбор истории CPU/RAM/диска за сеанс. Живёт вместе с RemotePage,
/// поэтому сворачивание панели инструментов не прерывает графики.
class NskpcMonitor {
  NskpcMonitor._(this.peerId, this.ffi);

  static final Map<String, NskpcMonitor> _all = {};
  static NskpcMonitor? of(String peerId) => _all[peerId];

  // 12 часов при опросе раз в 2 секунды.
  static const int _maxSamples = 21600;

  final String peerId;
  final FFI ffi;
  final List<NskpcTelemetrySample> history = [];
  final RxInt revision = 0.obs;
  final RxBool open = false.obs;
  Offset? position;
  double width = 380, height = 418;
  int rangeSec = 60; // 0 = весь сеанс

  Timer? _timer;
  final RxList<List<dynamic>> processes = <List<dynamic>>[].obs;
  int tab = 0; // 0 графики, 1 процессы
  int sortColumn = 3; // 2 ЦП, 3 память, 4 ввод-вывод

  void updateProcesses(String raw) {
    try {
      processes.value = (json.decode(raw) as List).cast<List<dynamic>>();
    } catch (_) {}
  }

  void send(String request) {
    bind.sessionPeerOption(
        sessionId: ffi.sessionId, name: 'nskpc-custom-req', value: request);
  }
  Worker? _worker;

  static void start(String peerId, FFI ffi) {
    stop(peerId);
    final m = NskpcMonitor._(peerId, ffi);
    _all[peerId] = m;
    m._worker = ever<NskpcTelemetrySample?>(
        NskpcSysInfoStore.telemetryFor(peerId), (s) {
      if (s == null) return;
      m.history.add(s);
      if (m.history.length > _maxSamples) m.history.removeAt(0);
      m.revision.value++;
    });
    m._timer = Timer.periodic(const Duration(seconds: 2), (_) => m._poll());
  }

  static void stop(String peerId) {
    final m = _all.remove(peerId);
    if (m == null) return;
    m._timer?.cancel();
    m._worker?.dispose();
    NskpcSysInfoStore.clearTelemetry(peerId);
  }

  void _poll() {
    final pi = ffi.ffiModel.pi;
    if (pi.isSet.value && pi.supportsNskpcTelemetry) {
      NskpcSysInfoStore.requestTelemetry(ffi.sessionId);
      if (open.value && tab == 1) send('nskpc:procs_req');
    }
  }
}

/// Плавающее окно с графиками поверх удалённого экрана.
class NskpcMonitorPanel extends StatefulWidget {
  final String peerId;
  const NskpcMonitorPanel({Key? key, required this.peerId}) : super(key: key);

  @override
  State<NskpcMonitorPanel> createState() => _NskpcMonitorPanelState();
}

class _NskpcMonitorPanelState extends State<NskpcMonitorPanel> {
  static const double _minW = 340, _minH = 300;
  double _chartH = 72;
  int? _confirmPid;

  @override
  Widget build(BuildContext context) {
    final m = NskpcMonitor.of(widget.peerId);
    if (m == null) return const SizedBox.shrink();
    return Obx(() {
      if (!m.open.value) return const SizedBox.shrink();
      return LayoutBuilder(builder: (context, box) {
        final w = m.width.clamp(_minW, math.max(_minW, box.maxWidth)).toDouble();
        final h = m.height.clamp(_minH, math.max(_minH, box.maxHeight)).toDouble();
        _chartH = math.max(40.0, (h - 210) / 3);
        final maxX = math.max(0.0, box.maxWidth - w);
        final maxY = math.max(0.0, box.maxHeight - h);
        final p = m.position ?? Offset(maxX - 16, 72);
        final pos = Offset(p.dx.clamp(0.0, maxX), p.dy.clamp(0.0, maxY));
        return Stack(children: [
          Positioned(
            left: pos.dx,
            top: pos.dy,
            width: w,
            height: h,
            child: MouseRegion(
              cursor: SystemMouseCursors.basic,
              child: _card(context, m, pos, Offset(maxX, maxY), Size(box.maxWidth, box.maxHeight)),
            ),
          ),
        ]);
      });
    });
  }

  Widget _card(BuildContext context, NskpcMonitor m, Offset pos, Offset limit,
      Size box) {
    final hint = Theme.of(context).colorScheme.onSurface.withOpacity(0.45);
    return Stack(fit: StackFit.expand, children: [
      _cardBody(context, m, pos, limit),
      Positioned(
        right: 2,
        bottom: 2,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeDownRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => setState(() {
              m.width = (m.width + d.delta.dx)
                  .clamp(_minW, math.max(_minW, box.width - pos.dx))
                  .toDouble();
              m.height = (m.height + d.delta.dy)
                  .clamp(_minH, math.max(_minH, box.height - pos.dy))
                  .toDouble();
            }),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.south_east_rounded, size: 14, color: hint),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _cardBody(BuildContext context, NskpcMonitor m, Offset pos, Offset limit) {
    final theme = Theme.of(context);
    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(12),
      color: theme.dialogBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Column(children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (d) => setState(() {
              final next = (m.position ?? pos) + d.delta;
              m.position = Offset(next.dx.clamp(0.0, limit.dx),
                  next.dy.clamp(0.0, limit.dy));
            }),
            child: Row(children: [
              for (final t in const ['Графики', 'Процессы'])
                TextButton(
                  onPressed: () => setState(() {
                    m.tab = t == 'Графики' ? 0 : 1;
                    if (m.tab == 1) m.send('nskpc:procs_req');
                  }),
                  child: Text(t,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: (m.tab == 0) == (t == 'Графики')
                              ? FontWeight.w800
                              : FontWeight.w400)),
                ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Закрыть',
                onPressed: () => m.open.value = false,
              ),
            ]),
          ),
          if (m.tab == 1) _processes(m),
          if (m.tab == 0) Row(children: [
            for (final r in const [
              [60, '1 мин'],
              [300, '5 мин'],
              [0, 'Весь сеанс'],
            ])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(r[1] as String,
                      style: const TextStyle(fontSize: 11)),
                  selected: m.rangeSec == r[0],
                  onSelected: (_) => setState(() => m.rangeSec = r[0] as int),
                ),
              ),
          ]),
          if (m.tab == 0) Obx(() {
            final _ = m.revision.value;
            final data = _visible(m);
            return Column(children: [
              _chart(context, m, data, 'Процессор', NskpcColors.bluePrimary,
                  (s) => s.cpu),
              _chart(context, m, data, 'Память', NskpcColors.purplePrimary,
                  (s) => s.ram),
              _chart(context, m, data, 'Активность диска',
                  NskpcColors.statusReady, (s) => s.hdd),
            ]);
          }),
        ]),
      ),
    );
  }

  Widget _processes(NskpcMonitor m) {
    Widget head(String title, int column, double width) => InkWell(
          onTap: () => setState(() => m.sortColumn = column),
          child: SizedBox(
            width: width,
            child: Text(m.sortColumn == column ? '$title ▼' : title,
                textAlign: TextAlign.right,
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        );
    Widget cell(String text, double width) => SizedBox(
        width: width,
        child: Text(text,
            textAlign: TextAlign.right, style: const TextStyle(fontSize: 11)));

    return Expanded(child: Column(children: [
        Row(children: [
          const Expanded(
              child: Text('Процесс',
                  style:
                      TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
          head('ЦП %', 2, 52),
          head('МБ', 3, 62),
          head('КБ/с', 4, 62),
          const SizedBox(width: 62),
        ]),
        const Divider(height: 8),
        Expanded(
          child: Obx(() {
            if (m.processes.isEmpty) {
              return const Center(
                  child: Text(
                      'Ждём список. Если он не появится,\nобновите программу на удалённом ПК.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12)));
            }
            final rows = m.processes.toList()
              ..sort((a, b) =>
                  (b[m.sortColumn] as num).compareTo(a[m.sortColumn] as num));
            return ListView.builder(
              itemCount: rows.length,
              itemExtent: 26,
              itemBuilder: (_, i) {
                final p = rows[i];
                final pid = p[0] as int;
                final confirm = _confirmPid == pid;
                return Row(children: [
                  Expanded(
                      child: Text('${p[1]}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5))),
                  cell((p[2] as num).toStringAsFixed(1), 52),
                  cell('${p[3]}', 62),
                  cell('${p[4]}', 62),
                  SizedBox(
                    width: 62,
                    child: p[5] == true || !m.ffi.ffiModel.keyboard
                        ? null
                        : TextButton(
                            onPressed: () => setState(() {
                              if (confirm) {
                                m.send('nskpc:kill:$pid:${p[1]}');
                                _confirmPid = null;
                              } else {
                                _confirmPid = pid;
                              }
                            }),
                            child: Text(confirm ? 'Точно?' : 'Снять',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: confirm
                                        ? NskpcColors.statusError
                                        : null)),
                          ),
                  ),
                ]);
              },
            );
          }),
        ),
      ]),
    );
  }

  List<NskpcTelemetrySample> _visible(NskpcMonitor m) {
    if (m.rangeSec == 0 || m.history.isEmpty) return m.history;
    final from =
        m.history.last.updatedAt.subtract(Duration(seconds: m.rangeSec));
    var i = m.history.length;
    while (i > 0 && m.history[i - 1].updatedAt.isAfter(from)) {
      i--;
    }
    return m.history.sublist(i);
  }

  Widget _chart(
      BuildContext context,
      NskpcMonitor m,
      List<NskpcTelemetrySample> data,
      String title,
      Color color,
      int Function(NskpcTelemetrySample) value) {
    var sum = 0, peak = 0;
    for (final s in data) {
      sum += value(s);
      peak = math.max(peak, value(s));
    }
    var summary = 'ждём данные';
    if (data.isNotEmpty) {
      summary = 'сейчас ${value(data.last)}%, '
          'среднее ${(sum / data.length).round()}%, пик $peak%';
    }
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const Spacer(),
          Text(summary,
              style:
                  TextStyle(fontSize: 11, color: onSurface.withOpacity(0.65))),
        ]),
        const SizedBox(height: 4),
        SizedBox(
          height: _chartH,
          child: CustomPaint(
            painter: _ChartPainter(data, value, color,
                onSurface.withOpacity(0.1), m.rangeSec, m.revision.value),
          ),
        ),
      ]),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.data, this.value, this.color, this.grid, this.rangeSec,
      this.revision);

  final List<NskpcTelemetrySample> data;
  final int Function(NskpcTelemetrySample) value;
  final Color color;
  final Color grid;
  final int rangeSec;
  final int revision;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (data.isEmpty) return;

    final end = data.last.updatedAt;
    final spanMs = rangeSec > 0
        ? rangeSec * 1000
        : math.max(
            60000, end.difference(data.first.updatedAt).inMilliseconds);

    // Не больше одной точки на пиксель; берём максимум, чтобы не терять пики.
    final segments = <List<Offset>>[];
    DateTime? prev;
    for (final s in data) {
      final age = end.difference(s.updatedAt).inMilliseconds;
      final x = (size.width * (1 - age / spanMs)).floorToDouble();
      final y = size.height * (1 - value(s) / 100);
      // Пауза в данных (обрыв связи) показывается разрывом линии.
      if (prev == null || s.updatedAt.difference(prev).inSeconds > 6) {
        segments.add([]);
      }
      prev = s.updatedAt;
      final seg = segments.last;
      if (seg.isNotEmpty && seg.last.dx == x) {
        seg.last = Offset(x, math.min(seg.last.dy, y));
      } else {
        seg.add(Offset(x, y));
      }
    }

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final fill = Paint()..color = color.withOpacity(0.16);
    canvas.clipRect(Offset.zero & size);
    for (final seg in segments) {
      final path = Path()..moveTo(seg.first.dx, seg.first.dy);
      for (final o in seg.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      final area = Path.from(path)
        ..lineTo(seg.last.dx, size.height)
        ..lineTo(seg.first.dx, size.height)
        ..close();
      canvas.drawPath(area, fill);
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.revision != revision ||
      old.rangeSec != rangeSec ||
      old.grid != grid;
}
