import { after, test } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, setDoc, updateDoc } from 'firebase/firestore';

const projectId = 'demo-cadence-tasks-rules';
const testEnvironment = await initializeTestEnvironment({
  projectId,
  firestore: {
    rules: readFileSync(new URL('../../firestore.rules', import.meta.url), 'utf8'),
  },
});

after(async () => {
  await testEnvironment.cleanup();
});

test('users can create, update, and delete only their own task documents', async () => {
  await testEnvironment.clearFirestore();

  const ownerId = 'owner-1';
  const otherUserId = 'owner-2';
  const ownerFirestore = testEnvironment.authenticatedContext(ownerId).firestore();
  const otherFirestore = testEnvironment
    .authenticatedContext(otherUserId)
    .firestore();
  const taskReference = doc(
    ownerFirestore,
    `users/${ownerId}/oneOffTasks/task-1`,
  );
  const otherTaskReference = doc(
    otherFirestore,
    `users/${ownerId}/oneOffTasks/task-1`,
  );
  const task = {
    userId: ownerId,
    id: 'task-1',
    title: 'Review release notes',
    notes: null,
    scheduledDate: '2026-11-22',
    scheduledTimeMinutes: null,
    durationMinutes: null,
    reminderEnabled: false,
    status: 'pending',
    completedAtUtcMillis: null,
    snoozedUntilUtcMillis: null,
    updatedAtUtcMillis: 100,
    deletedAtUtcMillis: null,
    mutationId: 'mutation-1',
  };

  await assertSucceeds(setDoc(taskReference, task));
  await assertSucceeds(getDoc(taskReference));
  await assertFails(getDoc(otherTaskReference));
  await assertFails(
    setDoc(doc(ownerFirestore, `users/${otherUserId}/oneOffTasks/task-2`), {
      ...task,
      id: 'task-2',
    }),
  );

  await assertSucceeds(
    updateDoc(taskReference, {
      title: 'Review updated release notes',
      updatedAtUtcMillis: 200,
      mutationId: 'mutation-2',
    }),
  );
  await assertSucceeds(
    updateDoc(taskReference, {
      status: 'missed',
      updatedAtUtcMillis: 250,
      mutationId: 'mutation-2b',
    }),
  );
  await assertFails(
    updateDoc(taskReference, {
      title: 'Stale update',
      updatedAtUtcMillis: 50,
      mutationId: 'mutation-3',
    }),
  );
  await assertFails(deleteDoc(otherTaskReference));
  await assertSucceeds(deleteDoc(taskReference));

  const routineReference = doc(
    ownerFirestore,
    `users/${ownerId}/routineTemplates/routine-1`,
  );
  const otherRoutineReference = doc(
    otherFirestore,
    `users/${ownerId}/routineTemplates/routine-1`,
  );
  await assertSucceeds(
    setDoc(routineReference, {
      userId: ownerId,
      id: 'routine-1',
      title: 'Morning walk',
      notes: null,
      startDate: '2026-11-22',
      endDate: null,
      targetTimeMinutes: 480,
      durationMinutes: null,
      recurrenceKind: 'daily',
      weekdaysMask: 0,
      intervalDays: null,
      reminderEnabled: false,
      isEnabled: true,
      updatedAtUtcMillis: 100,
      deletedAtUtcMillis: null,
      mutationId: 'routine-mutation-1',
    }),
  );
  await assertSucceeds(
    setDoc(doc(ownerFirestore, `users/${ownerId}/routineTemplates/monthly-1`), {
      userId: ownerId,
      id: 'monthly-1',
      title: 'Monthly review',
      notes: null,
      startDate: '2026-01-31',
      endDate: null,
      targetTimeMinutes: 540,
      durationMinutes: null,
      recurrenceKind: 'monthly',
      weekdaysMask: 0,
      intervalDays: null,
      reminderEnabled: false,
      isEnabled: true,
      updatedAtUtcMillis: 100,
      deletedAtUtcMillis: null,
      mutationId: 'monthly-mutation-1',
    }),
  );
  await assertFails(deleteDoc(otherRoutineReference));
  await assertSucceeds(deleteDoc(routineReference));

  const occurrenceReference = doc(
    ownerFirestore,
    `users/${ownerId}/routineOccurrenceLogs/routine-1:2026-11-22`,
  );
  const otherOccurrenceReference = doc(
    otherFirestore,
    `users/${ownerId}/routineOccurrenceLogs/routine-1:2026-11-22`,
  );
  await assertSucceeds(
    setDoc(occurrenceReference, {
      userId: ownerId,
      routineId: 'routine-1',
      occurrenceDate: '2026-11-22',
      status: 'pending',
      completedAtUtcMillis: null,
      snoozedUntilUtcMillis: null,
      rescheduledDate: null,
      rescheduledTimeMinutes: null,
      updatedAtUtcMillis: 100,
      deletedAtUtcMillis: null,
      mutationId: 'occurrence-mutation-1',
    }),
  );
  await assertSucceeds(
    updateDoc(occurrenceReference, {
      status: 'missed',
      updatedAtUtcMillis: 200,
      mutationId: 'occurrence-mutation-2',
    }),
  );
  await assertFails(deleteDoc(otherOccurrenceReference));
  await assertSucceeds(deleteDoc(occurrenceReference));
});

test('unauthenticated clients cannot access user task documents', async () => {
  await testEnvironment.clearFirestore();

  const anonymousFirestore = testEnvironment.unauthenticatedContext().firestore();
  await assertFails(
    getDoc(doc(anonymousFirestore, 'users/owner-1/oneOffTasks/task-1')),
  );
  await assertFails(
    setDoc(doc(anonymousFirestore, 'users/owner-1/oneOffTasks/task-1'), {
      userId: 'owner-1',
      id: 'task-1',
      title: 'Unauthorized',
      scheduledDate: '2026-11-22',
      reminderEnabled: false,
      status: 'pending',
      updatedAtUtcMillis: 100,
      mutationId: 'mutation-1',
    }),
  );
});

test('task titles and notes have a maximum length', async () => {
  await testEnvironment.clearFirestore();

  const ownerId = 'length-owner';
  const firestore = testEnvironment.authenticatedContext(ownerId).firestore();
  const task = {
    userId: ownerId,
    id: 'length-task',
    title: 'Call the bank',
    notes: null,
    scheduledDate: '2026-11-24',
    scheduledTimeMinutes: null,
    durationMinutes: null,
    reminderEnabled: false,
    status: 'pending',
    completedAtUtcMillis: null,
    snoozedUntilUtcMillis: null,
    updatedAtUtcMillis: 100,
    deletedAtUtcMillis: null,
    mutationId: 'length-mutation-1',
  };
  const taskReference = doc(firestore, `users/${ownerId}/oneOffTasks/length-task`);

  await assertSucceeds(setDoc(taskReference, task));
  await assertFails(
    setDoc(taskReference, {
      ...task,
      title: 'x'.repeat(201),
      updatedAtUtcMillis: 101,
      mutationId: 'length-mutation-2',
    }),
  );
  await assertFails(
    setDoc(taskReference, {
      ...task,
      notes: 'x'.repeat(2001),
      updatedAtUtcMillis: 101,
      mutationId: 'length-mutation-3',
    }),
  );
});

test('calendar task durations require a timed start and must end before midnight', async () => {
  await testEnvironment.clearFirestore();

  const ownerId = 'duration-owner';
  const firestore = testEnvironment.authenticatedContext(ownerId).firestore();
  const baseTask = {
    userId: ownerId,
    title: 'Focus session',
    notes: null,
    scheduledDate: '2026-11-24',
    reminderEnabled: false,
    status: 'pending',
    completedAtUtcMillis: null,
    snoozedUntilUtcMillis: null,
    updatedAtUtcMillis: 100,
    deletedAtUtcMillis: null,
    mutationId: 'duration-mutation-1',
  };

  await assertSucceeds(
    setDoc(doc(firestore, `users/${ownerId}/oneOffTasks/timed-task`), {
      ...baseTask,
      id: 'timed-task',
      scheduledTimeMinutes: 600,
      durationMinutes: 90,
    }),
  );
  await assertFails(
    setDoc(doc(firestore, `users/${ownerId}/oneOffTasks/untimed-duration`), {
      ...baseTask,
      id: 'untimed-duration',
      scheduledTimeMinutes: null,
      durationMinutes: 30,
    }),
  );
  await assertFails(
    setDoc(doc(firestore, `users/${ownerId}/oneOffTasks/overnight-task`), {
      ...baseTask,
      id: 'overnight-task',
      scheduledTimeMinutes: 1430,
      durationMinutes: 30,
    }),
  );

  await assertSucceeds(
    setDoc(doc(firestore, `users/${ownerId}/routineTemplates/timed-routine`), {
      userId: ownerId,
      id: 'timed-routine',
      title: 'Reading',
      notes: null,
      startDate: '2026-11-24',
      endDate: null,
      targetTimeMinutes: 1320,
      durationMinutes: 120,
      recurrenceKind: 'daily',
      weekdaysMask: 0,
      intervalDays: null,
      reminderEnabled: false,
      isEnabled: true,
      updatedAtUtcMillis: 100,
      deletedAtUtcMillis: null,
      mutationId: 'routine-duration-1',
    }),
  );
  await assertFails(
    setDoc(
      doc(firestore, `users/${ownerId}/routineTemplates/overnight-routine`),
      {
        userId: ownerId,
        id: 'overnight-routine',
        title: 'Reading',
        notes: null,
        startDate: '2026-11-24',
        endDate: null,
        targetTimeMinutes: 1380,
        durationMinutes: 90,
        recurrenceKind: 'daily',
        weekdaysMask: 0,
        intervalDays: null,
        reminderEnabled: false,
        isEnabled: true,
        updatedAtUtcMillis: 100,
        deletedAtUtcMillis: null,
        mutationId: 'routine-duration-2',
      },
    ),
  );
});

test('calendar display hours sync only to their authenticated account', async () => {
  await testEnvironment.clearFirestore();

  const ownerId = 'calendar-owner';
  const ownerFirestore = testEnvironment.authenticatedContext(ownerId).firestore();
  const otherFirestore = testEnvironment
    .authenticatedContext('calendar-other')
    .firestore();
  const preferencePath = `users/${ownerId}/calendarPreferences/display-hours`;
  const ownerReference = doc(ownerFirestore, preferencePath);
  const otherReference = doc(otherFirestore, preferencePath);
  const preference = {
    userId: ownerId,
    id: 'display-hours',
    startHour: 6,
    endHour: 22,
    updatedAtUtcMillis: 100,
    deletedAtUtcMillis: null,
    mutationId: 'calendar-mutation-1',
  };

  await assertSucceeds(setDoc(ownerReference, preference));
  await assertSucceeds(getDoc(ownerReference));
  await assertFails(getDoc(otherReference));
  await assertFails(
    setDoc(doc(ownerFirestore, `users/${ownerId}/calendarPreferences/other`), {
      ...preference,
      id: 'other',
    }),
  );
  await assertFails(
    updateDoc(ownerReference, {
      startHour: 22,
      endHour: 22,
      updatedAtUtcMillis: 200,
      mutationId: 'calendar-mutation-invalid',
    }),
  );
  await assertSucceeds(
    updateDoc(ownerReference, {
      startHour: 8,
      endHour: 20,
      updatedAtUtcMillis: 200,
      mutationId: 'calendar-mutation-2',
    }),
  );
  await assertFails(deleteDoc(otherReference));
  await assertSucceeds(deleteDoc(ownerReference));
});
