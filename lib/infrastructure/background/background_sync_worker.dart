import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_daily_agenda_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_routine_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_sync_repository.dart';
import 'package:cadence_tasks/data/remote/firebase/firebase_sync_coordinator.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/domain/use_cases/get_daily_agenda.dart';
import 'package:cadence_tasks/features/synchronization/domain/sync_coordinator.dart';
import 'package:cadence_tasks/infrastructure/firebase/firebase_bootstrap.dart';
import 'package:cadence_tasks/infrastructure/notifications/local_notification_scheduler.dart';
import 'package:cadence_tasks/infrastructure/notifications/reminder_reconciler.dart';
import 'package:cadence_tasks/infrastructure/widgets/today_widget_updater.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

const cloudSyncTaskName = 'cadenceCloudSync';
const cloudSyncUniqueName = 'cadence-cloud-sync';
const agendaRefreshTaskName = 'cadenceAgendaRefresh';
const agendaRefreshUniqueName = 'cadence-agenda-refresh';
const legacyMissedAgendaUniqueName = 'cadence-missed-agenda-reconciliation';

Future<void> scheduleBackgroundCloudSync(
  FirebaseBootstrapState firebaseState,
) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    return;
  }

  await Workmanager().initialize(cadenceBackgroundDispatcher);
  await Workmanager().cancelByUniqueName(legacyMissedAgendaUniqueName);
  await Workmanager().registerPeriodicTask(
    agendaRefreshUniqueName,
    agendaRefreshTaskName,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    backoffPolicy: BackoffPolicy.exponential,
  );
  if (firebaseState is! FirebaseReady) {
    return;
  }

  await Workmanager().registerPeriodicTask(
    cloudSyncUniqueName,
    cloudSyncTaskName,
    frequency: const Duration(hours: 6),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    backoffPolicy: BackoffPolicy.exponential,
  );
}

@pragma('vm:entry-point')
void cadenceBackgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    if (taskName == agendaRefreshTaskName) {
      return _refreshAgendaInBackground();
    }
    if (taskName != cloudSyncTaskName) {
      return true;
    }

    WidgetsFlutterBinding.ensureInitialized();
    final firebaseState = await initializeFirebase();
    if (firebaseState is! FirebaseReady) {
      return true;
    }

    final user = await firebase_auth.FirebaseAuth.instance
        .authStateChanges()
        .first;
    if (user == null) {
      return true;
    }

    final database = AppDatabase();
    try {
      final localSyncRepository = DriftSyncRepository(database);
      await localSyncRepository.claimGuestData(user.uid);
      final result = await FirebaseSyncCoordinator(
        firestore: FirebaseFirestore.instance,
        database: database,
        userId: user.uid,
      ).synchronize();
      return result is Success<SyncSummary>;
    } finally {
      await database.close();
    }
  });
}

Future<bool> _refreshAgendaInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  final firebaseState = await initializeFirebase();
  var userId = DriftSyncRepository.guestUserId;
  firebase_auth.User? user;
  if (firebaseState is FirebaseReady) {
    user = await firebase_auth.FirebaseAuth.instance.authStateChanges().first;
    userId = user?.uid ?? userId;
  }

  final database = AppDatabase();
  try {
    if (user != null) {
      await DriftSyncRepository(database).claimGuestData(user.uid);
    }

    final routineRepository = DriftRoutineRepository(database, userId: userId);
    final oneOffTaskRepository = DriftOneOffTaskRepository(
      database,
      userId: userId,
    );
    final agendaRepository = DriftDailyAgendaRepository(
      routines: routineRepository,
      oneOffTasks: oneOffTaskRepository,
    );

    // Background work cannot show permission prompts, and a missing permission
    // should not make the periodic task retry.
    final reminderResult = await ReminderReconciler(
      repository: agendaRepository,
      scheduler: LocalNotificationScheduler(),
    ).reconcile(promptForPermissions: false);
    if (reminderResult case FailureResult<Unit>(:final failure)) {
      debugPrint('Background reminder update skipped: ${failure.message}');
    }

    final now = DateTime.now();
    final nowTimeResult = LocalTime.create(hour: now.hour, minute: now.minute);
    late final LocalTime nowTime;
    switch (nowTimeResult) {
      case FailureResult<LocalTime>():
        return false;
      case Success<LocalTime>(:final value):
        nowTime = value;
    }
    final agendaResult = await GetDailyAgenda(repository: agendaRepository)
        .execute(
          date: LocalDate.fromDateTime(now),
          nowDate: LocalDate.fromDateTime(now),
          nowTime: nowTime,
        );
    late final DailyAgenda agenda;
    switch (agendaResult) {
      case FailureResult<DailyAgenda>():
        return false;
      case Success<DailyAgenda>(:final value):
        agenda = value;
    }

    final widgetResult = await HomeWidgetTodayTaskUpdater().update(
      LocalDate.fromDateTime(now),
      agenda,
      userId: userId,
    );
    return widgetResult is Success<Unit>;
  } finally {
    await database.close();
  }
}
