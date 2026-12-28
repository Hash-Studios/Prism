import 'package:Prism/core/di/injection.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';

/// Loads the first page of Home, so it opens with wallpapers after onboarding. Home takes this page if the interests,
/// filters and taste are still the same. After the taste quiz the page is there already, and this does nothing.
Future<void> preloadHome() async {
  if (!getIt.isRegistered<PersonalizedFeedRepository>()) return;
  await getIt<PersonalizedFeedRepository>().primeFirstPage();
}
