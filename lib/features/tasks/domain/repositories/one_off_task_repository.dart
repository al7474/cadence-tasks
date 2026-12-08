import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';

abstract interface class OneOffTaskRepository {
  Future<Result<Unit>> save(OneOffTask task);

  Future<Result<Unit>> delete(String taskId);

  Future<Result<List<OneOffTask>>> getScheduledFor(LocalDate date);

  /// Returns tasks scheduled before [date] that are still open (pending, or
  /// missed under the retired automatic marking).
  Future<Result<List<OneOffTask>>> getUnresolvedBefore(LocalDate date);

  Future<Result<List<OneOffTask>>> getAllTasks();
}
