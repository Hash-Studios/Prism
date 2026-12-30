import 'package:Prism/l10n/l10n.dart';
import 'package:Prism/theme/app_tokens.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// "By continuing you agree to the Terms and Privacy policy", with links to both documents. Tapping a button under it is
/// the agreement. On the welcome art it is white; with [onArt] off it is a caption for a sheet.
class OnboardingTermsRow extends StatelessWidget {
  const OnboardingTermsRow({super.key, required this.legalTap, required this.privacyTap, this.onArt = true});

  /// Opens the terms. It is set on the link text.
  final TapGestureRecognizer legalTap;

  /// Opens the privacy policy. It is set on the link text.
  final TapGestureRecognizer privacyTap;

  final bool onArt;

  @override
  Widget build(BuildContext context) {
    final TextStyle text = onArt
        ? PrismTextStyles.body(context).copyWith(
            fontSize: 14,
            color: Colors.white.withValues(alpha: 0.92),
            shadows: <Shadow>[
              Shadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 6, offset: const Offset(0, 1)),
            ],
          )
        : PrismTextStyles.caption(context);
    final AppLocalizations l10n = context.l10n;
    const String termsMarker = '\u{e000}terms\u{e001}';
    const String privacyMarker = '\u{e000}privacy\u{e001}';
    final String agreement = l10n.accountTermsAgreementSemanticLabel(termsMarker, privacyMarker);
    final TextStyle linkStyle = text.copyWith(
      decoration: TextDecoration.underline,
      color: onArt ? Colors.white : Theme.of(context).colorScheme.onSurface,
    );
    final List<InlineSpan> agreementSpans = <InlineSpan>[];
    int cursor = 0;
    while (cursor < agreement.length) {
      final int termsIndex = agreement.indexOf(termsMarker, cursor);
      final int privacyIndex = agreement.indexOf(privacyMarker, cursor);
      final bool isTerms = termsIndex >= 0 && (privacyIndex < 0 || termsIndex < privacyIndex);
      final int markerIndex = isTerms ? termsIndex : privacyIndex;
      if (markerIndex < 0) {
        agreementSpans.add(TextSpan(text: agreement.substring(cursor)));
        break;
      }
      if (markerIndex > cursor) {
        agreementSpans.add(TextSpan(text: agreement.substring(cursor, markerIndex)));
      }
      final String marker = isTerms ? termsMarker : privacyMarker;
      agreementSpans.add(
        TextSpan(
          text: isTerms ? l10n.accountTerms : l10n.accountPrivacyPolicy,
          style: linkStyle,
          recognizer: isTerms ? legalTap : privacyTap,
        ),
      );
      cursor = markerIndex + marker.length;
    }
    if (agreementSpans.isEmpty) {
      agreementSpans.add(TextSpan(text: agreement));
    }
    return Text.rich(
      TextSpan(style: text, children: agreementSpans),
      textAlign: onArt ? TextAlign.start : TextAlign.center,
    );
  }
}
