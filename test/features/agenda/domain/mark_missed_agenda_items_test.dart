import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_routine_repository.dart';
import 'package:cadence_tasks/features/agenda/domain/use_cases/mark_missed_agenda_items.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/domain_test_factories.dart';

void main() {
  late AppDatabase database;
  late DateTime now;
  late DriftOneOffTaskRepository oneOffTasks;
  late DriftRoutineRepository routines;
  late MarkMissedAgendaItems markMissedItems;

  setUp(() {
    now = DateTime(2026, 11, 21, 8, 29);
    database = AppDatabase.forTesting(NativeDatabase.memory());
    oneOffTasks = DriftOneOffTaskRepository(database, clock: () => now);
    routines = DriftRoutineRepository(database, clock: () => now);
    markMissedItems = MarkMissedAgendaItems(
      routines: routines,
      oneOffTasks: oneOffTasks,
      clock: () => now,
    );
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'marks timed tasks and routine occurrences after the 30-minute grace',
    () async {
      final today = date(2026, 11, 21);
      final dueTask = oneOffTask(
        id: 'due',
        title: 'Due task',
        scheduledDate: today,
        scheduledTime: time(8, 0),
        durationMinutes: 120,
      );
      final untimedTask = oneOffTask(
        id: 'untimed',
        title: 'Untimed task',
        scheduledDate: today,
      );
      final completedTask = oneOffTask(
        id: 'completed',
        title: 'Completed task',
        scheduledDate: today,
        scheduledTime: time(8, 0),
        status: TaskStatus.completed,
        completedAtUtc: DateTime.utc(2026, 11, 21, 8, 15),
      );
      final dailyRoutine = routine(
        id: 'routine',
        title: 'Routine',
        startDate: today,
        targetTime: time(8, 0),
      );
      await oneOffTasks.save(dueTask);
      await oneOffTasks.save(untimedTask);
      await oneOffTasks.save(completedTask);
      await routines.save(dailyRoutine);

      expect(await markMissedItems.execute(), isA<Success<Unit>>());
      expect(
        valueOf(
          await oneOffTasks.getAllTasks(),
        ).singleWhere((task) => task.id == 'due').status,
        TaskStatus.pending,
      );

      now = DateTime(2026, 11, 21, 8, 30);
      expect(await markMissedItems.execute(), isA<Success<Unit>>());

      final tasks = valueOf(await oneOffTasks.getAllTasks());
      expect(
        tasks.singleWhere((task) => task.id == 'due').status,
        TaskStatus.missed,
      );
      expect(
        tasks.singleWhere((task) => task.id == 'untimed').status,
        TaskStatus.pending,
      );
      expect(
        tasks.singleWhere((task) => task.id == 'completed').status,
        TaskStatus.completed,
      );
      expect(
        valueOf(await routines.getAllOccurrenceStates()).single.status,
        TaskStatus.missed,
      );
    },
  );

  test(
    'respects a snooze and does not change a manually completed routine',
    () async {
      final today = date(2026, 11, 21);
      final snoozedTask = oneOffTask(
        id: 'snoozed',
        title: 'Snoozed task',
        scheduledDate: today,
        scheduledTime: time(8, 0),
        snoozedUntilUtc: DateTime(2026, 11, 21, 8, 45).toUtc(),
      );
      final completedRoutine = routine(
        id: 'completed-routine',
        title: 'Completed routine',
        startDate: today,
        targetTime: time(8, 0),
      );
      await oneOffTasks.save(snoozedTask);
      await routines.save(completedRoutine);
      await routines.saveOccurrenceState(
        occurrenceState(
          routineId: completedRoutine.id,
          occurrenceDate: today,
          status: TaskStatus.completed,
          completedAtUtc: DateTime.utc(2026, 11, 21, 8, 10),
        ),
      );

      expect(await markMissedItems.execute(), isA<Success<Unit>>());
      expect(
        valueOf(await oneOffTasks.getAllTasks()).single.status,
        TaskStatus.pending,
      );

      now = DateTime(2026, 11, 21, 9, 15);
      expect(await markMissedItems.execute(), isA<Success<Unit>>());
      expect(
        valueOf(await oneOffTasks.getAllTasks()).single.status,
        TaskStatus.missed,
      );
      expect(
        valueOf(await routines.getAllOccurrenceStates()).single.status,
        TaskStatus.completed,
      );
    },
  );

  test('marks a future routine occurrence moved to an overdue time', () async {
    final today = date(2026, 11, 21);
    final tomorrow = today.addDays(1);
    final futureRoutine = routine(
      id: 'moved-routine',
      title: 'Moved routine',
      startDate: tomorrow,
      targetTime: time(8, 0),
    );
    await routines.save(futureRoutine);
    await routines.saveOccurrenceState(
      occurrenceState(
        routineId: futureRoutine.id,
        occurrenceDate: tomorrow,
        rescheduledDate: today,
        rescheduledTime: time(8, 0),
      ),
    );

    now = DateTime(2026, 11, 21, 8, 30);
    expect(await markMissedItems.execute(), isA<Success<Unit>>());

    final states = valueOf(await routines.getAllOccurrenceStates());
    expect(states.single.status, TaskStatus.missed);
  });
}
