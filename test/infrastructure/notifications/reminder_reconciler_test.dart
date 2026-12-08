import 'package:cadence_tasks/core/application/ports/notification_scheduler.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_daily_agenda_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_routine_repository.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/infrastructure/notifications/local_notification_scheduler.dart';
import 'package:cadence_tasks/infrastructure/notifications/reminder_reconciler.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/domain_test_factories.dart';

void main() {
  group('ReminderReconciler', () {
    late AppDatabase database;
    late DriftRoutineRepository routines;
    late DriftOneOffTaskRepository oneOffTasks;
    late _RecordingScheduler scheduler;
    late ReminderReconciler reconciler;
    final now = DateTime(2026, 11, 21, 7);
    final today = date(2026, 11, 21);

    setUp(() {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      routines = DriftRoutineRepository(database, clock: () => now);
      oneOffTasks = DriftOneOffTaskRepository(database, clock: () => now);
      scheduler = _RecordingScheduler();
      reconciler = ReminderReconciler(
        repository: DriftDailyAgendaRepository(
          routines: routines,
          oneOffTasks: oneOffTasks,
        ),
        scheduler: scheduler,
        clock: () => now,
      );
    });

    tearDown(() async {
      await database.close();
    });

    test('schedules upcoming reminders inside the short window only', () async {
      await routines.save(
        routine(
          id: 'daily',
          title: 'Daily',
          startDate: today,
          targetTime: time(8, 0),
        ),
      );
      await routines.save(
        routine(
          id: 'quiet',
          title: 'Quiet',
          startDate: today,
          targetTime: time(9, 0),
          reminderEnabled: false,
        ),
      );
      await oneOffTasks.save(
        oneOffTask(
          id: 'past',
          title: 'Past',
          scheduledDate: today,
          scheduledTime: time(6, 0),
          reminderEnabled: true,
        ),
      );

      expect(await reconciler.reconcile(), isA<Success<Unit>>());

      expect(
        scheduler.synced.map((item) => '${item.title} ${item.scheduledDate}'),
        ['Daily 2026-11-21', 'Daily 2026-11-22', 'Daily 2026-11-23'],
      );
    });

    test('keeps the soonest reminders when the cap is reached', () async {
      for (var index = 0; index < 70; index++) {
        await routines.save(
          routine(
            id: 'routine-$index',
            title: 'Routine $index',
            startDate: today,
            targetTime: time(8, 0),
          ),
        );
      }

      expect(await reconciler.reconcile(), isA<Success<Unit>>());

      final synced = scheduler.synced;
      expect(synced, hasLength(ReminderReconciler.maxScheduledReminders));
      expect(
        synced.where((item) => item.scheduledDate == today.addDays(2)),
        hasLength(ReminderReconciler.maxScheduledReminders - 140),
      );
    });
  });

  test('reminder sync only changes reminders that differ', () {
    AgendaItem item(String id, {int hour = 8}) => AgendaItem(
      id: id,
      sourceId: id,
      sourceDate: date(2026, 11, 21),
      title: id,
      kind: AgendaItemKind.oneOff,
      scheduledDate: date(2026, 11, 21),
      scheduledTime: time(hour, 0),
      status: TaskStatus.pending,
      reminderEnabled: true,
    );
    final unchanged = LocalNotificationScheduler.pendingRequestFor(
      item('unchanged'),
    );
    final moved = LocalNotificationScheduler.pendingRequestFor(item('moved'));
    final removed = LocalNotificationScheduler.pendingRequestFor(
      item('removed'),
    );

    final plan = LocalNotificationScheduler.planReminderSync(
      pending: [
        (unchanged.id, unchanged.payload),
        (moved.id, moved.payload),
        (removed.id, removed.payload),
      ],
      items: [item('unchanged'), item('moved', hour: 9), item('new')],
    );

    expect(plan.cancelIds, [removed.id]);
    expect(plan.schedule.map((item) => item.id), ['moved', 'new']);
  });
}

final class _RecordingScheduler implements NotificationScheduler {
  List<AgendaItem> synced = const [];

  @override
  Future<Result<Unit>> syncReminders(
    List<AgendaItem> items, {
    bool promptForPermissions = true,
  }) async {
    synced = items;
    return const Success<Unit>(Unit.value);
  }

  @override
  Future<Result<Unit>> initialize({
    required void Function(NotificationAction action) onAction,
  }) async => const Success<Unit>(Unit.value);

  @override
  Future<Result<Unit>> requestPermissions() async =>
      const Success<Unit>(Unit.value);

  @override
  Future<Result<Unit>> scheduleReminder(AgendaItem item) async =>
      const Success<Unit>(Unit.value);

  @override
  Future<Result<Unit>> cancelReminder(String itemId) async =>
      const Success<Unit>(Unit.value);

  @override
  Future<Result<Unit>> cancelRoutineReminders(String routineId) async =>
      const Success<Unit>(Unit.value);

  @override
  Future<Result<Unit>> cancelAllReminders() async =>
      const Success<Unit>(Unit.value);
}
