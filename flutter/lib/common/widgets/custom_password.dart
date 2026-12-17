// https://github.com/rodrigobastosv/fancy_password_field
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:get/get.dart';
import 'package:password_strength/password_strength.dart';

abstract class ValidationRule {
  String get name;
  bool validate(String value);
}

class UppercaseValidationRule extends ValidationRule {
  @override
  String get name => translate('uppercase');
  @override
  bool validate(String value) {
    return value.runes.any((int rune) {
      var character = String.fromCharCode(rune);
      return character.toUpperCase() == character &&
          character.toLowerCase() != character;
    });
  }
}

class LowercaseValidationRule extends ValidationRule {
  @override
  String get name => translate('lowercase');

  @override
  bool validate(String value) {
    return value.runes.any((int rune) {
      var character = String.fromCharCode(rune);
      return character.toLowerCase() == character &&
          character.toUpperCase() != character;
    });
  }
}

class DigitValidationRule extends ValidationRule {
  @override
  String get name => translate('digit');

  @override
  bool validate(String value) {
    return value.contains(RegExp(r'[0-9]'));
  }
}

class SpecialCharacterValidationRule extends ValidationRule {
  @override
  String get name => translate('special character');

  @override
  bool validate(String value) {
    return value.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));
  }
}

class MinCharactersValidationRule extends ValidationRule {
  final int _numberOfCharacters;
  MinCharactersValidationRule(this._numberOfCharacters);

  @override
  String get name => translate('length>=$_numberOfCharacters');

  @override
  bool validate(String value) {
    return value.length >= _numberOfCharacters;
  }
}

class PasswordStrengthIndicator extends StatelessWidget {
  final RxString password;
  final double weakMedium = 0.33;
  final double mediumStrong = 0.67;
  const PasswordStrengthIndicator({Key? key, required this.password})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final emptyColor = Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withOpacity(0.12)
        : const Color(0xFFE2E8F0);
    return Obx(() {
      final isEmpty = password.isEmpty;
      final strength = isEmpty ? 0.0 : estimatePasswordStrength(password.value);
      final activeColor = _getColor(strength);
      return Row(
        children: [
          Expanded(
            child: _indicator(isEmpty ? emptyColor : activeColor),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _indicator(
                isEmpty || strength < weakMedium ? emptyColor : activeColor),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _indicator(
                isEmpty || strength < mediumStrong ? emptyColor : activeColor),
          ),
          if (!isEmpty)
            Text(
              translate(_getLabel(strength)),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: activeColor,
              ),
            ).marginOnly(left: 10),
        ],
      );
    });
  }

  Widget _indicator(Color color) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      height: 6,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  String _getLabel(double strength) {
    if (strength < weakMedium) {
      return 'Weak';
    } else if (strength < mediumStrong) {
      return 'Medium';
    } else {
      return 'Strong';
    }
  }

  Color _getColor(double strength) {
    if (strength < weakMedium) {
      return const Color(0xFFE04F5F);
    } else if (strength < mediumStrong) {
      return const Color(0xFFF5853B);
    } else {
      return const Color(0xFF27B376);
    }
  }
}
