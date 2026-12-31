import 'package:Prism/features/onboarding_v2/src/theme/onboarding_colors.dart';
import 'package:flutter/material.dart';
import 'package:prism_design/prism_design.dart';

/// The design system's text styles in the fixed colours of onboarding, which does not follow the theme.
abstract final class OnboardingTypography {
  static final TextStyle logo = PrismTextStyles.brandName.copyWith(fontSize: 18, color: OnboardingColors.textPrimary);
  static final TextStyle headline = PrismType.display.copyWith(color: OnboardingColors.textPrimary);
  static final TextStyle body = PrismType.body.copyWith(fontSize: 16, color: OnboardingColors.textPrimary);
  static final TextStyle cta = PrismType.button.copyWith(fontSize: 17, color: OnboardingColors.buttonText);
  static final TextStyle helper = PrismType.caption.copyWith(color: OnboardingColors.textOnDark);
  static final TextStyle skip = PrismType.button.copyWith(color: OnboardingColors.textPrimary);
}
