import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/app/undo_snack_bar.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/presentation/controllers/agenda_actions_controller.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:cadence_tasks/features/tasks/presentation/widgets/task_editor_sheet.dart';
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  // Null while the screen follows the current day.
  LocalDate? _pinnedDate;

  LocalDate get _selectedDate => _pinnedDate ?? ref.read(todayProvider);

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final selectedDate = _pinnedDate ?? today;
    final agenda = ref.watch(dailyAgendaProvider(selectedDate));

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(selectedDate == today ? 'Today' : 'Agenda'),
            Text(
              _formatDate(selectedDate),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Choose date',
            onPressed: _selectDate,
            icon: const Icon(Icons.calendar_month_outlined),
          ),
        ],
      ),
      body: agenda.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => _ErrorView(
          onRetry: () => ref.invalidate(dailyAgendaProvider(selectedDate)),
        ),
        data: _buildAgenda,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addTask,
        icon: const Icon(Icons.add),
        label: const Text('Add task'),
      ),
    );
  }

  Widget _buildAgenda(DailyAgenda agenda) {
    if (agenda.isEmpty) {
      return _EmptyAgenda(onAddTask: _addTask);
    }

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(dailyAgendaProvider(_selectedDate));
        await ref.read(dailyAgendaProvider(_selectedDate).future);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _AgendaSummary(agenda: agenda),
          if (agenda.carriedOver.isNotEmpty)
            _section(
              title: 'From earlier days',
              items: agenda.carriedOver,
              color: Theme.of(context).colorScheme.error,
              showDates: true,
            ),
          if (agenda.overdue.isNotEmpty)
            _section(
              title: 'Overdue',
              items: agenda.overdue,
              color: Theme.of(context).colorScheme.error,
            ),
          if (agenda.upcoming.isNotEmpty)
            _section(
              title: 'Upcoming',
              items: agenda.upcoming,
              color: Theme.of(context).colorScheme.primary,
            ),
          if (agenda.completed.isNotEmpty)
            _section(
              title: 'Completed',
              items: agenda.completed,
              color: Theme.of(context).colorScheme.tertiary,
            ),
          if (agenda.missed.isNotEmpty)
            _section(
              title: 'Not completed',
              items: agenda.missed,
              color: Theme.of(context).colorScheme.error,
            ),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required List<AgendaItem> items,
    required Color color,
    bool showDates = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(width: 8),
              Text(
                '${items.length}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in items)
            _AgendaItemCard(
              item: item,
              showDate: showDates,
              onEdit: () => _editTask(item),
              onComplete: () => _perform(item, _AgendaAction.complete),
              onSkip: () => _perform(item, _AgendaAction.skip),
              onSnooze: () => _perform(item, _AgendaAction.snooze),
              onReschedule: () => _reschedule(item),
              onMoveToToday: showDates
                  ? () => _perform(item, _AgendaAction.moveToToday)
                  : null,
              onUndo: () => _perform(item, _AgendaAction.undo),
              onDelete: () => _deleteTask(item),
            ),
        ],
      ),
    );
  }

  Future<void> _addTask() async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => TaskEditorSheet(initialDate: _selectedDate),
    );
  }

  Future<void> _editTask(AgendaItem item) async {
    late final Widget editor;
    if (item.kind == AgendaItemKind.oneOff) {
      final result = await ref
          .read(oneOffTaskRepositoryProvider)
          .getScheduledFor(item.scheduledDate);
      if (!mounted) {
        return;
      }
      switch (result) {
        case FailureResult(:final failure):
          _showError(failure.message);
          return;
        case Success(:final value):
          final matches = value.where((task) => task.id == item.sourceId);
          if (matches.isEmpty) {
            _showError(
              'This task is no longer available. Refresh and try again.',
            );
            return;
          }
          editor = TaskEditorSheet(task: matches.first);
      }
    } else {
      final result = await ref.read(routineRepositoryProvider).getAllRoutines();
      if (!mounted) {
        return;
      }
      switch (result) {
        case FailureResult(:final failure):
          _showError(failure.message);
          return;
        case Success(:final value):
          final matches = value.where((routine) => routine.id == item.sourceId);
          if (matches.isEmpty) {
            _showError(
              'This routine is no longer available. Refresh and try again.',
            );
            return;
          }
          editor = TaskEditorSheet(
            routine: matches.first,
            sourceOccurrence: item,
            initialDate: item.scheduledDate,
            initialTime: item.scheduledTime,
          );
      }
    }

    if (!mounted) {
      return;
    }
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => editor,
    );
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
      ),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) {
      return;
    }

    setState(() {
      final date = LocalDate.fromDateTime(selected);
      _pinnedDate = date == ref.read(todayProvider) ? null : date;
    });
  }

  Future<void> _perform(AgendaItem item, _AgendaAction action) async {
    if (action == _AgendaAction.edit) {
      await _editTask(item);
      return;
    }
    final AgendaActionsController controller = ref.read(
      agendaActionsControllerProvider,
    );
    late final Future<Result<Unit>> operation;
    switch (action) {
      case _AgendaAction.edit:
        return;
      case _AgendaAction.complete:
        operation = controller.setStatus(item, TaskStatus.completed);
        break;
      case _AgendaAction.skip:
        operation = controller.setStatus(item, TaskStatus.skipped);
        break;
      case _AgendaAction.snooze:
        operation = controller.snooze(item);
        break;
      case _AgendaAction.reschedule:
        await _reschedule(item);
        return;
      case _AgendaAction.undo:
        operation = controller.setStatus(item, TaskStatus.pending);
        break;
      case _AgendaAction.moveToToday:
        operation = controller.reschedule(item, date: ref.read(todayProvider));
        break;
      case _AgendaAction.delete:
        await _deleteTask(item);
        return;
    }
    final result = await operation;
    if (!mounted) {
      return;
    }

    switch (result) {
      case Success<Unit>():
        if (action == _AgendaAction.complete || action == _AgendaAction.skip) {
          showUndoSnackBar(
            context,
            message: action == _AgendaAction.complete
                ? 'Task completed.'
                : 'Task skipped.',
            onUndo: () => _undoStatus(item),
          );
        }
      case FailureResult<Unit>(:final failure):
        _showError(failure.message);
    }
  }

  Future<void> _undoStatus(AgendaItem item) async {
    final result = await ref
        .read(agendaActionsControllerProvider)
        .setStatus(item, TaskStatus.pending);
    if (!mounted) {
      return;
    }
    if (result case FailureResult<Unit>(:final failure)) {
      _showError(failure.message);
    }
  }

  Future<void> _reschedule(AgendaItem item) async {
    final selectedDate = await showDatePicker(
      context: context,
      initialDate: DateTime(
        item.scheduledDate.year,
        item.scheduledDate.month,
        item.scheduledDate.day,
      ),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selectedDate == null || !mounted) {
      return;
    }

    final initialTime = item.scheduledTime;
    final selectedTime = await showTimePicker(
      context: context,
      initialTime: initialTime == null
          ? TimeOfDay.now()
          : TimeOfDay(hour: initialTime.hour, minute: initialTime.minute),
    );
    if (selectedTime == null || !mounted) {
      return;
    }

    final timeResult = LocalTime.create(
      hour: selectedTime.hour,
      minute: selectedTime.minute,
    );
    late final LocalTime time;
    switch (timeResult) {
      case Success<LocalTime>(:final value):
        time = value;
        break;
      case FailureResult<LocalTime>(:final failure):
        _showError(failure.message);
        return;
    }
    final result = await ref
        .read(agendaActionsControllerProvider)
        .reschedule(
          item,
          date: LocalDate.fromDateTime(selectedDate),
          time: time,
        );
    if (!mounted) {
      return;
    }

    switch (result) {
      case Success<Unit>():
        ref.invalidate(dailyAgendaProvider(_selectedDate));
      case FailureResult<Unit>(:final failure):
        _showError(failure.message);
    }
  }

  Future<void> _deleteTask(AgendaItem item) async {
    if (item.kind != AgendaItemKind.oneOff) {
      return;
    }

    final snapshot = switch (await ref
        .read(oneOffTaskRepositoryProvider)
        .getScheduledFor(item.scheduledDate)) {
      Success<List<OneOffTask>>(:final value) => value.firstWhere(
        (task) => task.id == item.sourceId,
        orElse: () => throw StateError('Task ${item.sourceId} was not found.'),
      ),
      FailureResult<List<OneOffTask>>(:final failure) => throw StateError(
        failure.message,
      ),
    };

    final result = await ref
        .read(agendaActionsControllerProvider)
        .deleteOneOffTask(item);
    if (!mounted) {
      return;
    }
    switch (result) {
      case Success<Unit>():
        showUndoSnackBar(
          context,
          message: 'Task deleted.',
          onUndo: () => _restoreTask(snapshot),
        );
      case FailureResult<Unit>(:final failure):
        _showError(failure.message);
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
      _showError(failure.message);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatDate(LocalDate date) {
    return DateFormat(
      'EEEE, MMM d',
      'en_US',
    ).format(DateTime(date.year, date.month, date.day));
  }
}

class _AgendaSummary extends StatelessWidget {
  const _AgendaSummary({required this.agenda});

  final DailyAgenda agenda;

  @override
  Widget build(BuildContext context) {
    final pendingCount =
        agenda.carriedOver.length +
        agenda.overdue.length +
        agenda.upcoming.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              pendingCount == 0 ? Icons.check_circle_outline : Icons.bolt,
              color: Theme.of(context).colorScheme.primary,
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                pendingCount == 0
                    ? agenda.missed.isEmpty
                          ? 'You are all caught up'
                          : 'No pending items'
                    : '$pendingCount ${pendingCount == 1 ? 'item' : 'items'} '
                          'to take care of',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (agenda.completed.isNotEmpty)
              Text(
                '${agenda.completed.length} done',
                style: Theme.of(context).textTheme.labelMedium,
              ),
          ],
        ),
      ),
    );
  }
}

class _AgendaItemCard extends StatelessWidget {
  const _AgendaItemCard({
    required this.item,
    required this.onEdit,
    required this.onComplete,
    required this.onSkip,
    required this.onSnooze,
    required this.onReschedule,
    required this.onUndo,
    required this.onDelete,
    this.onMoveToToday,
    this.showDate = false,
  });

  final AgendaItem item;
  final VoidCallback onEdit;
  final VoidCallback onComplete;
  final VoidCallback onSkip;
  final VoidCallback onSnooze;
  final VoidCallback onReschedule;
  final VoidCallback onUndo;
  final VoidCallback onDelete;
  final VoidCallback? onMoveToToday;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final status = item.status;
    final leadingIcon = switch (status) {
      TaskStatus.completed => Icons.check_circle,
      TaskStatus.skipped => Icons.skip_next,
      TaskStatus.missed => Icons.error_outline,
      TaskStatus.pending =>
        item.kind == AgendaItemKind.routine
            ? Icons.repeat
            : Icons.check_circle_outline,
    };
    final subtitle = [
      if (showDate)
        DateFormat('EEE, MMM d', 'en_US').format(
          DateTime(
            item.scheduledDate.year,
            item.scheduledDate.month,
            item.scheduledDate.day,
          ),
        ),
      item.scheduledTime == null
          ? 'Any time'
          : TimeOfDay(
              hour: item.scheduledTime!.hour,
              minute: item.scheduledTime!.minute,
            ).format(context),
      item.kind == AgendaItemKind.routine ? 'Routine' : 'Task',
    ].join(' · ');

    final card = Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          leadingIcon,
          color: switch (status) {
            TaskStatus.completed => Theme.of(context).colorScheme.primary,
            TaskStatus.missed => Theme.of(context).colorScheme.error,
            TaskStatus.pending || TaskStatus.skipped => null,
          },
        ),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: status == TaskStatus.completed
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Text(subtitle),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (status == TaskStatus.pending)
              IconButton(
                tooltip: 'Complete',
                onPressed: onComplete,
                icon: const Icon(Icons.check),
              ),
            PopupMenuButton<_AgendaAction>(
              tooltip: 'Task actions',
              onSelected: (action) {
                switch (action) {
                  case _AgendaAction.edit:
                    onEdit();
                  case _AgendaAction.complete:
                    onComplete();
                  case _AgendaAction.skip:
                    onSkip();
                  case _AgendaAction.snooze:
                    onSnooze();
                  case _AgendaAction.reschedule:
                    onReschedule();
                  case _AgendaAction.moveToToday:
                    onMoveToToday?.call();
                  case _AgendaAction.undo:
                    onUndo();
                  case _AgendaAction.delete:
                    onDelete();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _AgendaAction.edit,
                  child: Text('Edit details'),
                ),
                if (status == TaskStatus.pending) ...[
                  const PopupMenuItem(
                    value: _AgendaAction.complete,
                    child: Text('Complete'),
                  ),
                  if (onMoveToToday != null)
                    const PopupMenuItem(
                      value: _AgendaAction.moveToToday,
                      child: Text('Move to today'),
                    ),
                  const PopupMenuItem(
                    value: _AgendaAction.snooze,
                    child: Text('Snooze 10 minutes'),
                  ),
                  const PopupMenuItem(
                    value: _AgendaAction.reschedule,
                    child: Text('Reschedule'),
                  ),
                  const PopupMenuItem(
                    value: _AgendaAction.skip,
                    child: Text('Skip'),
                  ),
                ] else
                  const PopupMenuItem(
                    value: _AgendaAction.undo,
                    child: Text('Mark as pending'),
                  ),
                if (item.kind == AgendaItemKind.oneOff)
                  const PopupMenuItem(
                    value: _AgendaAction.delete,
                    child: Text('Delete'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (status != TaskStatus.pending) {
      return card;
    }

    // Swipe left completes and swipe right skips. The item leaves this list
    // once the new status is saved, so the gesture never stays pending.
    return Dismissible(
      key: ValueKey<String>('agenda-${item.id}'),
      background: _swipeBackground(
        context,
        icon: Icons.skip_next,
        label: 'Skip',
        alignment: Alignment.centerLeft,
      ),
      secondaryBackground: _swipeBackground(
        context,
        icon: Icons.check,
        label: 'Complete',
        alignment: Alignment.centerRight,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.endToStart) {
          onComplete();
        } else {
          onSkip();
        }
        return false;
      },
      child: card,
    );
  }

  static Widget _swipeBackground(
    BuildContext context, {
    required IconData icon,
    required String label,
    required Alignment alignment,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      margin: const EdgeInsets.only(bottom: 8),
      color: colors.secondaryContainer,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: colors.onSecondaryContainer),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: colors.onSecondaryContainer)),
        ],
      ),
    );
  }
}

class _EmptyAgenda extends StatelessWidget {
  const _EmptyAgenda({required this.onAddTask});

  final VoidCallback onAddTask;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_available_outlined,
              size: 56,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Your day is clear',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Add a task or create a routine to start planning your day.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAddTask,
              icon: const Icon(Icons.add),
              label: const Text('Add a task'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            const Text(
              'The agenda could not be loaded.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _AgendaAction {
  edit,
  complete,
  skip,
  snooze,
  reschedule,
  moveToToday,
  undo,
  delete,
}
