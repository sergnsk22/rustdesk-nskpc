import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'nskpc_sysinfo.dart';
import 'nskpc_theme.dart';

/// Что показывать в окне монитора. Хранится в локальных настройках приложения
/// и общая для всех сеансов.
class NskpcMonitorConfig {
  NskpcMonitorConfig._();

  static const String _key = 'nskpc-monitor-cfg';
  static final NskpcMonitorConfig instance = NskpcMonitorConfig._().._load();

  static const Map<String, String> chartNames = {
    'cpu': 'Процессор',
    'ram': 'Память',
    'disk': 'Активность диска',
    'net': 'Сеть',
  };
  static const Map<String, String> colNames = {
    'cpu': 'ЦП %',
    'mem': 'Память (МБ)',
    'disk': 'Диск (КБ/с)',
  };

  final Set<String> charts = {'cpu', 'ram', 'disk', 'net'};
  final Set<String> cols = {'cpu', 'mem', 'disk'};

  /// Имя сетевого адаптера для графика. Пустая строка: все адаптеры вместе.
  String nic = '';

  void _load() {
    try {
      final raw = bind.mainGetLocalOption(key: _key);
      if (raw.isEmpty) return;
      final j = json.decode(raw) as Map<String, dynamic>;
      final c = j['charts'];
      if (c is List) {
        charts
          ..clear()
          ..addAll(c.whereType<String>().where(chartNames.containsKey));
      }
      final k = j['cols'];
      if (k is List) {
        cols
          ..clear()
          ..addAll(k.whereType<String>().where(colNames.containsKey));
      }
      final n = j['nic'];
      if (n is String) nic = n;
    } catch (_) {}
  }

  void save() {
    try {
      bind.mainSetLocalOption(
          key: _key,
          value: json.encode({
            'charts': charts.toList(),
            'cols': cols.toList(),
            'nic': nic,
          }));
    } catch (_) {}
  }
}

class _NetSample {
  const _NetSample(this.at, this.rx, this.tx);
  final DateTime at;
  final double rx; // принято, байт/с
  final double tx; // отправлено, байт/с
}

String _rate(double bytesPerSec) {
  if (bytesPerSec >= 1048576) {
    return '${(bytesPerSec / 1048576).toStringAsFixed(1)} МБ/с';
  }
  if (bytesPerSec >= 1024) {
    return '${(bytesPerSec / 1024).toStringAsFixed(0)} КБ/с';
  }
  return '${bytesPerSec.toStringAsFixed(0)} Б/с';
}

List<T> _slice<T>(List<T> all, DateTime Function(T) at, int rangeSec) {
  if (rangeSec == 0 || all.isEmpty) return all;
  final from = at(all.last).subtract(Duration(seconds: rangeSec));
  var i = all.length;
  while (i > 0 && at(all[i - 1]).isAfter(from)) {
    i--;
  }
  return all.sublist(i);
}

/// Сбор истории CPU/RAM/диска/сети за сеанс. Живёт вместе с RemotePage,
/// поэтому сворачивание панели инструментов не прерывает графики.
class NskpcMonitor {
  NskpcMonitor._(this.peerId, this.ffi);

  static final Map<String, NskpcMonitor> _all = {};
  static NskpcMonitor? of(String peerId) => _all[peerId];

  // 12 часов при опросе раз в 2 секунды.
  static const int _maxSamples = 21600;

  /// Ключ в netHistory для суммы по всем адаптерам.
  static const String allNics = '';

  final String peerId;
  final FFI ffi;
  final List<NskpcTelemetrySample> history = [];
  final Map<String, List<_NetSample>> netHistory = {};
  final RxInt revision = 0.obs;
  final RxBool open = false.obs;
  Offset? position;
  double width = 420, height = 500;
  int rangeSec = 60; // 0 = весь сеанс

  Timer? _timer;
  final RxList<List<dynamic>> processes = <List<dynamic>>[].obs;
  int tab = 0; // 0 графики, 1 процессы, 2 вид
  int sortColumn = 3; // 2 ЦП, 3 память, 4 ввод-вывод

  List<String> get nics =>
      (netHistory.keys.where((k) => k != allNics).toList()..sort());

  void updateProcesses(String raw) {
    try {
      processes.value = (json.decode(raw) as List).cast<List<dynamic>>();
    } catch (e) {
      debugPrint('nskpc procs: $e');
    }
  }

  /// Ответ хоста: [[имя адаптера, принято Б/с, отправлено Б/с], ...].
  void updateNet(String raw) {
    try {
      final now = DateTime.now();
      var sumRx = 0.0, sumTx = 0.0;
      for (final e in (json.decode(raw) as List)) {
        final row = e as List;
        final rx = (row[1] as num).toDouble();
        final tx = (row[2] as num).toDouble();
        sumRx += rx;
        sumTx += tx;
        _addNet(row[0] as String, _NetSample(now, rx, tx));
      }
      _addNet(allNics, _NetSample(now, sumRx, sumTx));
      revision.value++;
    } catch (e) {
      debugPrint('nskpc net: $e');
    }
  }

  void _addNet(String name, _NetSample s) {
    final h = netHistory.putIfAbsent(name, () => []);
    h.add(s);
    if (h.length > _maxSamples) h.removeAt(0);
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
      if (NskpcMonitorConfig.instance.charts.contains('net')) {
        send('nskpc:net_req');
      }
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
  static const double _minW = 380, _minH = 300;
  double _chartH = 72;
  int? _confirmPid;

  @override
  Widget build(BuildContext context) {
    final m = NskpcMonitor.of(widget.peerId);
    if (m == null) return const SizedBox.shrink();
    return Obx(() {
      if (!m.open.value) return const SizedBox.shrink();
      return LayoutBuilder(builder: (context, box) {
        final w =
            m.width.clamp(_minW, math.max(_minW, box.maxWidth)).toDouble();
        final h =
            m.height.clamp(_minH, math.max(_minH, box.maxHeight)).toDouble();
        final n = math.max(1, NskpcMonitorConfig.instance.charts.length);
        _chartH = math.max(40.0, (h - 114 - 32.0 * n) / n);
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
              child: _card(context, m, pos, Offset(maxX, maxY),
                  Size(box.maxWidth, box.maxHeight)),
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

  Widget _cardBody(
      BuildContext context, NskpcMonitor m, Offset pos, Offset limit) {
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
              for (final t in const [
                [0, 'Графики'],
                [1, 'Процессы'],
                [2, 'Вид'],
              ])
                TextButton(
                  onPressed: () => setState(() {
                    m.tab = t[0] as int;
                    if (m.tab == 1) m.send('nskpc:procs_req');
                  }),
                  child: Text(t[1] as String,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: m.tab == t[0]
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
          if (m.tab == 0) _charts(context, m),
          if (m.tab == 1) _processes(m),
          if (m.tab == 2) _settings(m),
        ]),
      ),
    );
  }

  Widget _charts(BuildContext context, NskpcMonitor m) {
    final cfg = NskpcMonitorConfig.instance;
    return Expanded(
      child: Column(children: [
        Row(children: [
          for (final r in const [
            [60, '1 мин'],
            [300, '5 мин'],
            [0, 'Весь сеанс'],
          ])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label:
                    Text(r[1] as String, style: const TextStyle(fontSize: 11)),
                selected: m.rangeSec == r[0],
                onSelected: (_) => setState(() => m.rangeSec = r[0] as int),
              ),
            ),
        ]),
        Expanded(
          child: SingleChildScrollView(
            child: Obx(() {
              final _ = m.revision.value;
              final data = _slice<NskpcTelemetrySample>(
                  m.history, (s) => s.updatedAt, m.rangeSec);
              final items = <Widget>[
                if (cfg.charts.contains('cpu'))
                  _chart(context, m, data, 'Процессор',
                      NskpcColors.bluePrimary, (s) => s.cpu),
                if (cfg.charts.contains('ram'))
                  _chart(context, m, data, 'Память',
                      NskpcColors.purplePrimary, (s) => s.ram),
                if (cfg.charts.contains('disk'))
                  _chart(context, m, data, 'Активность диска',
                      NskpcColors.statusReady, (s) => s.hdd),
                if (cfg.charts.contains('net')) _netChart(context, m),
              ];
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: Center(
                    child: Text(
                        'Все графики выключены.\nВключите их на вкладке «Вид».',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12)),
                  ),
                );
              }
              return Column(children: items);
            }),
          ),
        ),
      ]),
    );
  }

  Widget _settings(NskpcMonitor m) {
    final cfg = NskpcMonitorConfig.instance;
    Widget title(String t) => Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Text(t,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        );
    Widget check(String label, bool value, void Function(bool) onChanged) =>
        CheckboxListTile(
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label, style: const TextStyle(fontSize: 12.5)),
          value: value,
          onChanged: (v) => setState(() {
            onChanged(v ?? false);
            cfg.save();
          }),
        );
    final nics = m.nics;
    return Expanded(
      child: ListView(children: [
        title('Графики'),
        for (final e in NskpcMonitorConfig.chartNames.entries)
          check(e.value, cfg.charts.contains(e.key), (v) {
            if (v) {
              cfg.charts.add(e.key);
            } else {
              cfg.charts.remove(e.key);
            }
          }),
        title('Столбцы в таблице процессов'),
        for (final e in NskpcMonitorConfig.colNames.entries)
          check(e.value, cfg.cols.contains(e.key), (v) {
            if (v) {
              cfg.cols.add(e.key);
            } else {
              cfg.cols.remove(e.key);
            }
          }),
        title('Сетевой адаптер для графика'),
        DropdownButton<String>(
          isExpanded: true,
          value: nics.contains(cfg.nic) ? cfg.nic : NskpcMonitor.allNics,
          items: [
            const DropdownMenuItem<String>(
                value: NskpcMonitor.allNics,
                child: Text('Все адаптеры (сумма)',
                    style: TextStyle(fontSize: 12.5))),
            for (final n in nics)
              DropdownMenuItem<String>(
                  value: n,
                  child: Text(n,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5))),
          ],
          onChanged: (v) => setState(() {
            cfg.nic = v ?? NskpcMonitor.allNics;
            cfg.save();
          }),
        ),
      ]),
    );
  }

  Widget _processes(NskpcMonitor m) {
    final cfg = NskpcMonitorConfig.instance;
    // [индекс в строке данных, заголовок, ширина, подсказка]
    final cols = <List<dynamic>>[
      if (cfg.cols.contains('cpu')) [2, 'ЦП %', 52.0, ''],
      if (cfg.cols.contains('mem')) [3, 'Память (МБ)', 80.0, ''],
      if (cfg.cols.contains('disk'))
        [4, 'Диск (КБ/с)', 80.0, 'Чтение и запись процесса, включая сеть'],
    ];
    final sortCol = cols.isEmpty || cols.any((c) => c[0] == m.sortColumn)
        ? m.sortColumn
        : cols.first[0] as int;

    Widget head(String title, int column, double width, String tip) {
      final label = SizedBox(
        width: width,
        child: Text(sortCol == column ? '$title ▼' : title,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
      );
      return InkWell(
        onTap: () => setState(() => m.sortColumn = column),
        child: tip.isEmpty ? label : Tooltip(message: tip, child: label),
      );
    }

    Widget cell(String text, double width) => SizedBox(
        width: width,
        child: Text(text,
            textAlign: TextAlign.right, style: const TextStyle(fontSize: 11)));

    String fmt(List<dynamic> p, int i) =>
        i == 2 ? (p[2] as num).toStringAsFixed(1) : '${p[i]}';

    return Expanded(
      child: Column(children: [
        Row(children: [
          const Expanded(
              child: Text('Процесс',
                  style:
                      TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
          for (final c in cols)
            head(c[1] as String, c[0] as int, c[2] as double, c[3] as String),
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
                  (b[sortCol] as num).compareTo(a[sortCol] as num));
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
                  for (final c in cols)
                    cell(fmt(p, c[0] as int), c[2] as double),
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

  Widget _netChart(BuildContext context, NskpcMonitor m) {
    final cfg = NskpcMonitorConfig.instance;
    final all = m.netHistory[cfg.nic] ?? const <_NetSample>[];
    final data = _slice<_NetSample>(all, (s) => s.at, m.rangeSec);
    var peak = 0.0;
    for (final s in data) {
      peak = math.max(peak, math.max(s.rx, s.tx));
    }
    final summary = data.isEmpty
        ? 'ждём данные'
        : '↓ ${_rate(data.last.rx)}  ↑ ${_rate(data.last.tx)}, пик ${_rate(peak)}';
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final nics = m.nics;
    final label = cfg.nic.isEmpty ? 'все адаптеры' : cfg.nic;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Text('Сеть: ',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Flexible(
            child: PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              tooltip: 'Выбрать сетевой адаптер',
              onSelected: (v) => setState(() {
                cfg.nic = v;
                cfg.save();
              }),
              itemBuilder: (_) => [
                const PopupMenuItem<String>(
                    value: NskpcMonitor.allNics,
                    child: Text('Все адаптеры (сумма)')),
                for (final n in nics)
                  PopupMenuItem<String>(value: n, child: Text(n)),
              ],
              child: Text('$label ▾',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: NskpcColors.bluePrimary)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(summary,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style:
                    TextStyle(fontSize: 11, color: onSurface.withOpacity(0.65))),
          ),
        ]),
        const SizedBox(height: 4),
        SizedBox(
          height: _chartH,
          child: CustomPaint(
            painter: _NetPainter(
                data,
                const Color(0xFF14A3B8),
                const Color(0xFFE08A1E),
                onSurface.withOpacity(0.1),
                onSurface.withOpacity(0.55),
                m.rangeSec,
                m.revision.value,
                cfg.nic),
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

/// График скорости сети: приём и отправка на общей шкале, которая
/// подстраивается под пик.
class _NetPainter extends CustomPainter {
  _NetPainter(this.data, this.rxColor, this.txColor, this.grid, this.labelColor,
      this.rangeSec, this.revision, this.nic);

  final List<_NetSample> data;
  final Color rxColor;
  final Color txColor;
  final Color grid;
  final Color labelColor;
  final int rangeSec;
  final int revision;
  final String nic;

  static double _scale(double peak) {
    const steps = <double>[
      10240,
      51200,
      102400,
      512000,
      1048576,
      5242880,
      10485760,
      52428800,
      104857600,
      524288000,
      1073741824,
    ];
    for (final s in steps) {
      if (peak * 1.1 <= s) return s;
    }
    return peak * 1.1;
  }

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

    var peak = 0.0;
    for (final s in data) {
      peak = math.max(peak, math.max(s.rx, s.tx));
    }
    final top = _scale(peak);

    final tp = TextPainter(
      text: TextSpan(
          text: 'до ${_rate(top)}',
          style: TextStyle(fontSize: 9, color: labelColor)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(2, 1));

    final end = data.last.at;
    final spanMs = rangeSec > 0
        ? rangeSec * 1000
        : math.max(60000, end.difference(data.first.at).inMilliseconds);

    canvas.clipRect(Offset.zero & size);
    _series(canvas, size, (s) => s.rx, rxColor, top, end, spanMs, true);
    _series(canvas, size, (s) => s.tx, txColor, top, end, spanMs, false);
  }

  void _series(Canvas canvas, Size size, double Function(_NetSample) value,
      Color color, double top, DateTime end, int spanMs, bool filled) {
    final segments = <List<Offset>>[];
    DateTime? prev;
    for (final s in data) {
      final age = end.difference(s.at).inMilliseconds;
      final x = (size.width * (1 - age / spanMs)).floorToDouble();
      final y = size.height * (1 - math.min(1.0, value(s) / top));
      if (prev == null || s.at.difference(prev).inSeconds > 6) {
        segments.add([]);
      }
      prev = s.at;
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
      ..strokeWidth = 1.5;
    final fill = Paint()..color = color.withOpacity(0.14);
    for (final seg in segments) {
      final path = Path()..moveTo(seg.first.dx, seg.first.dy);
      for (final o in seg.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      if (filled) {
        final area = Path.from(path)
          ..lineTo(seg.last.dx, size.height)
          ..lineTo(seg.first.dx, size.height)
          ..close();
        canvas.drawPath(area, fill);
      }
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(_NetPainter old) =>
      old.revision != revision ||
      old.rangeSec != rangeSec ||
      old.grid != grid ||
      old.nic != nic;
}
