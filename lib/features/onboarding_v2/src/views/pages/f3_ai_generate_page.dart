import 'dart:io';

import 'package:Prism/core/cache/prism_image_cache.dart';
import 'package:Prism/core/motion/prism_motion.dart';
import 'package:Prism/core/widgets/glint/glint.dart';
import 'package:Prism/features/ai_wallpaper/views/ai_wallpaper_helpers.dart';
import 'package:Prism/features/ai_wallpaper/views/widgets/ai_pickers.dart';
import 'package:Prism/features/onboarding_v2/src/biz/onboarding_v2_bloc.j.dart';
import 'package:Prism/features/onboarding_v2/src/theme/onboarding_theme.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_frame.dart';
import 'package:Prism/features/onboarding_v2/src/views/widgets/onboarding_skip_button.dart';
import 'package:Prism/l10n/l10n.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// F3 unique content: AI wallpaper generation step.
/// Background, headline, progress, CTA button, and helper text are owned by
/// the shell overlay. This page owns the prompt chip, preview area, and skip.
class F3AiGeneratePage extends StatelessWidget {
  const F3AiGeneratePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<OnboardingV2Bloc, OnboardingV2State>(
      buildWhen: (prev, curr) => prev.aiData != curr.aiData,
      builder: (context, state) {
        final aiData = state.aiData;

        return OnboardingFrame(
          builder: (context, sx, sy) {
            // The style tiles keep their size, so the preview fills what is left between the row and the CTA.
            final rowTop = OnboardingLayout.aiStyleRowY * sy;
            final previewTop = rowTop + AiStylePicker.tileHeight + OnboardingLayout.aiStyleRowGap;
            final previewBottom = (OnboardingLayout.ctaY - 12) * sy;
            final canPickStyle = aiData.status == AiGenerateStatus.idle || aiData.status == AiGenerateStatus.failure;

            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: OnboardingLayout.aiChipY * sy,
                  left: OnboardingLayout.aiChipX * sx,
                  right: OnboardingLayout.aiChipX * sx,
                  child: _PromptChip(prompt: aiData.prompt, style: aiStyleLabel(context.l10n, aiData.stylePreset)),
                ),

                Positioned(
                  top: rowTop,
                  left: 0,
                  right: 0,
                  child: AiStylePicker(
                    selected: aiData.stylePreset,
                    enabled: canPickStyle,
                    padding: EdgeInsets.symmetric(horizontal: OnboardingLayout.aiChipX * sx),
                    onSelected: (style) =>
                        context.read<OnboardingV2Bloc>().add(OnboardingV2Event.aiStyleSelected(style: style)),
                  ),
                ),

                Positioned(
                  top: previewTop,
                  left: OnboardingLayout.aiPreviewX * sx,
                  right: OnboardingLayout.aiPreviewX * sx,
                  height: previewBottom - previewTop,
                  child: _PreviewArea(aiData: aiData),
                ),

                OnboardingSkipButton(
                  sx: sx,
                  sy: sy,
                  color: OnboardingColors.textPrimary,
                  onTap: () =>
                      context.read<OnboardingV2Bloc>().add(const OnboardingV2Event.aiGenerationStepContinued()),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _PromptChip extends StatelessWidget {
  const _PromptChip({required this.prompt, required this.style});

  final String prompt;
  final String style;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              style,
              style: const TextStyle(
                fontFamily: OnboardingTypography.sans,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: OnboardingColors.textOnDark,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              prompt,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: OnboardingTypography.sans,
                fontSize: 13,
                color: OnboardingColors.textOnDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewArea extends StatelessWidget {
  const _PreviewArea({required this.aiData});

  final OnboardingAiData aiData;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: context.motion(PrismDurations.base),
      switchInCurve: PrismCurves.enter,
      switchOutCurve: PrismCurves.exitReverse,
      child: switch (aiData.status) {
        AiGenerateStatus.idle => const _IdlePlaceholder(key: ValueKey('idle')),
        AiGenerateStatus.loading => const _LoadingView(key: ValueKey('loading')),
        AiGenerateStatus.success => _ResultImage(
          key: const ValueKey('success'),
          imageUrl: aiData.imageUrl ?? '',
          fallbackUrl: aiData.thumbnailUrl ?? '',
        ),
        AiGenerateStatus.failure => const _FailureView(key: ValueKey('failure')),
      },
    );
  }
}

class _IdlePlaceholder extends StatelessWidget {
  const _IdlePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return _AiPreviewShell(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome_rounded, color: OnboardingColors.textOnDark, size: 40),
            const SizedBox(height: 12),
            Text(
              context.l10n.onboardingAiGeneratePrompt,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: OnboardingTypography.sans,
                fontSize: 14,
                color: OnboardingColors.textOnDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({super.key});

  @override
  Widget build(BuildContext context) {
    return _AiPreviewShell(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Glint(mood: GlintMood.curious, size: 64),
            const SizedBox(height: 16),
            Text(
              context.l10n.onboardingAiGenerating,
              style: const TextStyle(
                fontFamily: OnboardingTypography.sans,
                fontSize: 14,
                color: OnboardingColors.textOnDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResultImage extends StatelessWidget {
  const _ResultImage({super.key, required this.imageUrl, this.fallbackUrl = ''});

  final String imageUrl;
  final String fallbackUrl;

  static bool _isNetworkUrl(String value) => value.startsWith('http://') || value.startsWith('https://');

  @override
  Widget build(BuildContext context) {
    final String localOrPrimary = imageUrl.trim();
    final String fallback = fallbackUrl.trim();
    final Widget child;
    if (localOrPrimary.isNotEmpty && !_isNetworkUrl(localOrPrimary)) {
      child = Image.file(
        File(localOrPrimary),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) =>
            fallback.isNotEmpty && _isNetworkUrl(fallback) ? _networkImage(context, fallback) : const _FailureView(),
      );
    } else {
      final String networkUrl = _isNetworkUrl(fallback) ? fallback : localOrPrimary;
      child = networkUrl.isNotEmpty ? _networkImage(context, networkUrl) : const _FailureView();
    }
    return ClipRRect(borderRadius: BorderRadius.circular(20), child: child);
  }

  Widget _networkImage(BuildContext context, String url) => CachedNetworkImage(
    imageUrl: url,
    cacheManager: PrismImageCache.instance,
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    fadeInDuration: context.motion(PrismDurations.fast),
    errorWidget: (_, _, _) => const _FailureView(),
  );
}

class _FailureView extends StatelessWidget {
  const _FailureView({super.key});

  @override
  Widget build(BuildContext context) {
    return _AiPreviewShell(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Glint(mood: GlintMood.sad, size: 64),
            const SizedBox(height: 12),
            Text(
              context.l10n.onboardingAiGenerateError,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: OnboardingTypography.sans,
                fontSize: 14,
                color: OnboardingColors.textOnDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AiPreviewShell extends StatelessWidget {
  const _AiPreviewShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: child,
    );
  }
}
