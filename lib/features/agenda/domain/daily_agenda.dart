import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';

final class DailyAgenda {
  DailyAgenda({
    required List<AgendaItem> overdue,
    required List<AgendaItem> upcoming,
    required List<AgendaItem> completed,
    List<AgendaItem> missed = const [],
    List<AgendaItem> carriedOver = const [],
  }) : overdue = List<AgendaItem>.unmodifiable(overdue),
       upcoming = List<AgendaItem>.unmodifiable(upcoming),
       completed = List<AgendaItem>.unmodifiable(completed),
       missed = List<AgendaItem>.unmodifiable(missed),
       carriedOver = List<AgendaItem>.unmodifiable(carriedOver);

  final List<AgendaItem> overdue;
  final List<AgendaItem> upcoming;
  final List<AgendaItem> completed;
  final List<AgendaItem> missed;

  /// Pending items from earlier days that are still worth acting on today.
  final List<AgendaItem> carriedOver;

  bool get isEmpty =>
      overdue.isEmpty &&
      upcoming.isEmpty &&
      completed.isEmpty &&
      missed.isEmpty &&
      carriedOver.isEmpty;

  DailyAgenda withCarriedOver(List<AgendaItem> items) {
    return DailyAgenda(
      overdue: overdue,
      upcoming: upcoming,
      completed: completed,
      missed: missed,
      carriedOver: items,
    );
  }
}
