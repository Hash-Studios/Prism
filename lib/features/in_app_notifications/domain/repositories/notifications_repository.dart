import 'package:Prism/core/utils/result.dart';

import 'package:Prism/features/in_app_notifications/domain/entities/in_app_notification_entity.dart';

abstract class NotificationsRepository {
  Future<Result<List<InAppNotificationEntity>>> fetchNotifications({required bool syncRemote, bool force = false});

  Future<Result<List<InAppNotificationEntity>>> markAsRead({required String id, bool reload = true});

  Future<Result<List<InAppNotificationEntity>>> deleteById({required String id, bool reload = true});

  Future<Result<List<InAppNotificationEntity>>> deleteByIds({required List<String> ids, bool reload = true});

  Future<Result<List<InAppNotificationEntity>>> clearAll();

  Future<Result<List<InAppNotificationEntity>>> markAllAsRead({bool reload = true});

  Future<Result<List<InAppNotificationEntity>>> restore({
    required List<InAppNotificationEntity> items,
    bool reload = true,
  });
}
