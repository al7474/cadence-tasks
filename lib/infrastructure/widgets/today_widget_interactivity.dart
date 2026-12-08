import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_daily_agenda_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_routine_repository.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/domain/use_cases/get_daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/presentation/controllers/agenda_actions_controller.dart';
import 'package:cadence_tasks/infrastructure/notifications/local_notification_scheduler.dart';
import 'package:cadence_tasks/infrastructure/widgets/today_widget_updater.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

@pragma('vm:entry-point')
Future<void> todayWidgetInteractivityCallback(Uri? data) async {
  if (data?.host != 'complete') {
    debugPrint('Ignored an unsupported Today widget action: $data');
    return;
  }

  final itemId = data?.queryParameters['itemId'];
  final userId = await HomeWidget.getWidgetData<String>(todayWidgetUserIdKey);
  if (itemId == null || itemId.isEmpty || userId == null || userId.isEmpty) {
    debugPrint('The Today widget completion action is missing task data.');
    return;
  }

  final database = AppDatabase();
  try {
    final routines = DriftRoutineRepository(database, userId: userId);
    final oneOffTasks = DriftOneOffTaskRepository(database, userId: userId);
    final agendaRepository = DriftDailyAgendaRepository(
      routines: routines,
      oneOffTasks: oneOffTasks,
    );
    final now = DateTime.now();
    final today = LocalDate.fromDateTime(now);
    final nowTimeResult = LocalTime.fromMinutesSinceMidnight(
      now.hour * 60 + now.minute,
    );
    late final LocalTime nowTime;
    switch (nowTimeResult) {
      case FailureResult<LocalTime>(:final failure):
        debugPrint('Today widget completion failed: ${failure.message}');
        return;
      case Success<LocalTime>(:final value):
        nowTime = value;
    }

    final agendaResult = await GetDailyAgenda(
      repository: agendaRepository,
    ).execute(date: today, nowDate: today, nowTime: nowTime);
    late final DailyAgenda agenda;
    switch (agendaResult) {
      case FailureResult<DailyAgenda>(:final failure):
        debugPrint('Today widget completion failed: ${failure.message}');
        return;
      case Success<DailyAgenda>(:final value):
        agenda = value;
    }

    final item = _findPendingItem(agenda, itemId);
    if (item == null) {
      await _refreshWidget(today, agenda, userId);
      return;
    }

    final statusResult = await AgendaActionsController(
      routines: routines,
      oneOffTasks: oneOffTasks,
      notifications: LocalNotificationScheduler(),
    ).setStatus(item, TaskStatus.completed);
    if (statusResult case FailureResult<Unit>(:final failure)) {
      debugPrint('Today widget completion failed: ${failure.message}');
    }

    final refreshedAgendaResult = await GetDailyAgenda(
      repository: agendaRepository,
    ).execute(date: today, nowDate: today, nowTime: nowTime);
    switch (refreshedAgendaResult) {
      case FailureResult<DailyAgenda>(:final failure):
        debugPrint('Today widget refresh failed: ${failure.message}');
      case Success<DailyAgenda>(:final value):
        await _refreshWidget(today, value, userId);
    }
  } finally {
    await database.close();
  }
}

AgendaItem? _findPendingItem(DailyAgenda agenda, String itemId) {
  for (final item in [
    ...agenda.carriedOver,
    ...agenda.overdue,
    ...agenda.upcoming,
  ]) {
    if (item.id == itemId && item.status == TaskStatus.pending) {
      return item;
    }
  }
  return null;
}

Future<void> _refreshWidget(
  LocalDate today,
  DailyAgenda agenda,
  String userId,
) async {
  final result = await HomeWidgetTodayTaskUpdater().update(
    today,
    agenda,
    userId: userId,
  );
  if (result case FailureResult<Unit>(:final failure)) {
    debugPrint('Today widget refresh failed: ${failure.message}');
  }
}
