import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/routines/domain/recurrence_engine.dart';
import 'package:cadence_tasks/features/routines/domain/repositories/routine_repository.dart';
import 'package:cadence_tasks/features/routines/domain/routine_occurrence_state.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:cadence_tasks/features/tasks/domain/repositories/one_off_task_repository.dart';

final class MarkMissedAgendaItems {
  MarkMissedAgendaItems({
    required RoutineRepository routines,
    required OneOffTaskRepository oneOffTasks,
    DateTime Function()? clock,
  }) : _routines = routines,
       _oneOffTasks = oneOffTasks,
       _clock = clock ?? DateTime.now;

  static const _gracePeriod = Duration(minutes: 30);

  final RoutineRepository _routines;
  final OneOffTaskRepository _oneOffTasks;
  final DateTime Function() _clock;

  Future<Result<Unit>> execute() async {
    final now = _clock().toLocal();
    final nowDate = LocalDate.fromDateTime(now);

    final tasksResult = await _oneOffTasks.getAllTasks();
    late final List<OneOffTask> tasks;
    switch (tasksResult) {
      case FailureResult<List<OneOffTask>>(:final failure):
        return FailureResult<Unit>(failure);
      case Success<List<OneOffTask>>(:final value):
        tasks = value;
    }

    for (final task in tasks) {
      final scheduledTime = task.scheduledTime;
      if (task.status != TaskStatus.pending ||
          scheduledTime == null ||
          !_isPastGracePeriod(
            now: now,
            scheduledDate: task.scheduledDate,
            scheduledTime: scheduledTime,
            snoozedUntilUtc: task.snoozedUntilUtc,
          )) {
        continue;
      }

      final missedTaskResult = OneOffTask.create(
        id: task.id,
        title: task.title,
        notes: task.notes,
        scheduledDate: task.scheduledDate,
        scheduledTime: scheduledTime,
        durationMinutes: task.durationMinutes,
        reminderEnabled: task.reminderEnabled,
        status: TaskStatus.missed,
      );
      late final OneOffTask missedTask;
      switch (missedTaskResult) {
        case FailureResult<OneOffTask>(:final failure):
          return FailureResult<Unit>(failure);
        case Success<OneOffTask>(:final value):
          missedTask = value;
      }

      final saved = await _oneOffTasks.save(missedTask);
      if (saved case FailureResult<Unit>()) {
        return saved;
      }
    }

    final routinesResult = await _routines.getEnabledRoutines();
    late final List<RoutineTemplate> routines;
    switch (routinesResult) {
      case FailureResult<List<RoutineTemplate>>(:final failure):
        return FailureResult<Unit>(failure);
      case Success<List<RoutineTemplate>>(:final value):
        routines = value;
    }

    final statesResult = await _routines.getAllOccurrenceStates();
    late final List<RoutineOccurrenceState> states;
    switch (statesResult) {
      case FailureResult<List<RoutineOccurrenceState>>(:final failure):
        return FailureResult<Unit>(failure);
      case Success<List<RoutineOccurrenceState>>(:final value):
        states = value;
    }

    final statesByKey = <String, RoutineOccurrenceState>{
      for (final state in states)
        _stateKey(state.routineId, state.occurrenceDate): state,
    };
    final statesByRoutine = <String, List<RoutineOccurrenceState>>{};
    for (final state in states) {
      statesByRoutine.putIfAbsent(state.routineId, () => []).add(state);
    }

    for (final routine in routines) {
      final occurrenceDates = <LocalDate>{
        ...RecurrenceEngine.datesBetween(
          routine,
          start: routine.startDate,
          end: nowDate,
        ),
        for (final state
            in statesByRoutine[routine.id] ?? const <RoutineOccurrenceState>[])
          if (state.rescheduledDate != null &&
              !state.rescheduledDate!.isAfter(nowDate))
            state.occurrenceDate,
      }.toList()..sort((first, second) => first.compareTo(second));

      for (final occurrenceDate in occurrenceDates) {
        final state = statesByKey[_stateKey(routine.id, occurrenceDate)];
        if (state != null && state.status != TaskStatus.pending) {
          continue;
        }

        final scheduledDate = state?.rescheduledDate ?? occurrenceDate;
        final scheduledTime = state?.rescheduledTime ?? routine.targetTime;
        if (!_isPastGracePeriod(
          now: now,
          scheduledDate: scheduledDate,
          scheduledTime: scheduledTime,
          snoozedUntilUtc: state?.snoozedUntilUtc,
        )) {
          continue;
        }

        final missedStateResult = RoutineOccurrenceState.create(
          routineId: routine.id,
          occurrenceDate: occurrenceDate,
          status: TaskStatus.missed,
          rescheduledDate: state?.rescheduledDate,
          rescheduledTime: state?.rescheduledTime,
        );
        late final RoutineOccurrenceState missedState;
        switch (missedStateResult) {
          case FailureResult<RoutineOccurrenceState>(:final failure):
            return FailureResult<Unit>(failure);
          case Success<RoutineOccurrenceState>(:final value):
            missedState = value;
        }

        final saved = await _routines.saveOccurrenceState(missedState);
        if (saved case FailureResult<Unit>()) {
          return saved;
        }
      }
    }

    return const Success<Unit>(Unit.value);
  }

  static bool _isPastGracePeriod({
    required DateTime now,
    required LocalDate scheduledDate,
    required LocalTime scheduledTime,
    DateTime? snoozedUntilUtc,
  }) {
    var dueAt = DateTime(
      scheduledDate.year,
      scheduledDate.month,
      scheduledDate.day,
      scheduledTime.hour,
      scheduledTime.minute,
    );
    final snoozedUntil = snoozedUntilUtc?.toLocal();
    if (snoozedUntil != null && snoozedUntil.isAfter(dueAt)) {
      dueAt = snoozedUntil;
    }

    return !now.isBefore(dueAt.add(_gracePeriod));
  }

  static String _stateKey(String routineId, LocalDate date) {
    return '$routineId:${date.iso8601}';
  }
}
