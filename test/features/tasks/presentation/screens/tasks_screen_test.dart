import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/core/application/ports/notification_scheduler.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/tasks/presentation/screens/tasks_screen.dart';
import 'package:drift/native.dart';
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/domain_test_factories.dart';

void main() {
  testWidgets('lists one-time tasks across their statuses', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftOneOffTaskRepository(database);
    final today = date(2026, 11, 21);
    await repository.save(
      oneOffTask(
        id: 'pending',
        title: 'Pending errand',
        scheduledDate: today,
        scheduledTime: time(9, 0),
      ),
    );
    await repository.save(
      oneOffTask(
        id: 'missed',
        title: 'Missed errand',
        scheduledDate: today,
        scheduledTime: time(10, 0),
        status: TaskStatus.missed,
      ),
    );
    await repository.save(
      oneOffTask(
        id: 'completed',
        title: 'Completed errand',
        scheduledDate: today,
        status: TaskStatus.completed,
        completedAtUtc: DateTime.now().toUtc(),
      ),
    );
    await repository.save(
      oneOffTask(
        id: 'skipped',
        title: 'Skipped errand',
        scheduledDate: today,
        status: TaskStatus.skipped,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          oneOffTaskRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: TasksScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending errand'), findsOneWidget);
    expect(find.text('Missed errand'), findsOneWidget);
    expect(find.text('Completed errand'), findsOneWidget);
    expect(find.text('Skipped errand'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    expect(find.text('Not completed'), findsOneWidget);
  });

  testWidgets('deletes pending and completed one-time tasks', (tester) async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = DriftOneOffTaskRepository(database);
    final today = date(2026, 11, 21);
    await repository.save(
      oneOffTask(
        id: 'pending-delete',
        title: 'Pending errand',
        scheduledDate: today,
      ),
    );
    await repository.save(
      oneOffTask(
        id: 'completed-delete',
        title: 'Completed errand',
        scheduledDate: today,
        status: TaskStatus.completed,
        completedAtUtc: DateTime.now().toUtc(),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          oneOffTaskRepositoryProvider.overrideWithValue(repository),
          notificationSchedulerProvider.overrideWithValue(
            _FakeNotificationScheduler(),
          ),
        ],
        child: const MaterialApp(home: TasksScreen()),
      ),
    );
    await tester.pumpAndSettle();

    for (final taskId in ['pending-delete', 'completed-delete']) {
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey<String>('one-off-task-$taskId')),
          matching: find.byTooltip('Delete task'),
        ),
      );
      await tester.pumpAndSettle();
    }

    expect(find.text('Pending errand'), findsNothing);
    expect(find.text('Completed errand'), findsNothing);
    expect(valueOf(await repository.getAllTasks()), isEmpty);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('Completed errand'), findsOneWidget);
    expect(valueOf(await repository.getAllTasks()).map((task) => task.id), [
      'completed-delete',
    ]);
  });
}

final class _FakeNotificationScheduler implements NotificationScheduler {
  @override
  Future<Result<Unit>> initialize({
    required void Function(NotificationAction action) onAction,
  }) async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> requestPermissions() async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> scheduleReminder(AgendaItem item) async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> cancelReminder(String itemId) async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> cancelRoutineReminders(String routineId) async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> cancelAllReminders() async {
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> syncReminders(
    List<AgendaItem> items, {
    bool promptForPermissions = true,
  }) async {
    return const Success<Unit>(Unit.value);
  }
}
