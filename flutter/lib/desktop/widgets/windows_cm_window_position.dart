import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:window_size/window_size.dart' as window_size;

Future<void> setWindowsCmWindowBounds(Size size) async {
  window_size.PlatformWindow? window;
  try {
    window = await window_size.getWindowInfo();
  } catch (e) {
    debugPrint('Failed to get the CM window screen: $e');
  }
  final screen = window?.screen;
  if (window == null || screen == null) {
    await windowManager.setSizeAlignment(size, Alignment.center);
    return;
  }

  // Keep monitor coordinates and window dimensions in physical pixels, centered on screen.
  final scaledSize = size * window.scaleFactor;
  final left =
      screen.visibleFrame.left + (screen.visibleFrame.width - scaledSize.width) / 2;
  final top =
      screen.visibleFrame.top + (screen.visibleFrame.height - scaledSize.height) / 2;
  await windowManager.setBounds(
    Rect.fromLTWH(
      left,
      top,
      scaledSize.width,
      scaledSize.height,
    ),
    ignoreDevicePixelRatio: true,
  );
}