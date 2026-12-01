import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class TasksScreen extends ConsumerWidget {
  const TasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(oneOffTasksProvider);
    final reconciliationError = ref.watch(
      missedTaskReconciliationErrorProvider,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Tasks')),
      body: tasks.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Tasks could not be loaded: $error'),
              TextButton(
                onPressed: () => ref.invalidate(oneOffTasksProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (items) => _buildTasks(context, ref, items, reconciliationError),
      ),
    );
  }

  Widget _buildTasks(
    BuildContext context,
    WidgetRef ref,
    List<OneOffTask> tasks,
    String? reconciliationError,
  ) {
    if (tasks.isEmpty && reconciliationError == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No one-time tasks yet. Add one from Today.'),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(oneOffTasksProvider);
        await ref.read(oneOffTasksProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (reconciliationError != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Automatic task updates failed: $reconciliationError',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          if (tasks.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No one-time tasks yet. Add one from Today.'),
            )
          else ...[
            Text(
              '${tasks.length} ${tasks.length == 1 ? 'task' : 'tasks'}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final task in tasks)
              _TaskCard(
                task: task,
                onDelete: () => _deleteTask(context, ref, task),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _deleteTask(
    BuildContext context,
    WidgetRef ref,
    OneOffTask task,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete task?'),
        content: Text(
          'Delete "${task.title}"? This removes it from your Tasks list '
          'and syncs the deletion.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }

    final result = await ref
        .read(agendaActionsControllerProvider)
        .deleteOneOffTask(
          AgendaItem(
            id: 'one-off:${task.id}',
            sourceId: task.id,
            sourceDate: task.scheduledDate,
            title: task.title,
            kind: AgendaItemKind.oneOff,
            scheduledDate: task.scheduledDate,
            scheduledTime: task.scheduledTime,
            durationMinutes: task.durationMinutes,
            status: task.status,
            reminderEnabled: task.reminderEnabled,
            completedAtUtc: task.completedAtUtc,
            snoozedUntilUtc: task.snoozedUntilUtc,
          ),
        );
    if (!context.mounted) {
      return;
    }

    ref.invalidate(oneOffTasksProvider);
    ref.invalidate(dailyAgendaProvider);
    switch (result) {
      case Success<Unit>():
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Task deleted.')));
      case FailureResult<Unit>(:final failure):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task, required this.onDelete});

  final OneOffTask task;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final time = task.scheduledTime;
    final date = DateTime(
      task.scheduledDate.year,
      task.scheduledDate.month,
      task.scheduledDate.day,
    );
    final details = <String>[
      DateFormat('EEE, MMM d, y', 'en_US').format(date),
      if (time != null)
        TimeOfDay(hour: time.hour, minute: time.minute).format(context),
      if (task.durationMinutes != null) '${task.durationMinutes} min',
    ];

    return Card(
      key: ValueKey<String>('one-off-task-${task.id}'),
      child: ListTile(
        leading: Icon(switch (task.status) {
          TaskStatus.pending => Icons.check_circle_outline,
          TaskStatus.completed => Icons.check_circle,
          TaskStatus.skipped => Icons.skip_next,
          TaskStatus.missed => Icons.error_outline,
        }),
        title: Text(task.title),
        subtitle: Text(details.join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(label: Text(_statusLabel(task.status))),
            IconButton(
              tooltip: 'Delete task',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }

  static String _statusLabel(TaskStatus status) {
    return switch (status) {
      TaskStatus.pending => 'Pending',
      TaskStatus.completed => 'Completed',
      TaskStatus.skipped => 'Skipped',
      TaskStatus.missed => 'Not completed',
    };
  }
}
