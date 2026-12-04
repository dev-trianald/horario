import { readFile } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { cert, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { createClient } from '@supabase/supabase-js';

const applyChanges = process.argv.includes('--apply');
const firebaseServiceAccountPath = process.env.FIREBASE_SERVICE_ACCOUNT;
const supabaseUrl = process.env.SUPABASE_URL;
const supabaseSecretKey = process.env.SUPABASE_SERVICE_ROLE_KEY;

for (const [name, value] of Object.entries({
  FIREBASE_SERVICE_ACCOUNT: firebaseServiceAccountPath,
  SUPABASE_URL: supabaseUrl,
  SUPABASE_SERVICE_ROLE_KEY: supabaseSecretKey,
})) {
  if (!value) throw new Error(`Falta configurar la variable ${name}.`);
}

const serviceAccount = JSON.parse(
  await readFile(resolve(firebaseServiceAccountPath), 'utf8'),
);
const firebaseApp = initializeApp({
  credential: cert(serviceAccount),
});
const firebaseAuth = getAuth(firebaseApp);
const firestore = getFirestore(firebaseApp);
const supabase = createClient(supabaseUrl, supabaseSecretKey, {
  auth: {
    autoRefreshToken: false,
    persistSession: false,
  },
});

const firebaseUsers = await listFirebaseUsers();
const knownSupabaseUsers = await listSupabaseUsers();
const supabaseUserIds = await migrateUsers(firebaseUsers, knownSupabaseUsers);
const records = await buildDataRecords(firebaseUsers, supabaseUserIds);

console.info(`Cuentas Firebase encontradas: ${firebaseUsers.length}`);
console.info(`Clases: ${records.classes.length}`);
console.info(`Membresías: ${records.classMembers.length}`);
console.info(`Tareas: ${records.tasks.length}`);
console.info(`Recordatorios: ${records.reminders.length}`);

if (!applyChanges) {
  console.info('Simulación terminada; no se ha escrito ningún dato.');
  console.info('Revisa el proyecto destino y repite con --apply para importar.');
} else {
  await upsertRows('classes', records.classes, 'id');
  await upsertRows('class_members', records.classMembers, 'class_id,user_id');
  await upsertRows('tasks', records.tasks, 'id');
  await upsertRows('reminders', records.reminders, 'id');
  console.info('Importación completada.');
}

async function listFirebaseUsers() {
  const users = [];
  let pageToken;
  do {
    const page = await firebaseAuth.listUsers(1000, pageToken);
    users.push(...page.users);
    pageToken = page.pageToken;
  } while (pageToken);
  return users;
}

async function listSupabaseUsers() {
  const users = [];
  for (let page = 1; ; page += 1) {
    const { data, error } = await supabase.auth.admin.listUsers({
      page,
      perPage: 1000,
    });
    if (error) throw error;
    users.push(...data.users);
    if (data.users.length < 1000) break;
  }
  return users;
}

async function migrateUsers(firebaseUsers, existingUsers) {
  const byFirebaseUid = new Map();
  const byEmail = new Map();
  for (const user of existingUsers) {
    const firebaseUid = user.user_metadata?.firebase_uid;
    if (firebaseUid) byFirebaseUid.set(firebaseUid, user);
    if (user.email) byEmail.set(user.email.toLowerCase(), user);
  }

  const userIds = new Map();
  for (const firebaseUser of firebaseUsers) {
    if (!firebaseUser.email) {
      throw new Error(
        `La cuenta Firebase ${firebaseUser.uid} no tiene correo y necesita revisión manual.`,
      );
    }

    let destinationUser = byFirebaseUid.get(firebaseUser.uid);
    if (!destinationUser) {
      const emailMatch = byEmail.get(firebaseUser.email.toLowerCase());
      if (emailMatch) {
        throw new Error(
          `El correo ${firebaseUser.email} ya existe en Supabase sin corresponder a la cuenta Firebase importada; resuélvelo antes de continuar.`,
        );
      }

      const userMetadata = {
        firebase_uid: firebaseUser.uid,
        full_name: firebaseUser.displayName ?? '',
        migrated_from: 'firebase',
        firebase_disabled: firebaseUser.disabled,
      };
      if (applyChanges) {
        const { data, error } = await supabase.auth.admin.createUser({
          email: firebaseUser.email,
          email_confirm: firebaseUser.emailVerified,
          user_metadata: userMetadata,
          ban_duration: firebaseUser.disabled ? '876000h' : 'none',
        });
        if (error) throw error;
        destinationUser = data.user;
        byFirebaseUid.set(firebaseUser.uid, destinationUser);
        byEmail.set(firebaseUser.email.toLowerCase(), destinationUser);
      } else {
        destinationUser = {
          id: randomUUID(),
          email: firebaseUser.email,
          user_metadata: userMetadata,
        };
      }
    }
    userIds.set(firebaseUser.uid, destinationUser.id);
  }
  return userIds;
}

async function buildDataRecords(firebaseUsers, userIds) {
  const firebaseUserById = new Map(
    firebaseUsers.map((user) => [user.uid, user]),
  );
  const sharedClassSnapshot = await firestore.collection('classes').get();
  const classRowsById = new Map();
  const membershipRowsByKey = new Map();
  const taskRows = [];
  const reminderRows = [];

  for (const document of sharedClassSnapshot.docs) {
    const data = document.data();
    const firebaseOwnerId = data.owner_id;
    const ownerId = userIds.get(firebaseOwnerId);
    if (!ownerId) {
      throw new Error(
        `La clase ${document.id} tiene un propietario que no se encuentra en Firebase Auth.`,
      );
    }
    classRowsById.set(document.id, classRow(document.id, data, ownerId));
  }

  const classMemberships = await firestore.collectionGroup('classes').get();
  for (const membershipDocument of classMemberships.docs) {
    const segments = membershipDocument.ref.path.split('/');
    if (segments.length !== 4 || segments[0] !== 'users') continue;
    const firebaseUid = segments[1];
    const classId = segments[3];
    const userId = userIds.get(firebaseUid);
    if (!userId) {
      throw new Error(
        `La clase ${classId} pertenece a una cuenta sin usuario de Firebase Auth.`,
      );
    }
    const membership = membershipDocument.data();
    let classRowData = classRowsById.get(classId);
    if (!classRowData && typeof membership.name === 'string') {
      classRowData = classRow(classId, membership, userId, {
        access_code: null,
      });
      classRowsById.set(classId, classRowData);
    }
    if (!classRowData) continue;

    const memberDocument = await firestore
      .collection('classes')
      .doc(classId)
      .collection('members')
      .doc(firebaseUid)
      .get();
    membershipRowsByKey.set(`${classId}:${userId}`, memberRow({
      classId,
      userId,
      membership,
      firebaseUser: firebaseUserById.get(firebaseUid),
      memberData: memberDocument.exists ? memberDocument.data() : undefined,
      defaultCode: classRowData.access_code,
    }));
  }

  for (const document of sharedClassSnapshot.docs) {
    const classId = document.id;
    const members = await firestore
      .collection('classes')
      .doc(classId)
      .collection('members')
      .get();
    for (const memberDocument of members.docs) {
      const userId = userIds.get(memberDocument.id);
      if (!userId) {
        throw new Error(
          `La clase ${classId} contiene una membresía sin usuario de Firebase Auth.`,
        );
      }
      const key = `${classId}:${userId}`;
      if (!membershipRowsByKey.has(key)) {
        membershipRowsByKey.set(key, memberRow({
          classId,
          userId,
          membership: {},
          firebaseUser: firebaseUserById.get(memberDocument.id),
          memberData: memberDocument.data(),
          defaultCode: classRowsById.get(classId).access_code,
        }));
      }
    }
  }

  for (const classRowData of classRowsById.values()) {
    const ownerKey = `${classRowData.id}:${classRowData.owner_id}`;
    if (!membershipRowsByKey.has(ownerKey)) {
      const owner = [...userIds.entries()].find(
        ([, userId]) => userId === classRowData.owner_id,
      )?.[0];
      membershipRowsByKey.set(ownerKey, memberRow({
        classId: classRowData.id,
        userId: classRowData.owner_id,
        membership: {},
        firebaseUser: owner ? firebaseUserById.get(owner) : undefined,
        defaultCode: classRowData.access_code,
      }));
    }
  }

  const taskDocuments = await firestore.collectionGroup('tasks').get();
  for (const document of taskDocuments.docs) {
    const segments = document.ref.path.split('/');
    if (segments.length !== 4 || segments[0] !== 'users') continue;
    const userId = userIds.get(segments[1]);
    if (!userId) {
      throw new Error(`La tarea ${document.id} no tiene usuario de destino.`);
    }
    const data = document.data();
    taskRows.push({
      id: document.id,
      user_id: userId,
      day: data.day,
      subject: data.subject,
      message: data.message,
      color: data.color ?? '#2787A0',
      week_start: weekStart(data.week_start, data.created_at),
      is_exam: data.is_exam ?? false,
      completed: data.completed ?? false,
      schedule_id: data.schedule_id ?? null,
      created_at: isoDate(data.created_at),
    });
  }

  const reminderDocuments = await firestore.collectionGroup('reminders').get();
  for (const document of reminderDocuments.docs) {
    const segments = document.ref.path.split('/');
    if (segments.length !== 4 || segments[0] !== 'users') continue;
    const userId = userIds.get(segments[1]);
    if (!userId) {
      throw new Error(
        `El recordatorio ${document.id} no tiene usuario de destino.`,
      );
    }
    const data = document.data();
    reminderRows.push({
      id: document.id,
      user_id: userId,
      subject: data.subject,
      message: data.message,
      completed: data.completed ?? false,
      schedule_id: data.schedule_id ?? null,
      created_at: isoDate(data.created_at),
    });
  }

  return {
    classes: [...classRowsById.values()],
    classMembers: [...membershipRowsByKey.values()],
    tasks: taskRows,
    reminders: reminderRows,
  };
}

function classRow(id, data, ownerId, overrides = {}) {
  return {
    id,
    name: data.name,
    access_code: data.access_code ?? null,
    owner_id: ownerId,
    has_schedule: data.has_schedule ?? false,
    subjects: Array.isArray(data.subjects) ? data.subjects : [],
    cells: data.cells && typeof data.cells === 'object' ? data.cells : {},
    times: Array.isArray(data.times) ? data.times : defaultTimes,
    created_at: isoDate(data.created_at),
    ...overrides,
  };
}

function memberRow({
  classId,
  userId,
  membership,
  firebaseUser,
  memberData,
  defaultCode,
}) {
  const hasSchedule =
    'has_schedule' in membership ||
    'subjects' in membership ||
    'cells' in membership ||
    'times' in membership;
  return {
    class_id: classId,
    user_id: userId,
    display_name:
      memberData?.display_name ??
      firebaseUser?.displayName ??
      firebaseUser?.email?.split('@')[0] ??
      'Usuario',
    access_code: membership.access_code ?? defaultCode,
    schedule: hasSchedule
      ? {
          has_schedule: membership.has_schedule ?? false,
          subjects: membership.subjects ?? [],
          cells: membership.cells ?? {},
          times: membership.times ?? defaultTimes,
        }
      : null,
    created_at: isoDate(membership.created_at ?? memberData?.created_at),
  };
}

function weekStart(value, createdAt) {
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return value;
  }
  const date = asDate(value ?? createdAt);
  const monday = new Date(date);
  monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
  return monday.toISOString().slice(0, 10);
}

function isoDate(value) {
  return asDate(value).toISOString();
}

function asDate(value) {
  if (value?.toDate instanceof Function) return value.toDate();
  if (value instanceof Date) return value;
  if (typeof value === 'string') {
    const parsed = new Date(value);
    if (!Number.isNaN(parsed.getTime())) return parsed;
  }
  return new Date();
}

async function upsertRows(table, rows, onConflict) {
  const batchSize = 250;
  for (let offset = 0; offset < rows.length; offset += batchSize) {
    const batch = rows.slice(offset, offset + batchSize);
    const { error } = await supabase
      .from(table)
      .upsert(batch, { onConflict });
    if (error) throw error;
  }
}

const defaultTimes = [
  '8:15 - 9:15',
  '9:15 - 10:15',
  '10:15 - 11:15',
  '11:45 - 12:45',
  '12:45 - 13:45',
  '13:45 - 14:45',
];
