const { randomBytes } = require("node:crypto");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");

const kinds = new Set(["assignment", "resource", "announcement", "event"]);
const statuses = {
  "invalid-argument": 400,
  unauthenticated: 401,
  "permission-denied": 403,
  "not-found": 404,
  "already-exists": 409,
  "failed-precondition": 409
};

function send(response, status, data) {
  return response.set("Cache-Control", "no-store").status(status).json(data);
}

async function getUser(request) {
  const token = /^Bearer\s+(\S+)$/i.exec(request.get("authorization") || "")?.[1];
  if (!token) throw new HttpsError("unauthenticated", "Sign in with Google to continue.");
  let account;
  try {
    account = await getAuth().verifyIdToken(token, true);
  } catch (error) {
    if (error.code === "auth/internal-error") throw error;
    throw new HttpsError("unauthenticated", "Your sign-in has expired. Sign in again.");
  }
  if (account.email_verified !== true) {
    throw new HttpsError("permission-denied", "Sign in with a verified account.");
  }
  const role = account.lecturer === true || account.role === "lecturer" ? "lecturer" : "student";
  const name = typeof account.name === "string" && account.name.trim()
    ? account.name.trim().slice(0, 120)
    : role === "lecturer" ? "Lecturer" : "Student";
  return { uid: account.uid, role, name };
}

function requireRole(user, role) {
  if (user.role !== role) {
    throw new HttpsError("permission-denied", role === "lecturer"
      ? "This action requires a lecturer account."
      : "This action requires a student account.");
  }
}

function text(value, label, limit, required = false) {
  if (value == null && !required) return "";
  if (typeof value !== "string" || value.length > limit || (required && !value.trim())) {
    throw new HttpsError("invalid-argument", `Enter ${label} using at most ${limit} characters.`);
  }
  return value.trim();
}

function documentId(value, label) {
  if (typeof value !== "string" || !/^[A-Za-z0-9]{20}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Select a valid ${label}.`);
  }
  return value;
}

function link(value) {
  const input = text(value, "a link", 2000);
  if (!input) return "";
  let parsed;
  try {
    parsed = new URL(input);
  } catch {
    throw new HttpsError("invalid-argument", "Enter a valid HTTPS link.");
  }
  if (parsed.protocol !== "https:" || parsed.username || parsed.password || parsed.href.length > 2000) {
    throw new HttpsError("invalid-argument", "Enter a valid HTTPS link.");
  }
  return parsed.href;
}

function date(value, kind) {
  const input = text(value, "a date", 40, kind === "event");
  if (!input) return "";
  // Dates chosen without a time use the end of the local campus day.
  const dateOnly = /^\d{4}-\d{2}-\d{2}$/.test(input);
  const localTime = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?$/.test(input);
  const zonedTime = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2}(\.\d{1,3})?)?(Z|[+-]\d{2}:\d{2})$/.test(input);
  const day = input.slice(0, 10);
  const calendar = new Date(`${day}T00:00:00Z`);
  const timestamp = dateOnly ? `${input}T23:59:59.999+05:45` : localTime ? `${input}+05:45` : input;
  const parsed = new Date(timestamp);
  if ((!dateOnly && !localTime && !zonedTime) || !Number.isFinite(calendar.getTime()) ||
      calendar.toISOString().slice(0, 10) !== day || !Number.isFinite(parsed.getTime())) {
    throw new HttpsError("invalid-argument", "Choose a valid date and time.");
  }
  return parsed.toISOString();
}

function itemDetails(body, kind) {
  if (!kinds.has(kind)) throw new HttpsError("invalid-argument", "Choose a supported class item type.");
  const points = kind === "assignment" ? body.points ?? 100 : null;
  if (kind === "assignment" && (!Number.isInteger(points) || points < 0 || points > 1000)) {
    throw new HttpsError("invalid-argument", "Use a whole number between 0 and 1,000 for points.");
  }
  const details = {
    title: text(body.title, "a title", 120, true),
    body: text(body.body, "details", 6000),
    url: link(body.url),
    dueAt: date(body.dueAt, kind),
    points
  };
  if (kind === "resource" && !details.body && !details.url) {
    throw new HttpsError("invalid-argument", "Add resource details or an HTTPS link.");
  }
  return details;
}

function classRef(db, id) {
  return db.collection("erpClasses").doc(documentId(id, "class"));
}

function userKey(uid) {
  return `uid-${encodeURIComponent(uid)}`;
}

function userClasses(db, uid) {
  return db.collection("erpUsers").doc(userKey(uid)).collection("classes");
}

function members(ref) {
  return ref.collection("members");
}

function submissions(ref) {
  return ref.collection("submissions");
}

function submissionRef(ref, itemId, studentId) {
  return submissions(ref).doc(`${itemId}-${userKey(studentId)}`);
}

function ownedClass(snapshot, user) {
  if (!snapshot.exists || snapshot.get("ownerId") !== user.uid) {
    throw new HttpsError("not-found", "Class not found in your lecturer workspace.");
  }
  return snapshot.data();
}

function findItem(snapshot) {
  if (!snapshot.exists) throw new HttpsError("not-found", "Class item not found.");
  return snapshot.data();
}

function classSummary(snapshot, user) {
  const { ownerId, joinCode, ...details } = snapshot.data();
  return user.role === "lecturer" && ownerId === user.uid
    ? { id: snapshot.id, ...details, joinCode }
    : { id: snapshot.id, ...details };
}

async function readWorkspace(db, user) {
  const index = await userClasses(db, user.uid).where("role", "==", user.role).get();
  if (index.empty) return { role: user.role, classes: [], items: [], submissions: [] };
  const classes = await db.getAll(...index.docs.map((entry) => classRef(db, entry.id)));
  const visible = classes.filter((entry) => entry.exists &&
    (user.role === "student" || entry.get("ownerId") === user.uid));
  const results = await Promise.all(visible.map(async (entry) => {
    const teacher = user.role === "lecturer";
    const allItems = entry.ref.collection("items");
    const itemsQuery = teacher ? allItems : allItems.where("archivedAt", "==", null);
    const allWork = submissions(entry.ref);
    const submittedQuery = teacher ? allWork : allWork.where("studentId", "==", user.uid);
    const [items, submitted] = await Promise.all([itemsQuery.get(), submittedQuery.get()]);
    const visibleIds = new Set(items.docs.map((doc) => doc.id));
    return {
      items: items.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      submissions: submitted.docs.map((doc) => doc.data()).filter((work) => visibleIds.has(work.itemId))
    };
  }));
  return {
    role: user.role,
    classes: visible.map((entry) => classSummary(entry, user)).sort((a, b) => a.title.localeCompare(b.title)),
    items: results.flatMap((entry) => entry.items).sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
    submissions: results.flatMap((entry) => entry.submissions).sort((a, b) => b.submittedAt.localeCompare(a.submittedAt))
  };
}

async function createClass(db, user, body) {
  requireRole(user, "lecturer");
  const ref = db.collection("erpClasses").doc();
  const joinCode = randomBytes(8).toString("hex").toUpperCase();
  const details = {
    title: text(body.title, "a class title", 120, true),
    code: text(body.code, "a class code", 24, true),
    description: text(body.description, "a class description", 2000),
    term: text(body.term, "a term", 60),
    lecturer: user.name,
    createdAt: new Date().toISOString(),
    joinCode
  };
  const batch = db.batch();
  batch.create(ref, { ...details, ownerId: user.uid });
  batch.create(db.collection("erpInvites").doc(joinCode), { classId: ref.id });
  batch.create(userClasses(db, user.uid).doc(ref.id), { role: user.role });
  await batch.commit();
  return { class: { id: ref.id, ...details } };
}

async function joinClass(db, user, body) {
  requireRole(user, "student");
  const code = text(body.joinCode, "a join code", 30, true).replace(/[\s-]/g, "").toUpperCase();
  if (!/^[A-F0-9]{16}$/.test(code)) throw new HttpsError("invalid-argument", "Enter the 16-character class join code.");
  const id = await db.runTransaction(async (transaction) => {
    const invite = await transaction.get(db.collection("erpInvites").doc(code));
    if (!invite.exists) throw new HttpsError("not-found", "Class join code not found.");
    const ref = classRef(db, invite.get("classId"));
    const memberRef = members(ref).doc(userKey(user.uid));
    const [workspace, existing] = await transaction.getAll(ref, memberRef);
    if (!workspace.exists || workspace.get("joinCode") !== code) {
      throw new HttpsError("not-found", "Class join code not found.");
    }
    if (workspace.get("ownerId") === user.uid) throw new HttpsError("permission-denied", "You already own this class.");
    if (!existing.exists) {
      transaction.create(memberRef, { studentId: user.uid, studentName: user.name, joinedAt: new Date().toISOString() });
      transaction.set(userClasses(db, user.uid).doc(ref.id), { role: user.role });
    }
    return ref.id;
  });
  return { classId: id };
}

async function classRoster(db, user, classId) {
  requireRole(user, "lecturer");
  const ref = classRef(db, classId);
  ownedClass(await ref.get(), user);
  const roster = await members(ref).get();
  return { members: roster.docs.map((member) => member.data()).sort((a, b) => a.studentName.localeCompare(b.studentName)) };
}

async function publishItem(db, user, body) {
  requireRole(user, "lecturer");
  const ref = classRef(db, body.classId);
  const details = itemDetails(body, body.kind);
  const item = ref.collection("items").doc();
  const now = new Date().toISOString();
  const record = { classId: ref.id, kind: body.kind, ...details, createdAt: now, updatedAt: now, archivedAt: null };
  await db.runTransaction(async (transaction) => {
    ownedClass(await transaction.get(ref), user);
    transaction.create(item, record);
  });
  return { item: { id: item.id, ...record } };
}

async function editItem(db, user, body, action) {
  requireRole(user, "lecturer");
  const ref = classRef(db, body.classId);
  const item = ref.collection("items").doc(documentId(body.itemId, "class item"));
  const edited = await db.runTransaction(async (transaction) => {
    const [workspace, snapshot] = await transaction.getAll(ref, item);
    ownedClass(workspace, user);
    const record = findItem(snapshot);
    const now = new Date().toISOString();
    let changes;
    if (action === "update") {
      if (body.kind && body.kind !== record.kind) throw new HttpsError("failed-precondition", "An item's type cannot change after publishing.");
      changes = { ...itemDetails({ ...record, ...body }, record.kind), updatedAt: now };
      if (changes.points !== record.points) {
        const work = await transaction.get(submissions(ref).where("itemId", "==", item.id).limit(1));
        if (!work.empty) throw new HttpsError("failed-precondition", "Points cannot change after work has been submitted.");
      }
    } else {
      const archivedAt = action === "archive" ? record.archivedAt || now : null;
      if (record.archivedAt === archivedAt) return record;
      changes = { updatedAt: now, archivedAt };
    }
    transaction.update(item, changes);
    return { ...record, ...changes };
  });
  return { item: { id: item.id, ...edited } };
}

async function submitWork(db, user, body) {
  requireRole(user, "student");
  const ref = classRef(db, body.classId);
  const item = ref.collection("items").doc(documentId(body.itemId, "assignment"));
  const work = submissionRef(ref, item.id, user.uid);
  const answer = text(body.answer, "your answer", 12000);
  const url = link(body.url);
  if (!answer && !url) throw new HttpsError("invalid-argument", "Write an answer or add an HTTPS link.");
  const record = await db.runTransaction(async (transaction) => {
    const [workspace, membership, assignment, prior] = await transaction.getAll(ref, members(ref).doc(userKey(user.uid)), item, work);
    if (!workspace.exists || !membership.exists) throw new HttpsError("not-found", "Class not found in your workspace.");
    const published = findItem(assignment);
    if (published.kind !== "assignment" || published.archivedAt) throw new HttpsError("not-found", "This assignment is unavailable.");
    if (prior.exists && prior.get("gradedAt")) throw new HttpsError("failed-precondition", "Your lecturer has graded this submission.");
    if (prior.exists && prior.get("answer") === answer && prior.get("url") === url) return prior.data();
    const now = new Date().toISOString();
    const submission = {
      classId: ref.id,
      itemId: item.id,
      studentId: user.uid,
      studentName: membership.get("studentName"),
      answer,
      url,
      submittedAt: now,
      late: Boolean(published.dueAt && now > published.dueAt),
      score: null,
      feedback: "",
      gradedAt: null
    };
    transaction.set(work, submission);
    return submission;
  });
  return { submission: record };
}

async function gradeWork(db, user, body) {
  requireRole(user, "lecturer");
  const ref = classRef(db, body.classId);
  const item = ref.collection("items").doc(documentId(body.itemId, "assignment"));
  const studentId = text(body.studentId, "a student", 128, true);
  const work = submissionRef(ref, item.id, studentId);
  const feedback = text(body.feedback, "feedback", 6000);
  const score = body.score;
  const record = await db.runTransaction(async (transaction) => {
    const [workspace, assignment, submission] = await transaction.getAll(ref, item, work);
    ownedClass(workspace, user);
    const published = findItem(assignment);
    if (published.kind !== "assignment" || !submission.exists) throw new HttpsError("not-found", "Student submission not found.");
    if (!Number.isFinite(score) || score < 0 || score > published.points) {
      throw new HttpsError("invalid-argument", `Enter a score between 0 and ${published.points}.`);
    }
    const prior = submission.data();
    if (prior.gradedAt && prior.score === score && prior.feedback === feedback) return prior;
    const grade = { score, feedback, gradedAt: new Date().toISOString() };
    transaction.update(work, grade);
    return { ...prior, ...grade };
  });
  return { submission: record };
}

const actions = new Map([
  ["GET /workspace", readWorkspace],
  ["GET /classes/roster", (db, user, _, query) => classRoster(db, user, query.classId)],
  ["POST /classes", createClass],
  ["POST /classes/join", joinClass],
  ["POST /items", publishItem],
  ["POST /items/update", (db, user, body) => editItem(db, user, body, "update")],
  ["POST /items/archive", (db, user, body) => editItem(db, user, body, "archive")],
  ["POST /items/restore", (db, user, body) => editItem(db, user, body, "restore")],
  ["POST /submissions", submitWork],
  ["POST /submissions/grade", gradeWork]
]);

async function workspaceApi(request, response) {
  if (request.method !== "GET" && request.method !== "POST") {
    return send(response, 405, { ok: false, error: "Method not allowed." });
  }
  const path = request.path.replace(/^\/api\/erp(?=\/|$)/, "").replace(/\/$/, "");
  if (request.method === "GET" && path === "/health") {
    return send(response, 200, { ok: true, service: "icampus-erp" });
  }
  const action = actions.get(`${request.method} ${path}`);
  if (!action) return send(response, 404, { ok: false, error: "Workspace endpoint not found." });
  try {
    const user = await getUser(request);
    const body = request.body && typeof request.body === "object" && !Array.isArray(request.body) ? request.body : {};
    return send(response, 200, { ok: true, ...await action(getFirestore(), user, body, request.query || {}) });
  } catch (error) {
    if (error instanceof HttpsError) return send(response, statuses[error.code] || 500, { ok: false, error: error.message });
    console.error("Workspace API failed", { method: request.method, path, code: error.code });
    return send(response, 500, { ok: false, error: "The campus workspace is unavailable. Try again shortly." });
  }
}

module.exports = { workspaceApi };
