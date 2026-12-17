import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:get/get.dart';

import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

bool _isNskpcBlueVariant() {
  try {
    return NskpcUiController.to.variant.value == NskpcUiVariant.blue;
  } catch (_) {
    return true;
  }
}

/// Брендированный стартовый сплэш-экран при открытии главного окна NSKPC Доступ.
/// Плавно растворяется сразу после инициализации первого кадра и удаляется из дерева виджетов.
class NskpcStartupSplashOverlay extends StatefulWidget {
  final Widget child;
  const NskpcStartupSplashOverlay({Key? key, required this.child})
      : super(key: key);

  @override
  State<NskpcStartupSplashOverlay> createState() =>
      _NskpcStartupSplashOverlayState();
}

class _NskpcStartupSplashOverlayState extends State<NskpcStartupSplashOverlay>
    with TickerProviderStateMixin {
  bool _removed = false;
  late final AnimationController _loopCtrl;
  late final AnimationController _exitCtrl;
  late final Animation<double> _fadeOut;
  late final Animation<double> _scaleOut;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _loopCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    _exitCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _fadeOut = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(parent: _exitCtrl, curve: Curves.easeOutCubic),
    );
    _scaleOut = Tween<double>(begin: 1.0, end: 1.035).animate(
      CurvedAnimation(parent: _exitCtrl, curve: Curves.easeOutCubic),
    );
    _exitCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _removed = true);
        _loopCtrl.stop();
      }
    });
    _holdTimer = Timer(const Duration(milliseconds: 780), () {
      if (mounted && !_removed) {
        _exitCtrl.forward();
      }
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _loopCtrl.dispose();
    _exitCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_removed) {
      return Stack(
        fit: StackFit.expand,
        children: [widget.child],
      );
    }
    final isBlue = _isNskpcBlueVariant();
    final bgTop = isBlue ? const Color(0xFF0C1C3C) : const Color(0xFF211A42);
    final bgMid = isBlue ? const Color(0xFF132D63) : const Color(0xFF332961);
    final bgBot = isBlue ? const Color(0xFF091328) : const Color(0xFF181233);
    final accent =
        isBlue ? const Color(0xFF3B82F6) : NskpcColors.purpleAccentLight;
    final accentStrong =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: _exitCtrl.isAnimating,
            child: FadeTransition(
              opacity: _fadeOut,
              child: ScaleTransition(
                scale: _scaleOut,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [bgTop, bgMid, bgBot],
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedBuilder(
                          animation: _loopCtrl,
                          builder: (_, __) => CustomPaint(
                            painter: _NskpcCircuitBackdropPainter(
                              progress: _loopCtrl.value,
                              accentColor: accent,
                            ),
                          ),
                        ),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: _loopCtrl,
                                builder: (_, __) => _buildStartupEmblem(
                                  isBlue: isBlue,
                                  accent: accent,
                                  accentStrong: accentStrong,
                                  pulse: _loopCtrl.value,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                NskpcBrand.businessSlogan,
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.76),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 0.25,
                                ),
                              ),
                              const SizedBox(height: 24),
                              SizedBox(
                                width: 220,
                                height: 4,
                                child: AnimatedBuilder(
                                  animation: _loopCtrl,
                                  builder: (_, __) => CustomPaint(
                                    painter: _NskpcBeamBarPainter(
                                      progress: _loopCtrl.value,
                                      accent: accent,
                                      trackColor:
                                          Colors.white.withOpacity(0.14),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 20,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${NskpcBrand.basedOnRustDesk}  ·  ${NskpcBrand.siteMainLabel}',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.45),
                                  fontSize: 11.5,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStartupEmblem({
    required bool isBlue,
    required Color accent,
    required Color accentStrong,
    required double pulse,
  }) {
    final glowAlpha = 0.22 + 0.14 * math.sin(pulse * math.pi * 2);
    if (!isBlue) {
      return Container(
        width: 248,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: accent.withOpacity(glowAlpha + 0.12),
              blurRadius: 28,
              spreadRadius: 2,
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Image.asset(
          'assets/nskpc_logo.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => const Text(
            'NSKPC',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: NskpcColors.purpleSidebarTop,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 2,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withOpacity(0.16),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: accentStrong.withOpacity(glowAlpha + 0.16),
            blurRadius: 32,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3882F6), Color(0xFF1749A6)],
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF3B82F6).withOpacity(0.45),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: const Text(
              'N',
              style: TextStyle(
                color: Colors.white,
                fontSize: 25,
                fontWeight: FontWeight.w900,
                height: 1.0,
              ),
            ),
          ),
          const SizedBox(width: 14),
          const Text(
            'NSKPC',
            style: TextStyle(
              color: Colors.white,
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              height: 1.0,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: NskpcColors.blueBadgeRed,
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'ДОСТУП',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
                height: 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Современная карточка загрузки/подключения для удалённых сеансов (заменяет стандартный диалог RustDesk).
class NskpcConnectionSplashCard extends StatefulWidget {
  final String statusText;
  final String? peerLabel;
  /// 1 = установка защищённого канала / авторизация, 2 = подключено, ожидание экрана
  final int stage;
  final bool showCancel;
  final VoidCallback? onCancel;

  const NskpcConnectionSplashCard({
    Key? key,
    required this.statusText,
    this.peerLabel,
    this.stage = 1,
    this.showCancel = true,
    this.onCancel,
  }) : super(key: key);

  @override
  State<NskpcConnectionSplashCard> createState() =>
      _NskpcConnectionSplashCardState();
}

class _NskpcConnectionSplashCardState extends State<NskpcConnectionSplashCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBlue = _isNskpcBlueVariant();

    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    final accentBright =
        isBlue ? const Color(0xFF4C8DFF) : NskpcColors.purpleAccentLight;
    final cardTop = isDark
        ? (isBlue ? const Color(0xFF14213A) : const Color(0xFF211C3B))
        : Colors.white;
    final cardBot = isDark
        ? (isBlue ? const Color(0xFF0E172A) : const Color(0xFF17132B))
        : (isBlue ? const Color(0xFFF3F7FD) : const Color(0xFFF6F4FC));
    final borderColor = isDark
        ? accentBright.withOpacity(0.32)
        : accent.withOpacity(0.18);
    final titleColor = isDark ? Colors.white : const Color(0xFF162135);
    final mutedColor =
        isDark ? Colors.white60 : const Color(0xFF5D6B82);

    final isStage2 = widget.stage >= 2;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 356,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cardTop, cardBot],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.52 : 0.16),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: accent.withOpacity(isDark ? 0.18 : 0.08),
              blurRadius: 20,
              spreadRadius: -2,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Верхняя акцентная линия
              Container(
                height: 3.5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [accent, accentBright, accent],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Компактный бейдж бренда
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(isDark ? 0.22 : 0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: accent.withOpacity(isDark ? 0.42 : 0.20),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: isStage2
                                  ? NskpcColors.statusReady
                                  : accentBright,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            NskpcBrand.appTitle,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                              color: isDark ? Colors.white : accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    // Анимированный радар-маяк
                    SizedBox(
                      width: 84,
                      height: 84,
                      child: AnimatedBuilder(
                        animation: _ctrl,
                        builder: (_, __) => Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: const Size(84, 84),
                              painter: _NskpcRadarPainter(
                                progress: _ctrl.value,
                                primary: isStage2
                                    ? NskpcColors.statusReady
                                    : accent,
                                highlight: isStage2
                                    ? const Color(0xFF66E2A8)
                                    : accentBright,
                                isDark: isDark,
                              ),
                            ),
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: (isStage2
                                            ? NskpcColors.statusReady
                                            : accent)
                                        .withOpacity(0.36),
                                    blurRadius: 14,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.asset(
                                  'assets/icon.png',
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (_, __, ___) => Container(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: isStage2
                                            ? [
                                                const Color(0xFF2CC884),
                                                const Color(0xFF1A9660),
                                              ]
                                            : [accentBright, accent],
                                      ),
                                    ),
                                    child: Icon(
                                      isStage2
                                          ? Icons.desktop_windows_rounded
                                          : Icons.hub_rounded,
                                      color: Colors.white,
                                      size: 22,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    // Статус
                    Text(
                      widget.statusText,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    if (widget.peerLabel != null &&
                        widget.peerLabel!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        widget.peerLabel!.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: mutedColor,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    // 2-шаговый индикатор этапа
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _stepPill(
                          label: 'Канал',
                          done: isStage2,
                          active: !isStage2,
                          accent: accent,
                          isDark: isDark,
                        ),
                        Container(
                          width: 24,
                          height: 1.5,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          color: isStage2
                              ? NskpcColors.statusReady
                              : (isDark
                                  ? Colors.white24
                                  : const Color(0xFFCBD5E1)),
                        ),
                        _stepPill(
                          label: 'Экран',
                          done: false,
                          active: isStage2,
                          accent: NskpcColors.statusReady,
                          isDark: isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Плавная световая полоса прогресса
                    SizedBox(
                      width: double.infinity,
                      height: 4,
                      child: AnimatedBuilder(
                        animation: _ctrl,
                        builder: (_, __) => CustomPaint(
                          painter: _NskpcBeamBarPainter(
                            progress: _ctrl.value,
                            accent: isStage2
                                ? NskpcColors.statusReady
                                : accentBright,
                            trackColor: isDark
                                ? Colors.white.withOpacity(0.10)
                                : accent.withOpacity(0.12),
                          ),
                        ),
                      ),
                    ),
                    if (widget.showCancel) ...[
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 34,
                        child: OutlinedButton(
                          onPressed: widget.onCancel,
                          style: OutlinedButton.styleFrom(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 22),
                            foregroundColor:
                                isDark ? Colors.white70 : titleColor,
                            backgroundColor: isDark
                                ? Colors.white.withOpacity(0.05)
                                : Colors.white,
                            side: BorderSide(
                              color: isDark
                                  ? Colors.white24
                                  : const Color(0xFFCBD5E1),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          child: Text(
                            translate('Cancel'),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stepPill({
    required String label,
    required bool done,
    required bool active,
    required Color accent,
    required bool isDark,
  }) {
    final Color color = done
        ? NskpcColors.statusReady
        : (active
            ? accent
            : (isDark ? Colors.white38 : const Color(0xFF94A3B8)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: (done || active)
            ? color.withOpacity(isDark ? 0.20 : 0.11)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (done || active)
              ? color.withOpacity(0.45)
              : (isDark ? Colors.white12 : const Color(0xFFDDE3EE)),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done
                ? Icons.check_circle_rounded
                : (active
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded),
            size: 13,
            color: color,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: (done || active) ? FontWeight.w600 : FontWeight.w400,
              color: (done || active)
                  ? (isDark ? Colors.white : color)
                  : (isDark ? Colors.white54 : const Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }
}

class _NskpcRadarPainter extends CustomPainter {
  final double progress;
  final Color primary;
  final Color highlight;
  final bool isDark;

  const _NskpcRadarPainter({
    required this.progress,
    required this.primary,
    required this.highlight,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;

    // 1. Expanding sonar pulse ring
    final pulseR = 24.0 + (maxR - 24.0) * progress;
    final pulseOpacity = (1.0 - progress).clamp(0.0, 1.0) * 0.45;
    final pulsePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = highlight.withOpacity(pulseOpacity);
    canvas.drawCircle(center, pulseR, pulsePaint);

    // 2. Subtle base track ring
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = isDark
          ? Colors.white.withOpacity(0.10)
          : primary.withOpacity(0.13);
    canvas.drawCircle(center, 31.0, trackPaint);

    // 3. Smooth rotating dual orbital arcs
    final rect = Rect.fromCircle(center: center, radius: 31.0);
    final startAngle = progress * math.pi * 2 - math.pi / 2;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [
          primary.withOpacity(0.05),
          highlight,
          primary,
        ],
        transform: GradientRotation(startAngle),
      ).createShader(rect);
    canvas.drawArc(rect, startAngle, math.pi * 1.25, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _NskpcRadarPainter old) =>
      old.progress != progress ||
      old.primary != primary ||
      old.isDark != isDark;
}

class _NskpcBeamBarPainter extends CustomPainter {
  final double progress;
  final Color accent;
  final Color trackColor;

  const _NskpcBeamBarPainter({
    required this.progress,
    required this.accent,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final fullRect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect, r),
      Paint()..color = trackColor,
    );

    final beamW = size.width * 0.42;
    final x = -beamW + (size.width + beamW) * progress;
    final beamRect = Rect.fromLTWH(x, 0, beamW, size.height);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(fullRect, r));
    canvas.drawRect(
      beamRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            accent.withOpacity(0.0),
            accent,
            Colors.white.withOpacity(0.85),
            accent.withOpacity(0.0),
          ],
          stops: const [0.0, 0.45, 0.72, 1.0],
        ).createShader(beamRect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NskpcBeamBarPainter old) =>
      old.progress != progress || old.accent != accent;
}

class _NskpcCircuitBackdropPainter extends CustomPainter {
  final double progress;
  final Color accentColor;

  const _NskpcCircuitBackdropPainter({
    required this.progress,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Soft ambient radial glow behind center
    final center = Offset(size.width / 2, size.height * 0.46);
    final glowRadius = math.max(size.width, size.height) * 0.45;
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withOpacity(0.22),
          accentColor.withOpacity(0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, glowPaint);

    // Subtle geometric circuit traces on left & right margins
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withOpacity(0.07);
    final nodePaint = Paint()
      ..style = PaintingStyle.fill
      ..color = accentColor.withOpacity(0.28);

    void drawTrace(List<Offset> pts) {
      if (pts.length < 2) return;
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, linePaint);
      canvas.drawCircle(pts.last, 3.2, nodePaint);
    }

    final w = size.width;
    final h = size.height;
    drawTrace([
      Offset(0, h * 0.24),
      Offset(w * 0.12, h * 0.24),
      Offset(w * 0.17, h * 0.32),
      Offset(w * 0.24, h * 0.32),
    ]);
    drawTrace([
      Offset(0, h * 0.72),
      Offset(w * 0.14, h * 0.72),
      Offset(w * 0.19, h * 0.64),
    ]);
    drawTrace([
      Offset(w, h * 0.28),
      Offset(w * 0.87, h * 0.28),
      Offset(w * 0.82, h * 0.36),
      Offset(w * 0.76, h * 0.36),
    ]);
    drawTrace([
      Offset(w, h * 0.74),
      Offset(w * 0.85, h * 0.74),
      Offset(w * 0.80, h * 0.66),
    ]);
  }

  @override
  bool shouldRepaint(covariant _NskpcCircuitBackdropPainter old) =>
      old.progress != progress || old.accentColor != accentColor;
}

/// Современная карточка ввода пароля / логина ОС в фирменном стиле NSKPC Доступ.
class NskpcPasswordDialogCard extends StatefulWidget {
  final TextEditingController? osUsernameController;
  final TextEditingController? osPasswordController;
  final TextEditingController? passwordController;
  final String? osAccountDescTip;
  final String? passwordDescTip;
  final RxString? usernameError;
  final RxString? passwordError;
  final bool rememberPassword;
  final ValueChanged<bool> onRememberChanged;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;

  const NskpcPasswordDialogCard({
    Key? key,
    this.osUsernameController,
    this.osPasswordController,
    this.passwordController,
    this.osAccountDescTip,
    this.passwordDescTip,
    this.usernameError,
    this.passwordError,
    required this.rememberPassword,
    required this.onRememberChanged,
    required this.onSubmit,
    required this.onCancel,
  }) : super(key: key);

  @override
  State<NskpcPasswordDialogCard> createState() =>
      _NskpcPasswordDialogCardState();
}

class _NskpcPasswordDialogCardState extends State<NskpcPasswordDialogCard> {
  bool _passVisible = false;
  bool _osPassVisible = false;
  late bool _remember;
  final FocusNode _userFocus = FocusNode();
  final FocusNode _osPassFocus = FocusNode();
  final FocusNode _passFocus = FocusNode();
  Timer? _focusTimer;

  @override
  void initState() {
    super.initState();
    _remember = widget.rememberPassword;
    _focusTimer = Timer(const Duration(milliseconds: 60), () {
      if (!mounted) return;
      if (widget.osUsernameController != null) {
        _userFocus.requestFocus();
      } else if (widget.passwordController != null) {
        _passFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _userFocus.dispose();
    _osPassFocus.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData prefix,
    required Color accent,
    required bool isDark,
    Widget? suffix,
  }) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: isDark
          ? Colors.white.withOpacity(0.06)
          : const Color(0xFFF3F6FB),
      hintText: hint,
      hintStyle: TextStyle(
        fontSize: 13.5,
        color: isDark ? Colors.white38 : const Color(0xFF8B97AA),
      ),
      prefixIcon: Icon(
        prefix,
        size: 19,
        color: isDark ? Colors.white60 : accent.withOpacity(0.85),
      ),
      suffixIcon: suffix,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(
          color: isDark ? Colors.white12 : const Color(0xFFD5DFEE),
          width: 1.1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),
        borderSide: BorderSide(
          color: accent,
          width: 1.7,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBlue = _isNskpcBlueVariant();

    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    final accentHover =
        isBlue ? NskpcColors.bluePrimaryHover : NskpcColors.purplePrimaryHover;
    final accentBright =
        isBlue ? const Color(0xFF4C8DFF) : NskpcColors.purpleAccentLight;
    final cardTop = isDark
        ? (isBlue ? const Color(0xFF14213A) : const Color(0xFF211C3B))
        : Colors.white;
    final cardBot = isDark
        ? (isBlue ? const Color(0xFF0E172A) : const Color(0xFF17132B))
        : (isBlue ? const Color(0xFFF6F9FE) : const Color(0xFFF8F6FD));
    final borderColor = isDark
        ? accentBright.withOpacity(0.32)
        : accent.withOpacity(0.18);
    final titleColor = isDark ? Colors.white : const Color(0xFF162135);
    final mutedColor = isDark ? Colors.white60 : const Color(0xFF5D6B82);

    final subtitle = widget.osUsernameController != null &&
            widget.passwordController == null
        ? (widget.osAccountDescTip ?? '')
        : (widget.passwordDescTip ?? 'Подтвердите пароль ${NskpcBrand.appTitle}');

    return Material(
      color: Colors.transparent,
      child: SingleChildScrollView(
        child: Container(
          width: 392,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cardTop, cardBot],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.52 : 0.16),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
              BoxShadow(
                color: accent.withOpacity(isDark ? 0.18 : 0.08),
                blurRadius: 18,
                spreadRadius: -2,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 3.5,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accent, accentBright, accent],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [accentBright, accent],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: accent.withOpacity(0.32),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: Colors.white,
                              size: 21,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  translate('Password Required'),
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: titleColor,
                                    height: 1.2,
                                  ),
                                ),
                                if (subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: mutedColor,
                                      height: 1.3,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      if (widget.osUsernameController != null &&
                          widget.osPasswordController != null) ...[
                        if (widget.passwordController != null &&
                            widget.osAccountDescTip != null &&
                            widget.osAccountDescTip!.isNotEmpty) ...[
                          Text(
                            widget.osAccountDescTip!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: mutedColor,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        TextField(
                          controller: widget.osUsernameController,
                          focusNode: _userFocus,
                          style: TextStyle(fontSize: 14, color: titleColor),
                          decoration: _fieldDecoration(
                            hint: translate('Username'),
                            prefix: Icons.person_outline_rounded,
                            accent: accent,
                            isDark: isDark,
                          ),
                        ).workaroundFreezeLinuxMint(),
                        if (widget.usernameError != null)
                          Obx(() {
                            final err = widget.usernameError!.value;
                            if (err.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 5, left: 4),
                              child: Text(
                                err,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: NskpcColors.statusError,
                                ),
                              ),
                            );
                          }),
                        const SizedBox(height: 10),
                        TextField(
                          controller: widget.osPasswordController,
                          focusNode: _osPassFocus,
                          obscureText: !_osPassVisible,
                          style: TextStyle(fontSize: 14, color: titleColor),
                          decoration: _fieldDecoration(
                            hint: translate('Enter your password'),
                            prefix: Icons.vpn_key_outlined,
                            accent: accent,
                            isDark: isDark,
                            suffix: IconButton(
                              splashRadius: 16,
                              icon: Icon(
                                _osPassVisible
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                                color: mutedColor,
                              ),
                              onPressed: () => setState(
                                  () => _osPassVisible = !_osPassVisible),
                            ),
                          ),
                        ).workaroundFreezeLinuxMint(),
                        if (widget.passwordController != null)
                          const SizedBox(height: 14),
                      ],
                      if (widget.passwordController != null) ...[
                        TextField(
                          controller: widget.passwordController,
                          focusNode: _passFocus,
                          obscureText: !_passVisible,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w500,
                            color: titleColor,
                          ),
                          decoration: _fieldDecoration(
                            hint: translate('Enter your password'),
                            prefix: Icons.key_rounded,
                            accent: accent,
                            isDark: isDark,
                            suffix: IconButton(
                              splashRadius: 16,
                              icon: Icon(
                                _passVisible
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                                color: _passVisible ? accent : mutedColor,
                              ),
                              onPressed: () =>
                                  setState(() => _passVisible = !_passVisible),
                            ),
                          ),
                        ).workaroundFreezeLinuxMint(),
                        if (widget.passwordError != null)
                          Obx(() {
                            final err = widget.passwordError!.value;
                            if (err.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 5, left: 4),
                              child: Text(
                                err,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: NskpcColors.statusError,
                                ),
                              ),
                            );
                          }),
                        const SizedBox(height: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            final next = !_remember;
                            setState(() => _remember = next);
                            widget.onRememberChanged(next);
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 4, horizontal: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: Checkbox(
                                    value: _remember,
                                    activeColor: accent,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    side: BorderSide(
                                      color: isDark
                                          ? Colors.white38
                                          : const Color(0xFF94A3B8),
                                      width: 1.4,
                                    ),
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onChanged: (v) {
                                      if (v == null) return;
                                      setState(() => _remember = v);
                                      widget.onRememberChanged(v);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Text(
                                  translate('Remember password'),
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? Colors.white70
                                        : const Color(0xFF344054),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 38,
                              child: OutlinedButton(
                                onPressed: widget.onCancel,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor:
                                      isDark ? Colors.white70 : titleColor,
                                  backgroundColor: isDark
                                      ? Colors.white.withOpacity(0.05)
                                      : Colors.white,
                                  side: BorderSide(
                                    color: isDark
                                        ? Colors.white24
                                        : const Color(0xFFCBD5E1),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: Text(
                                  translate('Cancel'),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 38,
                              child: ElevatedButton.icon(
                                onPressed: widget.onSubmit,
                                icon: const Icon(Icons.login_rounded, size: 17),
                                label: Text(
                                  translate('Connect'),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  elevation: 0,
                                  backgroundColor: accent,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ).copyWith(
                                  backgroundColor:
                                      MaterialStateProperty.resolveWith(
                                    (states) =>
                                        states.contains(MaterialState.hovered)
                                            ? accentHover
                                            : accent,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Карточка ошибки пароля в том же стиле NSKPC Доступ.
class NskpcWrongPasswordCard extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  const NskpcWrongPasswordCard({
    Key? key,
    required this.title,
    required this.message,
    required this.onCancel,
    required this.onRetry,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isBlue = _isNskpcBlueVariant();
    final accent =
        isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
    final accentHover =
        isBlue ? NskpcColors.bluePrimaryHover : NskpcColors.purplePrimaryHover;
    final cardTop = isDark
        ? (isBlue ? const Color(0xFF14213A) : const Color(0xFF211C3B))
        : Colors.white;
    final cardBot = isDark
        ? (isBlue ? const Color(0xFF0E172A) : const Color(0xFF17132B))
        : (isBlue ? const Color(0xFFF6F9FE) : const Color(0xFFF8F6FD));
    final titleColor = isDark ? Colors.white : const Color(0xFF162135);
    final mutedColor = isDark ? Colors.white70 : const Color(0xFF5D6B82);

    return Material(
      color: Colors.transparent,
      child: Container(
        width: 368,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cardTop, cardBot],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: NskpcColors.statusError.withOpacity(isDark ? 0.45 : 0.28),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.52 : 0.16),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 3.5,
                color: NskpcColors.statusError,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: NskpcColors.statusError.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: const Icon(
                            Icons.gpp_bad_outlined,
                            color: NskpcColors.statusError,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            title.isNotEmpty ? title : translate('Error'),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: mutedColor,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 38,
                            child: OutlinedButton(
                              onPressed: onCancel,
                              style: OutlinedButton.styleFrom(
                                foregroundColor:
                                    isDark ? Colors.white70 : titleColor,
                                backgroundColor: isDark
                                    ? Colors.white.withOpacity(0.05)
                                    : Colors.white,
                                side: BorderSide(
                                  color: isDark
                                      ? Colors.white24
                                      : const Color(0xFFCBD5E1),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                translate('Cancel'),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 38,
                            child: ElevatedButton.icon(
                              onPressed: onRetry,
                              icon: const Icon(Icons.refresh_rounded, size: 17),
                              label: Text(
                                translate('Retry'),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                elevation: 0,
                                backgroundColor: accent,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ).copyWith(
                                backgroundColor:
                                    MaterialStateProperty.resolveWith(
                                  (states) =>
                                      states.contains(MaterialState.hovered)
                                          ? accentHover
                                          : accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
