import 'package:Prism/core/error/failure.dart';

class Result<T> {
  const Result._({this.data, this.failure, this.fromCache = false, this.isStale = false});

  final T? data;
  final Failure? failure;
  final bool fromCache;
  final bool isStale;

  bool get isSuccess => failure == null;
  bool get isFailure => failure != null;

  static Result<T> success<T>(T data, {bool fromCache = false, bool isStale = false}) =>
      Result<T>._(data: data, fromCache: fromCache, isStale: isStale);

  static Result<T> error<T>(Failure failure) => Result<T>._(failure: failure);

  R fold<R>({required R Function(T data) onSuccess, required R Function(Failure failure) onFailure}) {
    if (isSuccess) {
      return onSuccess(data as T);
    }
    return onFailure(failure ?? const UnknownFailure('Unknown failure'));
  }
}
