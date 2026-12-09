part of 'main.dart';

Map<String, dynamic> _workspace = {};
String _workspaceError = '';
String _workspaceStatus = '';
String _classId = '';
String _rosterClassId = '';
String _editItemId = '';
String _classFilter = 'all';
String _resourceFilter = 'all';
String _resourceSearch = '';
List<Map<String, dynamic>> _roster = [];
bool _workspaceLoading = false;
bool _workspaceSaving = false;
int _workspaceRevision = 0;

Iterable<Map<String, dynamic>> _entries(dynamic value) =>
    _asList(value).map(_asMap).where((item) => item.isNotEmpty);

Iterable<Map<String, dynamic>> get _classes => _entries(_workspace['classes']);
Iterable<Map<String, dynamic>> get _items => _entries(_workspace['items']);
Iterable<Map<String, dynamic>> get _submissions =>
    _entries(_workspace['submissions']);
bool get _isLecturer => _workspace['role'] == 'lecturer';

void _attachWorkspaceActions() {
  querySelectorAll('[data-class]').forEach((button) {
    button.onClick.listen((_) {
      _classId = button.getAttribute('data-class') ?? '';
      _classFilter = 'all';
      _editItemId = '';
      _workspaceStatus = '';
      _navigate('classes');
      final item = button.getAttribute('data-open-item');
      if (item != null) {
        final target = document.getElementById('class-item-$item');
        target?.scrollIntoView();
        target?.setAttribute('tabindex', '-1');
        target?.focus();
      }
    });
  });
  querySelector('#classFilter')?.onChange.listen((event) {
    _classFilter = (event.target as SelectElement).value ?? 'all';
    _render();
    querySelector('#classFilter')?.focus();
  });
  querySelector('#resourceFilter')?.onChange.listen((event) {
    _resourceFilter = (event.target as SelectElement).value ?? 'all';
    _updateResources();
  });
  querySelector('#resourceSearch')?.onInput.listen((event) {
    _resourceSearch = (event.target as InputElement).value ?? '';
    _updateResources();
  });

  for (final form in querySelectorAll(
    'form[data-workspace-form]',
  ).whereType<FormElement>()) {
    final type = form.getAttribute('data-workspace-form');
    if (type == 'publish' || type == 'update') {
      final kind = form.querySelector('[name=kind]') as SelectElement?;
      final due = form.querySelector('[name=dueAt]') as InputElement?;
      void updateFields() {
        form.querySelector('[data-assignment-field]')?.hidden =
            kind?.value != 'assignment';
        due?.required = kind?.value == 'event';
      }

      kind?.onChange.listen((_) => updateFields());
      updateFields();
    }
    form.onSubmit.listen((event) {
      event.preventDefault();
      _submitWorkspaceForm(form, type ?? '');
    });
  }
  for (final button in querySelectorAll(
    '[data-workspace-action]',
  ).whereType<ButtonElement>()) {
    button.onClick.listen((_) => _workspaceAction(button));
  }
}

void _updateResources() {
  final output = querySelector('#resourceResults');
  output?.setInnerHtml(
    _resourceResults(),
    treeSanitizer: NodeTreeSanitizer.trusted,
  );
  if (output != null) _attachBookmarks(output);
}

Future<void> _workspaceAction(ButtonElement button) async {
  final id = button.getAttribute('data-item') ?? '';
  switch (button.getAttribute('data-workspace-action')) {
    case 'refresh':
      button.disabled = true;
      await _loadWorkspace();
      _render();
      break;
    case 'roster':
      if (_rosterClassId == _classId) {
        _rosterClassId = '';
        _roster = [];
        _render();
        break;
      }
      final selected = _classId;
      await _runWorkspaceAction(button, () async {
        final result = await _erpRequest(
          '/classes/roster?classId=${Uri.encodeQueryComponent(selected)}',
        );
        if (_classId == selected) {
          _rosterClassId = selected;
          _roster = _entries(result['members']).toList();
        }
        return '';
      });
      break;
    case 'edit':
      _editItemId = id;
      _render();
      querySelector('#publishPanel')?.scrollIntoView();
      querySelector('#publishPanel input[name=title]')?.focus();
      break;
    case 'cancel-edit':
      _editItemId = '';
      _render();
      break;
    case 'archive':
    case 'restore':
      final action = button.getAttribute('data-workspace-action');
      await _runWorkspaceAction(button, () async {
        await _erpRequest('/items/$action', {
          'classId': _classId,
          'itemId': id,
        });
        await _loadWorkspace();
        return action == 'archive' ? 'Post archived.' : 'Post restored.';
      });
      break;
    case 'toggle-task':
      _saveTasks(
        _personalTasks.map(
          (task) =>
              task['id'] == id ? {...task, 'done': task['done'] != true} : task,
        ),
      );
      _render();
      break;
    case 'remove-task':
      _saveTasks(_personalTasks.where((task) => task['id'] != id));
      _render();
      break;
  }
}

Future<void> _submitWorkspaceForm(FormElement form, String type) async {
  String value(String name) {
    final element = form.querySelector('[name=$name]');
    return switch (element) {
      InputElement() => element.value?.trim() ?? '',
      SelectElement() => element.value?.trim() ?? '',
      TextAreaElement() => element.value?.trim() ?? '',
      _ => '',
    };
  }

  if (type == 'task') {
    final title = value('title');
    if (title.isEmpty) return;
    _saveTasks([
      ..._personalTasks,
      {
        'id': DateTime.now().microsecondsSinceEpoch.toString(),
        'title': title,
        'date': value('date'),
        'done': false,
      },
    ]);
    _workspaceStatus = 'Task added.';
    _render();
    querySelector('form[data-workspace-form=task] input[name=title]')?.focus();
    return;
  }
  final button = form.querySelector('button[type=submit]') as ButtonElement?;
  if (button == null) return;
  await _runWorkspaceAction(button, () async {
    final itemId = form.getAttribute('data-item');
    final classId = _classId;
    final context = {'classId': classId, 'itemId': itemId};
    final url = value('url');
    if (url.isNotEmpty && (!_safeWebUrl(url).startsWith('https://'))) {
      throw const _WorkspaceException('Enter a valid HTTPS link.');
    }
    final deadline = DateTime.tryParse(
      value('dueAt'),
    )?.toUtc().toIso8601String();
    final data = {
      ...context,
      'kind': value('kind'),
      'title': value('title'),
      'body': value('body'),
      'url': url,
      'dueAt': deadline ?? '',
      'points': int.tryParse(value('points')) ?? 0,
    };
    final (path, payload, label) = switch (type) {
      'create-class' => (
        '/classes',
        {
          'title': value('title'),
          'code': value('code'),
          'description': value('description'),
          'term': value('term'),
        },
        'Class created.',
      ),
      'join-class' => (
        '/classes/join',
        {'joinCode': value('joinCode')},
        'Class joined.',
      ),
      'publish' => ('/items', data, 'Post published.'),
      'update' => ('/items/update', data, 'Post updated.'),
      'submit' => (
        '/submissions',
        {...context, 'answer': value('answer'), 'url': url},
        'Work submitted.',
      ),
      'grade' => (
        '/submissions/grade',
        {
          ...context,
          'studentId': form.getAttribute('data-student'),
          'score': num.tryParse(value('score')),
          'feedback': value('feedback'),
        },
        'Grade saved.',
      ),
      _ => throw const _WorkspaceException('Unknown class action.'),
    };
    await _erpRequest(path, payload);
    _editItemId = '';
    await _loadWorkspace();
    return label;
  });
}

Future<void> _runWorkspaceAction(
  ButtonElement button,
  Future<String> Function() action,
) async {
  if (_workspaceSaving) return;
  _workspaceSaving = true;
  final uid = _firebaseUser['uid'];
  button.disabled = true;
  try {
    final status = await action();
    if (uid != _firebaseUser['uid']) return;
    _workspaceStatus = status;
    _render();
  } catch (error) {
    if (uid != _firebaseUser['uid']) return;
    final message = error is _WorkspaceException
        ? error.message
        : 'Could not finish the action. Check your connection and retry.';
    final feedback = querySelector('#workspaceFeedback');
    feedback?.text = message;
    if (feedback == null) _setStatus(message, true);
  } finally {
    button.disabled = false;
    if (uid == _firebaseUser['uid']) _workspaceSaving = false;
  }
}

String _erpUrl(String path) => '/api/erp$path';

class _WorkspaceException implements Exception {
  const _WorkspaceException(this.message);

  final String message;
}

Future<Map<String, dynamic>> _erpRequest(
  String path, [
  Map<String, dynamic>? payload,
]) async {
  final headers = await _learningHeaders().timeout(const Duration(seconds: 10));
  HttpRequest? request;
  try {
    request = await HttpRequest.request(
      _erpUrl(path),
      method: payload == null ? 'GET' : 'POST',
      requestHeaders: headers,
      sendData: payload == null ? null : jsonEncode(payload),
    ).timeout(const Duration(seconds: 20));
  } on ProgressEvent catch (error) {
    if (error.target is HttpRequest) request = error.target as HttpRequest;
  }
  final body = request?.responseText ?? '';
  if (body.trimLeft().startsWith('{')) {
    final result = _asMap(jsonDecode(body));
    if (result['ok'] == true) return result;
    // Expose the workspace API's user-facing validation messages.
    if (result['error'] is String) {
      throw _WorkspaceException(result['error'] as String);
    }
  }
  throw const _WorkspaceException(
    'Classes are temporarily unavailable. Try again in a moment.',
  );
}

void _clearWorkspace() {
  _workspaceRevision++;
  _workspace = {};
  _workspaceError = '';
  _workspaceStatus = '';
  _classId = '';
  _editItemId = '';
  _rosterClassId = '';
  _classFilter = 'all';
  _roster = [];
  _workspaceLoading = false;
  _workspaceSaving = false;
}

Future<void> _loadWorkspace() async {
  final uid = _firebaseUser['uid'];
  if (uid == null) {
    _clearWorkspace();
    return;
  }
  final revision = ++_workspaceRevision;
  _workspaceLoading = true;
  _workspaceError = '';
  try {
    final next = await _erpRequest('/workspace');
    if (revision != _workspaceRevision || uid != _firebaseUser['uid']) return;
    _workspace = next;
    if (!_classes.any((item) => item['id'] == _classId)) _classId = '';
  } catch (error) {
    if (revision != _workspaceRevision || uid != _firebaseUser['uid']) return;
    _workspaceError = error is _WorkspaceException
        ? error.message
        : 'Could not refresh classes. Check your connection and retry.';
  } finally {
    if (revision == _workspaceRevision) _workspaceLoading = false;
  }
}

String _workspaceHero(
  String title,
  String detail, {
  String action = '',
  bool dashboard = false,
}) =>
    '''
  <section class="workspace-hero${dashboard ? ' dashboard-hero' : ''}">
    <div><h2>${_h(title)}</h2><p>${_h(detail)}</p></div>
    $action
  </section>
''';

String _workspaceEmpty(String title, String detail) =>
    '''
  <div class="workspace-empty"><h3>${_h(title)}</h3><p>${_h(detail)}</p></div>
''';

String _courseAccountStrip() {
  final title = _firebaseUser.isEmpty
      ? 'Connect your learning account'
      : 'Learning account connected';
  final detail = _authLoading
      ? 'Restoring your Google account…'
      : (_firebaseUser.isEmpty
            ? 'Use Google for class access and to sync progress across your devices. Campus HRM uses a different login.'
            : '${_firebaseUser['displayName'] ?? _firebaseUser['email']} · ${_learningSyncStatus}');
  return '''
    <section class="course-account-strip">
      <span class="nav-icon account-strip-icon" aria-hidden="true">school</span>
      <div><strong>${_h(title)}</strong><p>${_h(detail)}</p></div>
      <div class="course-account-action">${_accountAction()}</div>
    </section>
  ''';
}

String _workspaceJump(String page, String title, {bool primary = false}) =>
    '<button class="${primary ? 'primary' : 'secondary'} nav-jump" data-go="$page" type="button">${_h(title)}</button>';

String _workspaceFeedback() =>
    '<p id="workspaceFeedback" class="workspace-feedback" role="status">${_h(_workspaceStatus)}</p>';

String _renderClasses() {
  const title = 'Your classes';
  final hero = _workspaceHero(
    title,
    _isLecturer
        ? 'Share course materials, manage deadlines, and review student work.'
        : 'Find class announcements, assignments, and lecturer resources.',
  );
  if (_firebaseUser.isEmpty) {
    return '''$hero<section class="panel workspace-section">
      ${_workspaceEmpty('Sign in to access your classes', 'Use your learning account to join a class or open your lecturer workspace.')}
      ${_accountAction()}
    </section>
    <section class="workspace-section">
      <h2>Open coursework</h2>
      <article class="workspace-card">
        <h3>BA Philosophy</h3>
        <p>Tribhuvan University syllabus, lesson notes, readings, and practice questions.</p>
        <div class="workspace-actions">${_workspaceJump('coursework', 'View syllabus')}${_workspaceJump('learning', 'Open Study Studio')}</div>
      </article>
    </section>''';
  }

  if (_workspace.isEmpty) {
    return '''$hero<section class="panel workspace-section">
      ${_workspaceLoading || _workspaceError.isEmpty ? '<p role="status">Loading your classes…</p>' : '''
        ${_workspaceEmpty('Could not open classes', _workspaceError)}
        <button class="secondary" data-workspace-action="refresh" type="button">Try again</button>
      '''}
    </section>''';
  }

  final current = _classes.where((item) => item['id'] == _classId).firstOrNull;
  return '''$hero
    ${_workspaceFeedback()}
    ${_workspaceError.isEmpty ? '' : '<p class="status show" role="status">${_h(_workspaceError)}</p>'}
    ${current == null ? _classOverview() : _classDetail(current)}
  ''';
}

String _classOverview() =>
    '''
  <section class="workspace-section">
    <div class="section-head"><h2>${_isLecturer ? 'Teaching' : 'Enrolled classes'}</h2>
      <button class="secondary" data-workspace-action="refresh" type="button">Refresh classes</button>
    </div>
    ${_classes.isEmpty ? _workspaceEmpty(_isLecturer ? 'Create your first class' : 'No classes joined', _isLecturer ? 'Add a class and share its join code with your students.' : 'Ask your lecturer for a class code and enter it below.') : '''
      <div class="workspace-grid">
      ${_classes.map((item) => '''
        <article class="workspace-card">
          <span class="workspace-pill">${_h(item['code'])}</span>
          <h3>${_h(item['title'])}</h3>
          <p>${_h(item['description'])}</p>
          <p class="muted">${_h([item['term'], if (!_isLecturer) item['lecturer']].where((value) => '${value ?? ''}'.isNotEmpty).join(' · '))}</p>
          <button class="secondary" data-class="${_attr(item['id'])}" type="button">Open class</button>
        </article>''').join()}
      </div>'''}
  </section>
  <section class="panel workspace-section">
    <h2>${_isLecturer ? 'Create a class' : 'Join a class'}</h2>
    ${_isLecturer ? '''
      <form class="workspace-form" data-workspace-form="create-class">
        <label>Class name<input name="title" maxlength="120" required></label>
        <label>Course code<input name="code" maxlength="24" required></label>
        <label>Term<input name="term" maxlength="60"></label>
        <label>Description<textarea name="description" rows="3" maxlength="1000"></textarea></label>
        <div><button class="primary" type="submit">Create class</button></div>
      </form>''' : '''
      <form class="workspace-form" data-workspace-form="join-class">
        <label>Class code<input name="joinCode" maxlength="30" required autocomplete="off" autocapitalize="characters" spellcheck="false"></label>
        <div><button class="primary" type="submit">Join class</button></div>
      </form>'''}
  </section>
''';

const _itemLabels = {
  'assignment': 'Assignment',
  'resource': 'Resource',
  'announcement': 'Announcement',
  'event': 'Event',
};

String _classDetail(Map<String, dynamic> course) {
  final items = _items.where((item) => item['classId'] == _classId).toList();
  final editing = items.where((item) => item['id'] == _editItemId).firstOrNull;
  final visible = items.where(
    (item) => _classFilter == 'all' || item['kind'] == _classFilter,
  );
  return '''
    <section class="panel workspace-section">
      <div class="section-head">
        <div><span class="workspace-pill">${_h(course['code'])}</span><h2>${_h(course['title'])}</h2>
          <p>${_h(course['description'])}</p><p class="muted">${_h(course['term'])}</p></div>
        <button class="secondary" data-class="" type="button">All classes</button>
      </div>
      ${_isLecturer ? '''
        <div class="workspace-actions"><span>Join code <strong>${_h(course['joinCode'])}</strong></span>
          <button class="secondary" data-workspace-action="roster" type="button">${_rosterClassId == _classId ? 'Hide roster' : 'Show roster'}</button></div>
        ${_rosterClassId != _classId ? '' : '''
          <h3>Class roster</h3>${_roster.isEmpty ? '<p class="muted">No students have joined.</p>' : '<ul>${_roster.map((member) => '<li>${_h(member['studentName'])}</li>').join()}</ul>'}
        '''}''' : '<p>Lecturer · ${_h(course['lecturer'])}</p>'}
    </section>
    ${_isLecturer ? _publishForm(editing) : ''}
    <section class="workspace-section">
      <div class="section-head"><h2>Class activity</h2><label>Show
        <select id="classFilter"><option value="all">Everything</option>
          ${_itemLabels.entries.map((entry) => '<option value="${entry.key}" ${_classFilter == entry.key ? 'selected' : ''}>${entry.value}</option>').join()}
        </select></label></div>
      <div class="workspace-list">
        ${visible.isEmpty ? _workspaceEmpty('No class activity here yet', 'New posts will appear here when your lecturer publishes them.') : visible.map(_classItem).join()}
      </div>
    </section>
  ''';
}

String _dateInput(dynamic value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  return date == null ? '' : date.toIso8601String().substring(0, 16);
}

String _publishForm(Map<String, dynamic>? editing) {
  final item = editing ?? {};
  return '''
    <section class="panel workspace-section" id="publishPanel">
      <h2>${editing == null ? 'Publish to class' : 'Edit class post'}</h2>
      <form class="workspace-form" data-workspace-form="${editing == null ? 'publish' : 'update'}" data-item="${_attr(item['id'])}">
        <label>Post type<select name="kind" ${editing == null ? '' : 'disabled'}>
          ${_itemLabels.entries.map((entry) => '<option value="${entry.key}" ${item['kind'] == entry.key ? 'selected' : ''}>${entry.value}</option>').join()}
        </select></label>
        <label>Title<input name="title" value="${_attr(item['title'])}" maxlength="120" required></label>
        <label>Details<textarea name="body" rows="4" maxlength="6000">${_h(item['body'])}</textarea></label>
        <label>Link<input name="url" type="url" value="${_attr(item['url'])}" maxlength="1500" placeholder="https://"></label>
        <div class="workspace-actions">
          <label>Due or event date &amp; time<input name="dueAt" type="datetime-local" value="${_attr(_dateInput(item['dueAt']))}" ${item['kind'] == 'event' ? 'required' : ''}></label>
          <label data-assignment-field>Points<input name="points" type="number" min="0" max="1000" step="1" value="${_attr(item['points'] ?? 100)}"></label>
        </div>
        <div class="workspace-actions">
          <button class="primary" type="submit">${editing == null ? 'Publish' : 'Save changes'}</button>
          ${editing == null ? '' : '<button class="secondary" data-workspace-action="cancel-edit" type="button">Cancel editing</button>'}
        </div>
      </form>
    </section>
  ''';
}

String _safeWebUrl(dynamic input) {
  final uri = Uri.tryParse('${input ?? ''}');
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri.toString()
      : '';
}

String _workspaceLink(dynamic url, String label) {
  final safe = _safeWebUrl(url);
  return safe.isEmpty
      ? ''
      : '<a href="${_attr(safe)}" target="_blank" rel="noopener noreferrer">${_h(label)}</a>';
}

String _workspaceDate(dynamic value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return '';
  return '${date.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]} ${date.year}';
}

String _workspaceTime(dynamic value) {
  final date = _dateInput(value);
  return date.isEmpty ? '' : '${_workspaceDate(value)} · ${date.substring(11)}';
}

String _classItem(Map<String, dynamic> item) {
  final id = _attr(item['id']);
  final assignment = item['kind'] == 'assignment';
  final archived = '${item['archivedAt'] ?? ''}'.isNotEmpty;
  final date = _workspaceTime(item['dueAt']);
  return '''
    <article class="workspace-item" id="class-item-$id">
      <div class="workspace-actions"><span class="workspace-pill">${_h(_itemLabels[item['kind']])}</span>
        ${archived ? '<span class="workspace-pill">Archived</span>' : ''}</div>
      <h3>${_h(item['title'])}</h3>
      ${date.isEmpty ? '' : '<p class="muted">${assignment ? 'Due ' : ''}${_h(date)}</p>'}
      ${'${item['body'] ?? ''}'.isEmpty ? '' : '<p class="workspace-body">${_h(item['body'])}</p>'}
      ${_workspaceLink(item['url'], 'Open linked material')}
      ${assignment ? _assignmentPanel(item) : ''}
      ${_isLecturer ? '''<div class="workspace-actions">
        ${archived ? '' : '<button class="secondary" type="button" data-workspace-action="edit" data-item="$id">Edit post</button>'}
        <button class="secondary" type="button" data-workspace-action="${archived ? 'restore' : 'archive'}" data-item="$id">${archived ? 'Restore post' : 'Archive post'}</button>
      </div>''' : ''}
    </article>
  ''';
}

String _assignmentPanel(Map<String, dynamic> item) {
  final id = _attr(item['id']);
  final points = _attr(item['points'] ?? 0);
  final results = _submissions.where(
    (value) =>
        value['itemId'] == item['id'] && value['classId'] == item['classId'],
  );
  if (_isLecturer) {
    return '''<details class="workspace-section">
      <summary>${results.length} ${results.length == 1 ? 'submission' : 'submissions'} · $points points</summary>
      ${results.map((submission) => '''
        <div class="workspace-card">
          <h4>${_h(submission['studentName'])}</h4>
          <p class="workspace-body">${_h(submission['answer'])}</p>
          ${_workspaceLink(submission['url'], 'Open submitted work')}
          <form class="workspace-form" data-workspace-form="grade" data-item="$id" data-student="${_attr(submission['studentId'])}">
            <label>Score / $points<input name="score" type="number" min="0" max="$points" step="any" value="${_attr(submission['score'])}" required></label>
            <label>Feedback<textarea name="feedback" rows="2" maxlength="3000">${_h(submission['feedback'])}</textarea></label>
            <div><button class="secondary" type="submit">Save grade</button></div>
          </form>
        </div>''').join()}
    </details>''';
  }
  final result = results.firstOrNull;
  final graded = result?['gradedAt'] != null && result?['score'] != null;
  return '''<details class="workspace-section">
    <summary>${graded
      ? 'Graded · ${_h(result?['score'])} / $points'
      : result == null
      ? 'Submit work · $points points'
      : 'View or update submission'}</summary>
    ${graded ? '''
      <h4>Lecturer feedback</h4><p class="workspace-body">${_h(result?['feedback'])}</p>
      <h4>Your submission</h4><p class="workspace-body">${_h(result?['answer'])}</p>
      ${_workspaceLink(result?['url'], 'Open submitted work')}
    ''' : '''
      ${result?['late'] == true ? '<p class="muted">Submitted after the deadline.</p>' : ''}
      <form class="workspace-form" data-workspace-form="submit" data-item="$id">
        <label>Answer<textarea name="answer" maxlength="12000" rows="4">${_h(result?['answer'])}</textarea></label>
        <label>Link to work<input name="url" type="url" maxlength="1500" value="${_attr(result?['url'])}" placeholder="https://"></label>
        <div><button class="primary" type="submit">${result == null ? 'Submit work' : 'Update submission'}</button></div>
      </form>'''}
  </details>''';
}

Iterable<Map<String, dynamic>> get _personalTasks => _entries(
  _localObject('icampus.planner.${_firebaseUser['uid'] ?? 'guest'}')['tasks'],
);

void _saveTasks(Iterable<Map<String, dynamic>> tasks) => _writeLocalObject(
  'icampus.planner.${_firebaseUser['uid'] ?? 'guest'}',
  {'tasks': tasks.toList()},
);

Iterable<Map<String, dynamic>> get _scheduledItems {
  final dates = _items
      .where(
        (item) =>
            (item['kind'] == 'assignment' || item['kind'] == 'event') &&
            DateTime.tryParse('${item['dueAt']}') != null &&
            item['archivedAt'] == null,
      )
      .toList();
  dates.sort(
    (a, b) => DateTime.parse(
      '${a['dueAt']}',
    ).compareTo(DateTime.parse('${b['dueAt']}')),
  );
  return dates;
}

String _className(dynamic id) =>
    '${_classes.where((course) => course['id'] == id).firstOrNull?['title'] ?? ''}';

String _scheduledItem(Map<String, dynamic> item) =>
    '''
  <article class="workspace-item">
    <span class="workspace-pill">${_h(_itemLabels[item['kind']])}</span>
    <h3>${_h(item['title'])}</h3><p>${_h(_className(item['classId']))} · ${_h(_workspaceTime(item['dueAt']))}</p>
    <button class="secondary" data-class="${_attr(item['classId'])}" data-open-item="${_attr(item['id'])}" type="button">Open in class</button>
  </article>''';

String _renderPlanner() {
  final tasks = _personalTasks.toList()
    ..sort((a, b) {
      final done = (a['done'] == true ? 1 : 0).compareTo(
        b['done'] == true ? 1 : 0,
      );
      if (done != 0) return done;
      return '${a['date'] ?? 'z'}'.compareTo('${b['date'] ?? 'z'}');
    });
  return '''
    ${_workspaceHero('Plan your week', 'Keep study tasks, deadlines, and class events together.')}
    ${_workspaceFeedback()}
    <div class="grid two">
      <section class="panel workspace-section">
        <h2>Personal tasks</h2><p class="muted">Saved on this device.</p>
        <form class="workspace-form" data-workspace-form="task">
          <label>New task<input name="title" maxlength="140" required></label>
          <label>Date <span class="muted">(optional)</span><input name="date" type="date"></label>
          <div><button class="primary" type="submit">Add task</button></div>
        </form>
        <div class="workspace-list">
          ${tasks.isEmpty ? _workspaceEmpty('Nothing planned yet', 'Add a reading, revision session, or other reminder.') : tasks.map((task) => '''
            <article class="workspace-item"><h3>${_h(task['title'])}</h3><p class="muted">${_h(_workspaceDate(task['date']))}</p>
              <div class="workspace-actions">
                <button class="secondary" data-workspace-action="toggle-task" data-item="${_attr(task['id'])}" type="button" aria-pressed="${task['done'] == true}">${task['done'] == true ? '✓ Completed' : 'Mark complete'}</button>
                <button class="secondary" data-workspace-action="remove-task" data-item="${_attr(task['id'])}" type="button" aria-label="${_attr('Remove ${task['title']}')}">Remove</button>
              </div>
            </article>''').join()}
        </div>
      </section>
      <section class="panel workspace-section">
        <h2>Class deadlines and events</h2>
        <div class="workspace-list">
          ${_scheduledItems.isEmpty ? _workspaceEmpty('No scheduled class work', _firebaseUser.isEmpty ? 'Sign in and join a class to see its deadlines.' : 'Dates set by your lecturer will appear here.') : _scheduledItems.map(_scheduledItem).join()}
        </div>
      </section>
    </div>''';
}

Iterable<Map<String, dynamic>> get _library sync* {
  yield* _entries(_learningCatalog()['resources']);
  for (final entry in _entries(_learningCatalog()['youtubeReferences'])) {
    yield {...entry, 'kind': 'Video', 'note': entry['topic']};
  }
  for (final entry in _entries(_loksewa['sources'])) {
    yield {
      ...entry,
      'id': 'loksewa-${entry['label']}',
      'title': entry['label'],
      'kind': 'Loksewa',
    };
  }
  for (final entry in _items.where(
    (item) => item['kind'] == 'resource' && item['archivedAt'] == null,
  )) {
    yield {
      ...entry,
      'id': 'erp-${entry['classId']}-${entry['id']}',
      'kind': 'Class material',
      'note': entry['body'],
    };
  }
}

String _resourceResults() {
  final saved = _stateList('bookmarks').toSet();
  final query = _resourceSearch.trim().toLowerCase();
  final items = _library.where((entry) {
    if (_resourceFilter == 'saved' && !saved.contains(entry['id']))
      return false;
    if (_resourceFilter != 'all' &&
        _resourceFilter != 'saved' &&
        _resourceFilter != entry['kind'])
      return false;
    final text = [
      entry['title'],
      entry['kind'],
      entry['note'],
      _className(entry['classId']),
    ].join(' ').toLowerCase();
    return query.isEmpty || query.split(RegExp(r'\s+')).every(text.contains);
  }).toList();
  if (items.isEmpty)
    return _workspaceEmpty(
      'No resources found',
      'Choose another category or search term.',
    );
  return '''<div class="workspace-grid">
      ${items.map((entry) {
    final id = entry['id'];
    final isSaved = saved.contains(id);
    return '''<article class="workspace-card"><span class="workspace-pill">${_h(entry['kind'])}</span>
      <h3>${_h(entry['title'])}</h3><p class="workspace-body">${_h(entry['note'])}</p>
      <div class="workspace-actions">
        ${_workspaceLink(entry['url'], 'Open resource')}
        <button class="secondary bookmark-btn ${isSaved ? 'active' : ''}" data-bookmark="${_attr(id)}" aria-pressed="$isSaved" type="button">${isSaved ? 'Saved' : 'Save'}</button>
      </div></article>''';
  }).join()}
    </div>''';
}

String _renderResources() {
  final categories = {
    'all': 'All resources',
    'saved': 'Saved',
    for (final entry in _library) '${entry['kind']}': '${entry['kind']}',
  };
  if (!categories.containsKey(_resourceFilter)) _resourceFilter = 'all';
  return '''
    ${_workspaceHero('Resource library', 'Search official TU, RRM, and PSC pages alongside course references, videos, and class materials.', action: _workspaceJump('official', 'Browse official notices'))}
    <div class="workspace-toolbar">
      <label>Search resources<input id="resourceSearch" type="search" value="${_attr(_resourceSearch)}" placeholder="Search by topic or title"></label>
      <label>Category<select id="resourceFilter">
        ${categories.entries.map((entry) => '<option value="${_attr(entry.key)}" ${_resourceFilter == entry.key ? 'selected' : ''}>${_h(entry.value)}</option>').join()}
      </select></label>
    </div>
    <section id="resourceResults" class="workspace-section" aria-label="Resource results">${_resourceResults()}</section>
  ''';
}

String _renderDashboard() {
  final firstName = '${_firebaseUser['displayName'] ?? ''}'
      .trim()
      .split(RegExp(r'\s+'))
      .first;
  final displayName = firstName.isEmpty ? '' : ', $firstName';
  final completed = _stateList(
    'completedLessons',
  ).where((id) => _entries(_lessons()).any((item) => item['id'] == id)).length;
  final lessonItems = _entries(_lessons()).toList();
  final completedIds = _stateList('completedLessons').toSet();
  final unfinished = lessonItems
      .where((lesson) => !completedIds.contains(lesson['id']))
      .toList();
  final nextLesson = unfinished.isEmpty ? null : unfinished.first;
  final attempts = _asList(_learningState['quizAttempts']).reversed.toList();
  final latestAttempt = attempts.isEmpty ? null : _asMap(attempts.first);
  final now = DateTime.now();
  final upcoming = _scheduledItems
      .where((item) => DateTime.parse('${item['dueAt']}').isAfter(now))
      .take(3);
  final updates =
      _items
          .where(
            (item) =>
                item['kind'] == 'announcement' && item['archivedAt'] == null,
          )
          .toList()
        ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
  return '''
    ${_workspaceHero('Welcome$displayName', _isLecturer ? 'Manage your teaching, share materials, and keep up with class activity.' : 'Pick up your coursework, track what’s due, and find the resources you need.', action: _workspaceJump('classes', _isLecturer ? 'Teaching workspace' : 'Open classes', primary: true), dashboard: true)}
    ${_courseAccountStrip()}
    <div class="grid three dashboard-metrics">
      ${_metric(_isLecturer ? 'Teaching' : 'My classes', _classes.length, '')}
      ${_metric('Lessons complete', '$completed / ${_lessons().length}', 'present')}
      ${_metric(_isLecturer ? 'To grade' : 'Saved resources', _isLecturer ? _submissions.where((item) => item['gradedAt'] == null).length : _stateList('bookmarks').length, '')}
    </div>
    <div class="grid two study-next-row">
      <section class="panel continue-panel">
        <p class="workspace-kicker">STUDY STUDIO</p>
        <h2>${nextLesson == null ? 'All lessons completed' : 'Continue your course'}</h2>
        ${nextLesson == null ? '<p class="muted">Revisit a lesson or start another practice set.</p><button class="primary nav-jump" data-go="learning" type="button">Open Study Studio</button>' : '''
          <p>${_h(_headline(nextLesson['titleNe'], nextLesson['titleEn']))}</p>
          <button class="primary continue-lesson" data-lesson="${_attr(nextLesson['id'])}" type="button">Read next lesson</button>
        '''}
        <span class="muted">$completed of ${lessonItems.length} lessons complete</span>
      </section>
      <section class="panel recent-practice-panel">
        <p class="workspace-kicker">PRACTICE</p>
        <h2>Latest test</h2>
        ${latestAttempt == null ? '<p class="muted">Your completed practice sets and scores will appear here.</p>' : '''
          <p><strong>${_h(latestAttempt['title'] ?? latestAttempt['topic'] ?? 'Practice')}</strong></p>
          <p>${latestAttempt['score'] == null ? 'Completed · self-review' : 'Score ${_h(latestAttempt['score'])}% · ${_h(latestAttempt['correct'] ?? 0)}/${_h(latestAttempt['graded'] ?? 0)} correct'}</p>
        '''}
        <button class="secondary nav-jump" data-go="learning" type="button">Open practice</button>
      </section>
    </div>
    <div class="grid two">
      <section class="panel workspace-section"><div class="section-head"><h2>Coming up</h2>${_workspaceJump('planner', 'Open planner')}</div>
        ${upcoming.isEmpty ? _workspaceEmpty('No upcoming class dates', 'Use the planner to organize your own tasks and see class deadlines.') : '<div class="workspace-list">${upcoming.map(_scheduledItem).join()}</div>'}
      </section>
      <section class="panel workspace-section"><div class="section-head"><h2>Announcements</h2>${_workspaceJump('classes', 'Open classes')}</div>
        ${updates.isEmpty ? _workspaceEmpty('You’re all caught up', 'Announcements from your classes will appear here.') : '<div class="workspace-list">${updates.take(3).map((item) => '''
          <article class="workspace-item"><h3>${_h(item['title'])}</h3><p>${_h(_className(item['classId']))}</p>
            <button class="secondary" data-class="${_attr(item['classId'])}" data-open-item="${_attr(item['id'])}" type="button">Read announcement</button>
          </article>''').join()}</div>'}
      </section>
    </div>
    <section class="workspace-section">
      <h2>Study tools</h2>
      <div class="grid three">
        ${_quickNavCard('learning', 'Study Studio', 'Lessons, notes, and practice questions')}
        ${_quickNavCard('resources', 'Resource library', 'Find books, videos, and class materials')}
        ${_quickNavCard('coursework', 'Syllabus', 'Philosophy units, glossary, and notices')}
        ${_quickNavCard('loksewa', 'Loksewa', 'Public service exam preparation')}
        ${_quickNavCard('ai', 'AI tutor', 'Questions, translation, and practice feedback')}
      </div>
    </section>
  ''';
}
