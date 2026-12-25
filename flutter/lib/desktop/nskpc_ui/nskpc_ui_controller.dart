import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

import 'nskpc_theme.dart';

const String kOptionNskpcUiVariant = 'nskpc-ui-variant';

/// Выбор макета временно скрыт: всегда используется синий.
/// Чтобы вернуть переключатель, поставьте true.
const bool kNskpcUiSwitcherEnabled = false;

enum NskpcUiVariant {
  purple,
  blue,
}

class NskpcUiController extends GetxController {
  final Rx<NskpcUiVariant> variant = NskpcUiVariant.blue.obs;

  static NskpcUiController get to {
    if (Get.isRegistered<NskpcUiController>()) {
      return Get.find<NskpcUiController>();
    }
    return Get.put<NskpcUiController>(NskpcUiController(), permanent: true);
  }

  NskpcUiController() {
    _loadSavedVariant();
  }

  void _loadSavedVariant() {
    // Сохранённый выбор не трогаем, чтобы он вернулся вместе с переключателем.
    if (!kNskpcUiSwitcherEnabled) return;
    try {
      final saved = bind.getLocalFlutterOption(k: kOptionNskpcUiVariant);
      if (saved == 'blue') {
        variant.value = NskpcUiVariant.blue;
      } else {
        variant.value = NskpcUiVariant.purple;
      }
    } catch (_) {
      variant.value = NskpcUiVariant.purple;
    }
  }

  Future<void> setVariant(NskpcUiVariant next) async {
    if (variant.value == next) return;
    variant.value = next;
    try {
      await bind.setLocalFlutterOption(
        k: kOptionNskpcUiVariant,
        v: next == NskpcUiVariant.blue ? 'blue' : 'purple',
      );
    } catch (_) {}
  }

  Future<void> toggle() async {
    await setVariant(
      variant.value == NskpcUiVariant.purple
          ? NskpcUiVariant.blue
          : NskpcUiVariant.purple,
    );
  }
}

/// Компактный переключатель вариантов дизайна в шапке окна (легко удалить позже).
class NskpcVariantSwitcher extends StatelessWidget {
  const NskpcVariantSwitcher({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (!kNskpcUiSwitcherEnabled) return const SizedBox.shrink();
    final ctrl = NskpcUiController.to;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Obx(() {
      final current = ctrl.variant.value;
      return Container(
        height: 20,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isDark ? Colors.white10 : const Color(0xFFE7EAF2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildOption(
              label: 'Фиолет.',
              dotColor: NskpcColors.purplePrimary,
              selected: current == NskpcUiVariant.purple,
              isDark: isDark,
              onTap: () => ctrl.setVariant(NskpcUiVariant.purple),
            ),
            _buildOption(
              label: 'Синий',
              dotColor: NskpcColors.bluePrimary,
              selected: current == NskpcUiVariant.blue,
              isDark: isDark,
              onTap: () => ctrl.setVariant(NskpcUiVariant.blue),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildOption({
    required String label,
    required Color dotColor,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: 'Переключить макет интерфейса: $label',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? (isDark ? const Color(0xFF333642) : Colors.white)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.08),
                        blurRadius: 2,
                        offset: const Offset(0, 1),
                      )
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.0,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? (isDark ? Colors.white : const Color(0xFF1F2430))
                        : (isDark ? Colors.white60 : const Color(0xFF5A6475)),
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

/// Заголовок главного окна в верхней полосе таббара.
class NskpcWindowTitleBrand extends StatelessWidget {
  final bool isMainTab;
  const NskpcWindowTitleBrand({Key? key, required this.isMainTab})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = NskpcUiController.to;
    return Obx(() {
      final isPurple = ctrl.variant.value == NskpcUiVariant.purple;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            NskpcBrand.appTitle,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isDark ? Colors.white : const Color(0xFF1E2430),
            ),
          ),
          if (isMainTab && isPurple) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : const Color(0xFFEEF0F6),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                NskpcBrand.basedOnRustDesk,
                style: TextStyle(
                  fontSize: 10.5,
                  color: isDark ? Colors.white60 : const Color(0xFF6B7280),
                ),
              ),
            ),
          ],
        ],
      );
    });
  }
}
