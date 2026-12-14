import 'package:Prism/core/usecase/usecase.dart';
import 'package:Prism/core/utils/result.dart';
import 'package:Prism/features/home_fit/data/home_fit_store.dart';
import 'package:Prism/features/home_fit/domain/home_fit.dart';
import 'package:Prism/features/personalized_feed/domain/entities/personalized_feed_page.dart';
import 'package:Prism/features/personalized_feed/domain/repositories/personalized_feed_repository.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
class FetchPersonalizedFeedUseCase implements UseCase<PersonalizedFeedPage, FetchPersonalizedFeedRequest> {
  FetchPersonalizedFeedUseCase(this._repository);

  final PersonalizedFeedRepository _repository;

  /// With the "Fits my Home Screen" sort on, each new page is ordered by fit. Earlier pages keep their place.
  @override
  Future<Result<PersonalizedFeedPage>> call(FetchPersonalizedFeedRequest request) async {
    final Result<PersonalizedFeedPage> result = await _repository.fetch(request);
    final HomeScreenMask? mask = HomeFit.feedSortMask;
    final PersonalizedFeedPage? page = result.data;
    if (mask == null || page == null) return result;
    return Result.success<PersonalizedFeedPage>(
      PersonalizedFeedPage(
        items: await WallFitScorer.instance.rank(page.items, mask),
        hasMore: page.hasMore,
        usedKeys: page.usedKeys,
        isStale: page.isStale,
      ),
    );
  }
}
