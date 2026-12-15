import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'nskpc_theme.dart';
import 'nskpc_ui_controller.dart';

/// Логотип Варианта 1: «Основано на RustDesk», клавиши N S K P C, подпись и бейдж «20 лет!».
class NskpcPurpleBrandHeader extends StatelessWidget {
  final VoidCallback? onTap;
  const NskpcPurpleBrandHeader({Key? key, this.onTap}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    const letters = ['N', 'S', 'K', 'P', 'C'];
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              NskpcBrand.basedOnRustDesk,
              style: TextStyle(
                fontSize: 11,
                color: Colors.white.withOpacity(0.55),
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: letters
                  .map(
                    (ch) => Container(
                      width: 34,
                      height: 36,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withOpacity(0.18),
                            Colors.white.withOpacity(0.06),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.35),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.28),
                            offset: const Offset(0, 2),
                            blurRadius: 3,
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        ch,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 8),
            const Text(
              NskpcBrand.companySubtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 9.2,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.45,
              ),
            ),
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Transform.rotate(
                  angle: -0.05,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: NskpcColors.purpleBadgeRed,
                      borderRadius: BorderRadius.circular(4),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.22),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: const Text(
                      NskpcBrand.anniversaryBadge,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Логотип Варианта 2: синий квадрат N + NSKPC + красный бейдж 154PK.
class NskpcBlueBrandLogo extends StatelessWidget {
  final VoidCallback? onTap;
  const NskpcBlueBrandLogo({Key? key, this.onTap}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1D4E9E), Color(0xFF132D63)],
                ),
                borderRadius: BorderRadius.circular(7),
                boxShadow: [
                  BoxShadow(
                    color: NskpcColors.bluePrimary.withOpacity(0.25),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: const Text(
                'N',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Text(
              'NSKPC',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: isDark ? Colors.white : NskpcColors.blueDark,
              ),
            ),
            const SizedBox(width: 7),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: NskpcColors.blueBadgeRed,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                '154PK',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  fontStyle: FontStyle.italic,
                  height: 1.0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Аккуратное пустое состояние списка пиров (монитор со стрелками вместо грустного смайла).
class NskpcEmptyStateWidget extends StatelessWidget {
  final String message;
  final bool isRecentTab;

  const NskpcEmptyStateWidget({
    Key? key,
    required this.message,
    this.isRecentTab = false,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final ctrl = NskpcUiController.to;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final isBlue = ctrl.variant.value == NskpcUiVariant.blue;
      final strokeColor =
          isBlue ? NskpcColors.bluePrimary : NskpcColors.purplePrimary;
      final fillColor = isBlue
          ? const Color(0xFFE6F0FF)
          : const Color(0xFFEDEAF8);
      final titleText = isRecentTab ? 'Нет последних сеансов!' : message;
      final subtitleText =
          isRecentTab ? 'Пора спланировать новый.' : null;

      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 146,
                height: 122,
                child: CustomPaint(
                  painter: _EmptyDesktopIllustrationPainter(
                    strokeColor:
                        isDark ? strokeColor.withOpacity(0.9) : strokeColor,
                    fillColor: isDark
                        ? strokeColor.withOpacity(0.18)
                        : fillColor,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                titleText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : NskpcColors.purpleTextDark,
                ),
              ),
              if (subtitleText != null) ...[
                const SizedBox(height: 5),
                Text(
                  subtitleText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark
                        ? Colors.white60
                        : NskpcColors.purpleTextMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

class _EmptyDesktopIllustrationPainter extends CustomPainter {
  final Color strokeColor;
  final Color fillColor;

  _EmptyDesktopIllustrationPainter({
    required this.strokeColor,
    required this.fillColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;

    final cx = size.width / 2;

    final monitorOuter = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 44), width: 108, height: 70),
      const Radius.circular(8),
    );
    canvas.drawRRect(monitorOuter, fill);
    canvas.drawRRect(monitorOuter, stroke);

    final monitorInner = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 41), width: 96, height: 54),
      const Radius.circular(4),
    );
    canvas.drawRRect(
      monitorInner,
      Paint()..color = Colors.white.withOpacity(0.88),
    );
    canvas.drawRRect(
      monitorInner,
      Paint()
        ..color = strokeColor.withOpacity(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final innerWindow = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 41), width: 52, height: 34),
      const Radius.circular(4),
    );
    canvas.drawRRect(innerWindow, fill);
    canvas.drawRRect(innerWindow, stroke..strokeWidth = 1.5);

    canvas.drawLine(
      Offset(cx - 26, 32),
      Offset(cx + 26, 32),
      stroke..strokeWidth = 1.2,
    );

    final arrowPaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawLine(Offset(cx - 10, 41), Offset(cx + 10, 41), arrowPaint);
    canvas.drawLine(Offset(cx + 5, 37), Offset(cx + 10, 41), arrowPaint);
    canvas.drawLine(Offset(cx + 5, 45), Offset(cx + 10, 41), arrowPaint);

    canvas.drawLine(Offset(cx + 10, 48), Offset(cx - 10, 48), arrowPaint);
    canvas.drawLine(Offset(cx - 5, 44), Offset(cx - 10, 48), arrowPaint);
    canvas.drawLine(Offset(cx - 5, 52), Offset(cx - 10, 48), arrowPaint);

    final standPath = Path()
      ..moveTo(cx - 11, 79)
      ..lineTo(cx - 16, 91)
      ..lineTo(cx + 16, 91)
      ..lineTo(cx + 11, 79)
      ..close();
    canvas.drawPath(standPath, fill);
    canvas.drawPath(standPath, stroke..strokeWidth = 1.8);

    final baseRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, 93), width: 46, height: 5),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(baseRect, fill);
    canvas.drawRRect(baseRect, stroke..strokeWidth = 1.6);

    final kbPath = Path()
      ..moveTo(cx - 46, 102)
      ..lineTo(cx + 30, 102)
      ..lineTo(cx + 36, 116)
      ..lineTo(cx - 52, 116)
      ..close();
    canvas.drawPath(kbPath, fill);
    canvas.drawPath(kbPath, stroke..strokeWidth = 1.6);

    final keyPaint = Paint()
      ..color = strokeColor.withOpacity(0.55)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (double rowY in [106.5, 111.5]) {
      for (int i = 0; i < 8; i++) {
        final x = cx - 42 + i * 9.5;
        canvas.drawLine(Offset(x, rowY), Offset(x + 5.5, rowY), keyPaint);
      }
    }

    final mouseRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(cx + 42, 101, 16, 16),
      const Radius.circular(8),
    );
    canvas.drawRRect(mouseRect, fill);
    canvas.drawRRect(mouseRect, stroke..strokeWidth = 1.6);
    canvas.drawLine(
      Offset(cx + 50, 101),
      Offset(cx + 50, 107),
      stroke..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _EmptyDesktopIllustrationPainter oldDelegate) {
    return oldDelegate.strokeColor != strokeColor ||
        oldDelegate.fillColor != fillColor;
  }
}

/// Декоративный фон с мягким голубым градиентом и стилизованным ноутбуком (Вариант 2).
class NskpcBlueHeroAccent extends StatelessWidget {
  const NskpcBlueHeroAccent({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: CustomPaint(
        painter: _BlueHeroLaptopPainter(isDark: isDark),
      ),
    );
  }
}

class _BlueHeroLaptopPainter extends CustomPainter {
  final bool isDark;
  _BlueHeroLaptopPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final wavePaint1 = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.85, -0.3),
        radius: 0.95,
        colors: [
          NskpcColors.bluePrimary.withOpacity(isDark ? 0.20 : 0.16),
          NskpcColors.bluePrimary.withOpacity(0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), wavePaint1);

    final arcPaint = Paint()
      ..color = NskpcColors.bluePrimary.withOpacity(isDark ? 0.14 : 0.10)
      ..style = PaintingStyle.fill;
    final circleCenter = Offset(size.width * 0.88, size.height * 0.36);
    canvas.drawCircle(circleCenter, size.height * 0.65, arcPaint);

    if (size.width < 180) return;
    final laptopRight = size.width - 22;
    final laptopCenterY = size.height * 0.56;

    final lidPath = Path()
      ..moveTo(laptopRight - 146, laptopCenterY - 46)
      ..lineTo(laptopRight - 14, laptopCenterY - 58)
      ..lineTo(laptopRight - 22, laptopCenterY + 34)
      ..lineTo(laptopRight - 150, laptopCenterY + 34)
      ..close();

    final lidGradient = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4A90F5), Color(0xFF1A57C4)],
      ).createShader(lidPath.getBounds());

    canvas.drawShadow(
        lidPath, NskpcColors.bluePrimary.withOpacity(0.3), 10, true);
    canvas.drawPath(lidPath, lidGradient);

    canvas.drawPath(
      lidPath,
      Paint()
        ..color = const Color(0xFF0E398A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    final iconCenter = Offset(laptopRight - 82, laptopCenterY - 10);
    final badgePaint = Paint()
      ..color = Colors.white.withOpacity(0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: iconCenter, radius: 14),
      -math.pi * 0.8,
      math.pi * 1.1,
      false,
      badgePaint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: iconCenter, radius: 14),
      math.pi * 0.45,
      math.pi * 0.75,
      false,
      badgePaint,
    );
    canvas.drawLine(
      iconCenter + const Offset(-5, 0),
      iconCenter + const Offset(5, 0),
      badgePaint..strokeWidth = 2.0,
    );
    canvas.drawLine(
      iconCenter + const Offset(1, -4),
      iconCenter + const Offset(5, 0),
      badgePaint,
    );
    canvas.drawLine(
      iconCenter + const Offset(1, 4),
      iconCenter + const Offset(5, 0),
      badgePaint,
    );

    final baseRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(laptopRight - 168, laptopCenterY + 34, 166, 7),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      baseRect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF17459C), Color(0xFF4284E8)],
        ).createShader(baseRect.outerRect),
    );
  }

  @override
  bool shouldRepaint(covariant _BlueHeroLaptopPainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
