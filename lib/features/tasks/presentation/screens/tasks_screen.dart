import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/app/undo_snack_bar.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';
import 'package:cadence_tasks/features/routines/presentation/widgets/routine_card.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:cadence_tasks/features/tasks/presentation/widgets/task_editor_sheet.dart';
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

enum _TaskFilter { all, open, done, routines }

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  _TaskFilter _filter = _TaskFilter.all;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(oneOffTasksProvider);
    final routines = ref.watch(routinesProvider);
    final creatingRoutine = _filter == _TaskFilter.routines;

    return Scaffold(
      appBar: AppBar(title: const Text('Tasks')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            creatingRoutine ? openRoutineEditor(context) : _addTask(context),
        icon: const Icon(Icons.add),
        label: Text(creatingRoutine ? 'New routine' : 'New task'),
      ),
      body: _body(context, tasks, routines),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncValue<List<OneOffTask>> tasks,
    AsyncValue<List<RoutineTemplate>> routines,
  ) {
    final oneOff = tasks.valueOrNull;
    final routineItems = routines.valueOrNull;
    if (oneOff == null || routineItems == null) {
      if (tasks.hasError || routines.hasError) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Tasks could not be loaded: ${tasks.error ?? routines.error}',
              ),
              TextButton(
                onPressed: () {
                  ref.invalidate(oneOffTasksProvider);
                  ref.invalidate(routinesProvider);
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return _buildItems(context, oneOff, routineItems);
  }

  List<OneOffTask> _visibleTasks(List<OneOffTask> tasks) {
    final query = _query.trim().toLowerCase();
    return tasks
        .where((task) {
          final matchesFilter = switch (_filter) {
            _TaskFilter.all => true,
            _TaskFilter.open =>
              task.status == TaskStatus.pending ||
                  task.status == TaskStatus.missed,
            _TaskFilter.done => task.status == TaskStatus.completed,
            _TaskFilter.routines => false,
          };
          return matchesFilter &&
              (query.isEmpty || task.title.toLowerCase().contains(query));
        })
        .toList(growable: false);
  }

  Widget _buildItems(
    BuildContext context,
    List<OneOffTask> tasks,
    List<RoutineTemplate> routines,
  ) {
    final visibleTasks = _visibleTasks(tasks);
    final visibleRoutines = _visibleRoutines(routines);
    final visibleCount = visibleTasks.length + visibleRoutines.length;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(oneOffTasksProvider);
        ref.invalidate(routinesProvider);
        await ref.read(oneOffTasksProvider.future);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search tasks',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final filter in _TaskFilter.values)
                ChoiceChip(
                  label: Text(_filterLabel(filter)),
                  selected: _filter == filter,
                  onSelected: (_) => setState(() => _filter = filter),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (visibleCount == 0)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                tasks.isEmpty && routines.isEmpty
                    ? 'Nothing here yet. Add a task or a routine.'
                    : 'No items match these filters.',
              ),
            )
          else ...[
            Text(
              '$visibleCount ${visibleCount == 1 ? 'item' : 'items'}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            for (final task in visibleTasks)
              _TaskCard(task: task, onDelete: () => _deleteTask(task)),
            for (final routine in visibleRoutines)
              RoutineCard(
                routine: routine,
                onTap: () => openRoutineEditor(context, routine: routine),
                onToggle: (enabled) =>
                    setRoutineEnabled(context, ref, routine, enabled),
                onDelete: () => deleteRoutine(context, ref, routine),
              ),
          ],
        ],
      ),
    );
  }

  List<RoutineTemplate> _visibleRoutines(List<RoutineTemplate> routines) {
    // Routines have no open or done state, so the status filters hide them.
    if (_filter == _TaskFilter.open || _filter == _TaskFilter.done) {
      return const [];
    }
    final query = _query.trim().toLowerCase();
    return routines
        .where(
          (routine) =>
              query.isEmpty || routine.title.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  Future<void> _addTask(BuildContext context) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) =>
          TaskEditorSheet(initialDate: LocalDate.fromDateTime(DateTime.now())),
    );
  }

  static String _filterLabel(_TaskFilter filter) {
    return switch (filter) {
      _TaskFilter.all => 'All',
      _TaskFilter.open => 'Open',
      _TaskFilter.done => 'Done',
      _TaskFilter.routines => 'Routines',
    };
  }

  Future<void> _deleteTask(OneOffTask task) async {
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
    if (!mounted) {
      return;
    }

    switch (result) {
      case Success<Unit>():
        showUndoSnackBar(
          context,
          message: 'Task deleted.',
          onUndo: () => _restoreTask(task),
        );
      case FailureResult<Unit>(:final failure):
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _restoreTask(OneOffTask task) async {
    final result = await ref
        .read(agendaActionsControllerProvider)
        .restoreOneOffTask(task);
    if (!mounted) {
      return;
    }
    if (result case FailureResult<Unit>(:final failure)) {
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
