import 'package:cadence_tasks/core/application/ports/notification_scheduler.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda_builder.dart';
import 'package:cadence_tasks/features/agenda/domain/repositories/daily_agenda_repository.dart';
import 'package:cadence_tasks/features/routines/domain/routine_occurrence_state.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:flutter/foundation.dart';

final class ReminderReconciler {
  ReminderReconciler({
    required DailyAgendaRepository repository,
    required NotificationScheduler scheduler,
    DateTime Function()? clock,
  }) : _repository = repository,
       _scheduler = scheduler,
       _clock = clock ?? DateTime.now;

  /// Reminders are scheduled only a few days ahead, and capped, to stay well
  /// below Android's limit of 500 pending alarms per app. Opening the app and
  /// the periodic background refresh move the window forward.
  static const horizonDays = 3;
  static const maxScheduledReminders = 200;

  final DailyAgendaRepository _repository;
  final NotificationScheduler _scheduler;
  final DateTime Function() _clock;
  final DailyAgendaBuilder _builder = const DailyAgendaBuilder();

  Future<Result<Unit>> reconcile({bool promptForPermissions = true}) async {
    if (kIsWeb) {
      return const Success<Unit>(Unit.value);
    }

    final routinesResult = await _repository.getEnabledRoutines();
    late final List<RoutineTemplate> routines;
    switch (routinesResult) {
      case FailureResult<List<RoutineTemplate>>(:final failure):
        return FailureResult<Unit>(failure);
      case Success<List<RoutineTemplate>>(:final value):
        routines = value;
    }

    final now = _clock().toLocal();
    final nowDate = LocalDate.fromDateTime(now);
    final nowTimeResult = LocalTime.fromMinutesSinceMidnight(
      now.hour * 60 + now.minute,
    );
    late final LocalTime nowTime;
    switch (nowTimeResult) {
      case FailureResult<LocalTime>(:final failure):
        return FailureResult<Unit>(failure);
      case Success<LocalTime>(:final value):
        nowTime = value;
    }

    final reminders = <({AgendaItem item, DateTime scheduledAt})>[];
    for (var offset = 0; offset < horizonDays; offset++) {
      final date = nowDate.addDays(offset);
      final statesResult = await _repository.getOccurrenceStatesAffecting(date);
      late final List<RoutineOccurrenceState> states;
      switch (statesResult) {
        case FailureResult<List<RoutineOccurrenceState>>(:final failure):
          return FailureResult<Unit>(failure);
        case Success<List<RoutineOccurrenceState>>(:final value):
          states = value;
      }

      final tasksResult = await _repository.getOneOffTasksFor(date);
      late final List<OneOffTask> tasks;
      switch (tasksResult) {
        case FailureResult<List<OneOffTask>>(:final failure):
          return FailureResult<Unit>(failure);
        case Success<List<OneOffTask>>(:final value):
          tasks = value;
      }

      final agenda = _builder.build(
        forDate: date,
        nowDate: nowDate,
        nowTime: nowTime,
        routines: routines,
        occurrenceStates: states,
        oneOffTasks: tasks,
      );
      for (final item in [...agenda.overdue, ...agenda.upcoming]) {
        final scheduledAt = _scheduledAt(item);
        if (item.status == TaskStatus.pending &&
            (item.reminderEnabled || item.snoozedUntilUtc != null) &&
            scheduledAt != null &&
            scheduledAt.isAfter(now)) {
          reminders.add((item: item, scheduledAt: scheduledAt));
        }
      }
    }

    reminders.sort((first, second) {
      return first.scheduledAt.compareTo(second.scheduledAt);
    });
    return _scheduler.syncReminders([
      for (final reminder in reminders.take(maxScheduledReminders))
        reminder.item,
    ], promptForPermissions: promptForPermissions);
  }

  static DateTime? _scheduledAt(AgendaItem item) {
    final time = item.scheduledTime;
    if (time == null) {
      return null;
    }
    return DateTime(
      item.scheduledDate.year,
      item.scheduledDate.month,
      item.scheduledDate.day,
      time.hour,
      time.minute,
    );
  }
}
