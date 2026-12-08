import 'dart:async';

import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/domain_test_factories.dart';

void main() {
  test(
    'one-off task list emits when a task is saved, without invalidation',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);
      final repository = DriftOneOffTaskRepository(database);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(database),
          oneOffTaskRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(container.dispose);

      final saved = Completer<List<OneOffTask>>();
      container.listen(oneOffTasksProvider, (_, next) {
        final tasks = next.valueOrNull;
        if (tasks != null && tasks.isNotEmpty && !saved.isCompleted) {
          saved.complete(tasks);
        }
      });

      await repository.save(
        oneOffTask(
          id: 'reactive',
          title: 'Reactive task',
          scheduledDate: date(2026, 11, 21),
        ),
      );

      final tasks = await saved.future.timeout(const Duration(seconds: 5));
      expect(tasks.single.title, 'Reactive task');
    },
  );
}
