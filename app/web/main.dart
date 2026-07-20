import 'dart:async';
import 'dart:convert';
import 'dart:html';
import 'dart:js_util' as js_util;

final _htmlEscape = HtmlEscape();

Map<String, dynamic> _data = {};
Map<String, dynamic> _coursework = {};
Map<String, dynamic> _learningState = {};
Map<String, dynamic> _loksewa = {};
Map<String, dynamic> _endpoints = {};
Map<String, dynamic> _firebaseUser = {};
String _activeTab = 'dashboard';
String _syncMode = 'local';
String _campusSyncStatus = 'Campus attendance endpoint pending';
String _learningSyncStatus = 'Learning endpoint pending';
String _campusSession = '';

void main() {
  _campusSession = window.sessionStorage['icampusCampusSession'] ?? '';
  final hashTab = window.location.hash.replaceFirst('#', '');
  if (hashTab.isNotEmpty) _activeTab = _normalizeTab(hashTab);

  querySelectorAll('[data-tab]').forEach((element) {
    element.onClick.listen((event) {
      event.preventDefault();
      _activeTab = _normalizeTab(
        element.getAttribute('data-tab') ?? 'dashboard',
      );
      window.location.hash = _activeTab;
      _saveLastOpened();
      _render();
    });
  });

  for (final id in [
    '#yearSelect',
    '#monthSelect',
    '#officeSelect',
    '#employeeSelect',
  ]) {
    querySelector(id)?.onChange.listen((_) => _loadData());
  }
  querySelector('#refreshBtn')?.onClick.listen((_) => _loadData());
  window.onHashChange.listen((_) {
    final tab = window.location.hash.replaceFirst('#', '');
    if (tab.isNotEmpty) {
      _activeTab = _normalizeTab(tab);
      _render();
    }
  });

  _loadData();
}

String _normalizeTab(String tab) {
  switch (tab) {
    case 'overview':
      return 'dashboard';
    case 'report':
    case 'calendar':
      return 'attendance';
    case 'darshan':
      return 'coursework';
    default:
      return tab;
  }
}

Future<void> _loadData() async {
  _setStatus('iCampus services sync हुँदैछन्...', true);
  if (await _tryLoadFirebaseData()) return;

  await _loadLocalDevelopmentData();
}

Future<void> _loadLocalDevelopmentData() async {
  try {
    _syncMode = 'local';
    await Future.wait([
      _loadLearningDomainFromLocalOrStatic(),
      _loadCampusDomainFromCampusEndpoint(),
    ]);
  } finally {
    _populateControls();
    _render();
  }
}

Future<bool> _tryLoadFirebaseData() async {
  if (!_hasFirebaseBridge()) return false;
  try {
    final init = await _firebaseJson(
      'init',
    ).timeout(const Duration(seconds: 8));
    _firebaseUser = _asMap(init['user']);
    _syncMode = 'firebase';

    final results = await Future.wait([
      _loadStaticJson('/data/coursework.json'),
      _loadStaticJson('/data/loksewa.json'),
      _loadStaticJson('/data/endpoints.json'),
      _firebaseJson('loadUserState'),
    ]).timeout(const Duration(seconds: 10));
    _coursework = _asMap(results[0]);
    _loksewa = _asMap(results[1]);
    _endpoints = _asMap(results[2]);
    _coursework['aiEnabled'] = true;
    _learningState = _asMap(results[3]['state']);
    if (_learningState.isEmpty) _learningState = _defaultLearningState();
    _learningSyncStatus = _firebaseUser.isEmpty
        ? 'Learning catalog ready; Google Sign-in is only for CourseWork progress sync'
        : 'Learning endpoint ready: Firebase catalog + Firestore CourseWork progress';

    await _loadCampusDomainFromCampusEndpoint();

    _populateControls();
    _render();
    return true;
  } catch (error) {
    _firebaseUser = {};
    _setStatus('Firebase fallback: $error', true);
    return false;
  }
}

Future<void> _loadLearningDomainFromLocalOrStatic() async {
  final results = await Future.wait([
    _loadStaticJson('/data/coursework.json'),
    _loadStaticJson('/data/loksewa.json'),
    _loadStaticJson('/data/endpoints.json'),
  ]);
  _coursework = _asMap(results[0]);
  _loksewa = _asMap(results[1]);
  _endpoints = _asMap(results[2]);
  if (_learningState.isEmpty) _learningState = _defaultLearningState();
  _learningSyncStatus =
      'Learning catalog ready. Sign in with Google only to sync Learning progress and use AI.';
}

Future<void> _loadCampusDomainFromCampusEndpoint() async {
  if (!_hasCampusSession()) {
    _data = _emptyAttendanceData();
    _campusSyncStatus =
        'Campus attendance is separate. Sign in with your Campus HRM account to load it.';
    return;
  }
  final base = _campusApiBase();
  try {
    final export = await _campusGet(_exportUrl());
    _data = _asMap(jsonDecode(export));
    _campusSyncStatus = base.isEmpty
        ? 'Campus attendance endpoint ready: same-origin HRM proxy'
        : 'Campus attendance endpoint ready: $base';
  } catch (error) {
    if ('$error'.contains('401')) _clearCampusSession();
    _data = _emptyAttendanceData();
    final target = base.isEmpty ? 'same-origin campus gateway' : '$base/export';
    _campusSyncStatus =
        'Campus attendance is unavailable at $target. '
        'Sign in again with Campus HRM or try again shortly.';
  }
}

String _campusApiBase() {
  final override = js_util.getProperty(
    js_util.globalThis,
    'iCampusCampusApiBase',
  );
  final overrideText = override == null ? '' : '$override'.trim();
  if (overrideText.isNotEmpty && overrideText != 'null') {
    return overrideText.replaceFirst(RegExp(r'/$'), '');
  }

  final configured = _asMap(_endpoints['campus'])['apiBase'];
  final configuredText = configured == null ? '' : '$configured'.trim();
  if (configuredText.isEmpty || configuredText == 'null') return '';
  return configuredText.replaceFirst(RegExp(r'/$'), '');
}

String _campusApiUrl(String path) {
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  final base = _campusApiBase();
  if (base.isEmpty) return path;
  return '$base$path';
}

String _learningApiBase() {
  final override = js_util.getProperty(
    js_util.globalThis,
    'iCampusLearningApiBase',
  );
  final overrideText = override == null ? '' : '$override'.trim();
  if (overrideText.isNotEmpty && overrideText != 'null') {
    return overrideText.replaceFirst(RegExp(r'/$'), '');
  }

  final configured = _asMap(_endpoints['learning'])['apiBase'];
  final configuredText = configured == null ? '' : '$configured'.trim();
  if (configuredText.isEmpty || configuredText == 'null') return '';
  return configuredText.replaceFirst(RegExp(r'/$'), '');
}

String _learningApiUrl(String path) {
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  final base = _learningApiBase();
  if (base.isEmpty) return path;
  return '$base$path';
}

bool _hasFirebaseBridge() {
  final bridge = js_util.getProperty(js_util.globalThis, 'iCampusFirebase');
  return bridge != null;
}

Future<Map<String, dynamic>> _firebaseJson(
  String method, [
  List<dynamic> args = const [],
]) async {
  final bridge = js_util.getProperty(js_util.globalThis, 'iCampusFirebase');
  if (bridge == null) throw StateError('Firebase bridge not loaded');
  final promise = js_util.callMethod(bridge, method, args);
  final text = await js_util.promiseToFuture<String>(promise);
  return _asMap(jsonDecode(text));
}

Future<Map<String, String>> _learningHeaders() async {
  if (_firebaseUser.isEmpty || !_hasFirebaseBridge()) {
    throw StateError('Sign in with Google to use Learning AI.');
  }
  final token = await _firebaseJson('getIdToken');
  final idToken = '${token['token'] ?? ''}'.trim();
  if (idToken.isEmpty)
    throw StateError('Your Learning sign-in has expired. Sign in again.');
  return {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $idToken',
  };
}

Future<Map<String, dynamic>> _loadStaticJson(String url) async {
  final text = await HttpRequest.getString(url);
  return _asMap(jsonDecode(text));
}

Map<String, dynamic> _defaultLearningState() {
  return {
    'version': 2,
    'settings': {'language': 'both', 'compactMode': false},
    'completedLessons': <String>[],
    'bookmarks': <String>[],
    'notes': <String, dynamic>{},
    'quizAttempts': <dynamic>[],
    'lastOpened': 'dashboard',
  };
}

Map<String, dynamic> _emptyAttendanceData() {
  final now = DateTime.now();
  final iso = now.toIso8601String().substring(0, 10);
  return {
    'defaults': {
      'year': '2083/84',
      'month': '${now.month}',
      'monthName': 'Campus endpoint',
      'office': 'rrm-campus-janakpur',
      'employee': '315037',
      'datefrom': iso,
      'dateto': iso,
    },
    'fiscalYears': [
      {'Id': '2083/84', 'Name': '2083/84'},
    ],
    'monthNames': {for (var i = 1; i <= 12; i++) '$i': '$i'},
    'offices': {
      'OfficeDetail': [
        {'Id': 'rrm-campus-janakpur', 'Name': 'RRM Campus Janakpur'},
      ],
    },
    'employees': [
      {'Id': '315037', 'EmployeeNo': '315037', 'Name': 'iCampus Student'},
    ],
    'dashboard': {
      'EmployeeDetail': [
        {'Name': 'iCampus Student', 'EmployeeNo': '315037'},
      ],
    },
    'profile': {
      'EmployeeDetail': [
        {
          'Name': 'iCampus Student',
          'EmployeeNo': '315037',
          'OfficeName': 'RRM Campus Janakpur',
          'DepartmentName': 'Darshan Shastra',
          'DesignationName': 'Student',
        },
      ],
    },
    'attendanceReport': [
      {
        'employeeAttendanceReport': [
          {
            'BasicDetail': [
              {
                'EmployeeName': 'iCampus Student',
                'DesignationName': 'Student',
                'DepartmentName': 'Darshan Shastra',
                'ReportTitle': 'RRM Campus Janakpur',
              },
            ],
            'AttendanceDetail': [
              {
                'Day': 0,
                'Present': 0,
                'Absent': 0,
                'Leave': 0,
                'Visit': 0,
                'Field': 0,
                'Holiday': 0,
                'WeekOff': 0,
              },
            ],
            'AttendanceSummary': <dynamic>[],
          },
        ],
      },
    ],
  };
}

String _exportUrl() {
  final campus = _asMap(_endpoints['campus']);
  final path = '${campus['exportPath'] ?? '/export'}';
  final params = <String, String>{};
  void add(String key, String selector) {
    final value = (querySelector(selector) as SelectElement?)?.value ?? '';
    if (value.isNotEmpty) params[key] = value;
  }

  add('year', '#yearSelect');
  add('month', '#monthSelect');
  add('office', '#officeSelect');
  add('employee', '#employeeSelect');
  final query = params.entries
      .map(
        (entry) =>
            '${Uri.encodeQueryComponent(entry.key)}=${Uri.encodeQueryComponent(entry.value)}',
      )
      .join('&');
  return query.isEmpty ? path : '$path?$query';
}

bool _hasCampusSession() => _campusSession.trim().isNotEmpty;

Future<String> _campusGet(String path) async {
  final request = await HttpRequest.request(
    _campusApiUrl(path),
    method: 'GET',
    requestHeaders: {'Authorization': 'Bearer $_campusSession'},
  );
  return request.responseText ?? '';
}

String _campusSessionUrl() {
  final campus = _asMap(_endpoints['campus']);
  return _campusApiUrl('${campus['sessionPath'] ?? '/session'}');
}

void _clearCampusSession() {
  _campusSession = '';
  window.sessionStorage.remove('icampusCampusSession');
}

void _populateControls() {
  final defaults = _asMap(_data['defaults']);
  _fillSelect(
    '#yearSelect',
    _asList(_data['fiscalYears']),
    (row) => '${row['Id'] ?? ''}',
    (row) => '${row['Name'] ?? row['Id'] ?? ''}',
    '${defaults['year'] ?? ''}',
  );

  final months = _asMap(_data['monthNames']);
  _fillSelect(
    '#monthSelect',
    List.generate(12, (index) {
      final value = index + 1;
      return {'Id': '$value', 'Name': months['$value'] ?? '$value'};
    }),
    (row) => '${row['Id']}',
    (row) => '${row['Name']}',
    '${defaults['month'] ?? ''}',
  );

  _fillSelect(
    '#officeSelect',
    _asList(_asMap(_data['offices'])['OfficeDetail']),
    (row) => '${row['Id'] ?? ''}',
    (row) => '${row['Name'] ?? row['Alias'] ?? row['Id'] ?? ''}',
    '${defaults['office'] ?? ''}',
  );

  _fillSelect(
    '#employeeSelect',
    _asList(_data['employees']),
    (row) => '${row['Id'] ?? ''}',
    (row) {
      final no = row['EmployeeNo'] == null ? '' : ' [${row['EmployeeNo']}]';
      return '${row['Name'] ?? row['Id'] ?? ''}$no';
    },
    '${defaults['employee'] ?? ''}',
  );
}

void _fillSelect(
  String selector,
  List<dynamic> rows,
  String Function(Map<String, dynamic>) valueOf,
  String Function(Map<String, dynamic>) labelOf,
  String selected,
) {
  final select = querySelector(selector) as SelectElement?;
  if (select == null) return;
  select.children.clear();
  if (rows.isEmpty) {
    select.append(OptionElement(data: 'No data', value: ''));
    return;
  }
  var hasSelected = false;
  for (final item in rows) {
    final row = _asMap(item);
    final value = valueOf(row);
    final option = OptionElement(data: labelOf(row), value: value);
    select.append(option);
    if (value == selected) hasSelected = true;
  }
  select.value = hasSelected ? selected : valueOf(_asMap(rows.first));
}

void _render() {
  _syncNav();
  _syncTopbarControls();
  _refreshDomainStatus();
  final title = querySelector('#pageTitle');
  if (title != null) title.text = _titleFor(_activeTab);

  switch (_activeTab) {
    case 'attendance':
      _setContent(_renderAttendance());
      Timer.run(_attachPageActions);
      break;
    case 'coursework':
      _setContent(_renderCoursework());
      Timer.run(_attachPageActions);
      break;
    case 'learning':
      _setContent(_renderLearning());
      Timer.run(_attachPageActions);
      break;
    case 'loksewa':
      _setContent(_renderLoksewa());
      Timer.run(_attachPageActions);
      break;
    case 'ai':
      _setContent(_renderAiLab());
      Timer.run(_attachPageActions);
      break;
    case 'profile':
      _setContent(_renderProfile());
      break;
    case 'settings':
      _setContent(_renderSettings());
      Timer.run(_attachPageActions);
      break;
    case 'dashboard':
    default:
      _setContent(_renderDashboard());
      Timer.run(_attachPageActions);
      break;
  }
}

String _titleFor(String tab) {
  final language = _language();
  switch (tab) {
    case 'attendance':
      return language == 'ne' ? 'हाजिरी' : 'Attendance';
    case 'coursework':
      return language == 'ne' ? 'CourseWork सूचना' : 'CourseWork';
    case 'learning':
      return language == 'ne' ? 'अध्ययन' : 'Learning';
    case 'loksewa':
      return language == 'ne' ? 'लोकसेवा' : 'Loksewa';
    case 'ai':
      return 'AI Tutor';
    case 'profile':
      return language == 'ne' ? 'प्रोफाइल' : 'Profile';
    case 'settings':
      return language == 'ne' ? 'सेटिङ' : 'Settings';
    default:
      return 'iCampus';
  }
}

void _syncNav() {
  querySelectorAll('[data-tab]').forEach((element) {
    final active = element.getAttribute('data-tab') == _activeTab;
    element.classes.toggle('active', active);
  });
}

void _syncTopbarControls() {
  final actions = querySelector('.actions');
  if (actions == null) return;
  actions.classes.toggle('learning-only', !_usesCampusSelectors(_activeTab));
}

bool _usesCampusSelectors(String tab) {
  return tab == 'dashboard' || tab == 'attendance' || tab == 'profile';
}

void _refreshDomainStatus() {
  final status = _domainStatus();
  _setStatus(status, status.trim().isNotEmpty);
}

String _domainStatus() {
  switch (_activeTab) {
    case 'attendance':
    case 'profile':
      return _campusSyncStatus;
    case 'coursework':
    case 'learning':
    case 'loksewa':
    case 'ai':
      return _learningSyncStatus;
    case 'settings':
      return 'Campus: $_campusSyncStatus / Learning: $_learningSyncStatus';
    case 'dashboard':
    default:
      return 'Campus: $_campusSyncStatus / Learning: $_learningSyncStatus';
  }
}

String _renderDashboard() {
  final employee = _employee();
  final summary = _attendanceSummary();
  final basic = _firstMap(_report()['BasicDetail']);
  final defaults = _asMap(_data['defaults']);
  final today = _todayOrLatestRow();
  final aiEnabled = _coursework['aiEnabled'] == true;
  final completed = _stateList('completedLessons').length;
  final totalLessons = _lessons().length;
  final pct = totalLessons == 0 ? 0 : (completed / totalLessons * 100).round();
  final employeeName = employee['Name'] ?? basic['EmployeeName'] ?? 'Student';
  final language = _language();
  final greeting = language == 'en'
      ? 'Welcome, $employeeName'
      : 'नमस्ते, $employeeName';
  final heroCopy = language == 'en'
      ? 'Attendance, CourseWork, Learning, Loksewa, and AI Tutor in one place.'
      : 'हाजिरी, CourseWork, Learning, Loksewa र AI Tutor एउटै ठाउँमा।';
  final period = [
    defaults['monthName'],
    '${defaults['datefrom'] ?? ''} to ${defaults['dateto'] ?? ''}',
  ].where((value) => '$value'.trim().isNotEmpty).join(' / ');

  return '''
    <section class="app-hero">
      <div>
        <p class="eyebrow">RRM Campus Janakpur / TU HRM</p>
        <h2>${_h(greeting)}</h2>
        <p>${_h(heroCopy)}</p>
      </div>
      <div class="hero-stat">
        <span>${_t('AI अवस्था', 'AI status')}</span>
        <strong>${aiEnabled ? 'Active' : 'Setup'}</strong>
      </div>
    </section>

    <div class="grid four">
      ${_metric(_t('उपस्थित', 'Present'), summary['Present'], 'present')}
      ${_metric(_t('अनुपस्थित', 'Absent'), summary['Absent'], 'absent')}
      ${_metric(_t('बिदा', 'Leave'), summary['Leave'], 'leave')}
      ${_metric(_t('अध्ययन', 'Learning'), '$pct%', '')}
    </div>

    <div class="grid two">
      <div class="panel">
        <div class="section-head">
          <div>
            <h2>${_t('आज / पछिल्लो हाजिरी', 'Today / latest attendance')}</h2>
            <p class="muted">${_h(period)}</p>
          </div>
          ${_statusTag(today)}
        </div>
        <div class="key-values">
          ${_kv(_t('मिति', 'Date'), _dateOnly(today['Date']))}
          ${_kv(_t('दिन', 'Day'), _weekday(today['WeekDay']))}
          ${_kv(_t('Check In', 'Check In'), today['CheckIn'])}
          ${_kv(_t('Check Out', 'Check Out'), today['CheckOut'])}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('Course progress', 'Course progress')}</h2>
        <div class="progress-ring" style="--value:${pct.clamp(0, 100)}">
          <strong>$pct%</strong>
          <span>${_t('पूरा', 'complete')}</span>
        </div>
        <p class="muted">${_t('$completed / $totalLessons lesson पूरा', '$completed / $totalLessons lessons complete')}</p>
      </div>
    </div>

    <div class="grid three">
      ${_quickNavCard('attendance', _t('हाजिरी हेर्नुहोस्', 'View attendance'), _t('Calendar, trends, report', 'Calendar, trends, report'))}
      ${_quickNavCard('coursework', _t('CourseWork सूचना', 'CourseWork info'), _t('Syllabus, notices, glossary', 'Syllabus, notices, glossary'))}
      ${_quickNavCard('learning', _t('अध्ययन सुरु गर्नुहोस्', 'Start learning'), _t('Lessons, tests, notes', 'Lessons, tests, notes'))}
    </div>
  ''';
}

String _renderAttendance() {
  if (!_hasCampusSession()) return _renderCampusSignIn();
  final summary = _attendanceSummary();
  final rows = _attendanceRows();
  final defaults = _asMap(_data['defaults']);
  final lateCount = rows.where((item) {
    final row = _asMap(item);
    final remark = '${row['CheckInRemarks'] ?? row['InRemarks'] ?? ''}';
    return remark.contains('ढिलो') || remark.toLowerCase().contains('late');
  }).length;

  return '''
    <section class="sub-hero">
      <div>
        <p class="eyebrow">Campus HRM / Attendance endpoint</p>
        <h2>${_t('हाजिरी Dashboard', 'Attendance Dashboard')}</h2>
        <p>${_h(defaults['monthName'])} / ${_h(defaults['datefrom'])} - ${_h(defaults['dateto'])}<br>${_h(_campusSyncStatus)}</p>
      </div>
      <button id="downloadJson" class="secondary" type="button">${_t('Export JSON', 'Export JSON')}</button>
    </section>

    <div class="grid four">
      ${_metric(_t('कुल दिन', 'Total'), summary['Day'], '')}
      ${_metric(_t('उपस्थित', 'Present'), summary['Present'], 'present')}
      ${_metric(_t('अनुपस्थित', 'Absent'), summary['Absent'], 'absent')}
      ${_metric(_t('ढिलो', 'Late'), lateCount, 'leave')}
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Monthly mix', 'Monthly mix')}</h2>
        <div class="donut-wrap">
          <div class="donut" style="${_donutStyle(summary)}"></div>
          <div class="legend">
            ${_legend(_t('उपस्थित', 'Present'), summary['Present'], 'var(--green)')}
            ${_legend(_t('अनुपस्थित', 'Absent'), summary['Absent'], 'var(--red)')}
            ${_legend(_t('Week Off', 'Week Off'), summary['WeekOff'], 'var(--cyan)')}
            ${_legend(_t('बिदा', 'Leave'), summary['Leave'], 'var(--violet)')}
          </div>
        </div>
      </div>
      <div class="panel">
        <h2>${_t('Trend bars', 'Trend bars')}</h2>
        <div class="trend-list">
          ${_trendBar(_t('उपस्थित', 'Present'), summary['Present'], summary['Day'], 'present')}
          ${_trendBar(_t('अनुपस्थित', 'Absent'), summary['Absent'], summary['Day'], 'absent')}
          ${_trendBar(_t('Week Off', 'Week Off'), summary['WeekOff'], summary['Day'], 'weekend')}
          ${_trendBar(_t('Leave/Visit/Field', 'Leave/Visit/Field'), _toNum(summary['Leave']) + _toNum(summary['Visit']) + _toNum(summary['Field']), summary['Day'], 'leave')}
        </div>
      </div>
    </div>

    <div class="panel">
      <h2>${_t('Calendar heatmap', 'Calendar heatmap')}</h2>
      ${_calendarGrid(rows)}
    </div>

    <div class="panel">
      <h2>${_t('Full attendance report', 'Full attendance report')}</h2>
      ${_attendanceTable(rows)}
    </div>
  ''';
}

String _renderCampusSignIn() {
  return '''
    <section class="campus-access">
      <div class="campus-access-copy">
        <p class="eyebrow">Independent campus system</p>
        <h2>${_t('Campus HRM मा प्रवेश गर्नुहोस्', 'Connect Campus HRM')}</h2>
        <p>${_t('हाजिरी Campus HRM बाट मात्र आउँछ। Google वा Learning Account सँग यसलाई जोडिँदैन।', 'Attendance comes only from Campus HRM. It is not connected to Google or your Learning account.')}</p>
        <div class="security-points">
          <span>${_t('अलग Campus login', 'Separate Campus login')}</span>
          <span>${_t('८ घण्टाको सुरक्षित session', 'Secure 8-hour session')}</span>
          <span>${_t('Firestore मा password भण्डारण हुँदैन', 'Password is never stored in Firestore')}</span>
        </div>
      </div>
      <form id="campusSignInForm" class="campus-form">
        <label for="campusUsername">${_t('HRM प्रयोगकर्ता नाम', 'HRM username')}</label>
        <input id="campusUsername" class="text-input" type="text" autocomplete="username" inputmode="numeric" required>
        <label for="campusPassword">${_t('HRM पासवर्ड', 'HRM password')}</label>
        <input id="campusPassword" class="text-input" type="password" autocomplete="current-password" required>
        <button id="campusSignInBtn" class="primary" type="submit">${_t('हाजिरी खोल्नुहोस्', 'Open attendance')}</button>
        <p class="form-note">${_t('यो login केवल तपाईंको device session का लागि हो।', 'This sign-in is only for this device session.')}</p>
      </form>
    </section>
  ''';
}

String _renderCoursework() {
  final info = _asMap(_coursework['information']);
  final hero = _asMap(info['hero']);
  final syllabus = _asList(info['syllabusExplorer']);
  final glossary = _asList(info['glossary']);
  final updates = _asList(_coursework['officialUpdates']);
  final sources = _asList(_coursework['sources']);
  final prompts = _asList(info['quickPrompts']);

  return '''
    <section class="app-hero coursework-hero">
      <div>
        <p class="eyebrow">Learning endpoint / CourseWork Information</p>
        <h2>${_h(_headline(hero['ne'] ?? 'दर्शनशास्त्र', hero['en'] ?? 'Philosophy'))}</h2>
        <p>${_h(hero['detail'])}</p>
      </div>
      <button class="primary nav-jump" data-go="learning" type="button">${_t('अध्ययन खोल्नुहोस्', 'Open Learning')}</button>
    </section>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Syllabus explorer', 'Syllabus explorer')}</h2>
        <div class="card-list">
          ${syllabus.map(_syllabusCard).join()}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('Official updates', 'Official updates')}</h2>
        <div class="notice-stack">
          ${updates.take(8).map(_noticeCard).join()}
        </div>
      </div>
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Glossary', 'Glossary')}</h2>
        <div class="glossary-grid">
          ${glossary.map(_glossaryCard).join()}
        </div>
      </div>
      <div class="panel ai-mini">
        <h2>${_t('Ask from course context', 'Ask from course context')}</h2>
        <div class="prompt-row">
          ${prompts.map((prompt) => '<button class="prompt-chip" data-prompt="${_attr(prompt)}" type="button">${_h(prompt)}</button>').join()}
        </div>
        <textarea id="aiQuestion" rows="4" placeholder="${_t('यहाँ प्रश्न लेख्नुहोस्...', 'Write your question here...')}"></textarea>
        <button id="aiAskBtn" class="primary" type="button">${_t('AI लाई सोध्नुहोस्', 'Ask AI')}</button>
        <div id="aiAnswer" class="ai-answer">${_t('AI answer यहाँ देखिन्छ।', 'AI answer appears here.')}</div>
      </div>
    </div>

    <div class="panel">
      <h2>${_t('Official and open sources', 'Official and open sources')}</h2>
      <div class="source-grid">
        ${sources.map(_sourceCard).join()}
      </div>
    </div>
  ''';
}

String _renderLearning() {
  final lessons = _lessons();
  final resources = _asList(_learningCatalog()['resources']);
  final questionBank = _asList(_learningCatalog()['questionBank']);
  final mockTests = _asList(_learningCatalog()['mockTests']);
  final youtube = _asList(_learningCatalog()['youtubeReferences']);
  final completed = _stateList('completedLessons').toSet();
  final bookmarks = _stateList('bookmarks').toSet();
  final notes = _asMap(_learningState['notes']);

  return '''
    <section class="sub-hero">
      <div>
        <p class="eyebrow">Learning endpoint / TutorialPoint style</p>
        <h2>${_h(_headline('दर्शनशास्त्र Learning Studio', 'Philosophy Learning Studio'))}</h2>
        <p>${_t('Lessons, notes, books, questions, mock tests, QA, and YouTube references.', 'Lessons, notes, books, questions, mock tests, QA, and YouTube references.')}</p>
      </div>
      <button class="primary generate-test" data-topic="दर्शनशास्त्र Foundation" type="button">${_t('AI Test बनाउनुहोस्', 'Generate AI Test')}</button>
    </section>

    <div class="topic-row">
      ${['प्रमाण', 'न्याय', 'चार्वाक', 'नीतिशास्त्र', 'बौद्ध', 'वेदान्त', 'Kant', 'Loksewa'].map((topic) => '<button class="topic-chip generate-test" data-topic="${_attr(topic)}" type="button">${_h(topic)}</button>').join()}
    </div>

    <div class="lesson-grid">
      ${lessons.map((lesson) {
    final item = _asMap(lesson);
    final id = '${item['id']}';
    return _lessonCard(item, completed.contains(id), bookmarks.contains(id), notes[id]);
  }).join()}
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Question bank', 'Question bank')}</h2>
        <div class="card-list">
          ${questionBank.map(_questionCard).join()}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('Mock tests', 'Mock tests')}</h2>
        <div class="card-list">
          ${mockTests.map(_mockCard).join()}
        </div>
      </div>
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Books and references', 'Books and references')}</h2>
        <div class="resource-list">
          ${resources.map((item) => _resourceCard(item, bookmarks.contains('${_asMap(item)['id']}'))).join()}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('YouTube references', 'YouTube references')}</h2>
        <div class="resource-list">
          ${youtube.map(_youtubeCard).join()}
        </div>
      </div>
    </div>

    <div class="panel">
      <h2>${_t('Generated test / result', 'Generated test / result')}</h2>
      <div id="testResult" class="ai-answer light">${_t('Topic chip वा Generate AI Test थिचेपछि test यहाँ देखिन्छ।', 'A generated test will appear here after selecting a topic.')}</div>
    </div>
  ''';
}

String _renderLoksewa() {
  final tracks = _asList(_loksewa['tracks']);
  final mocks = _asList(_loksewa['mockTests']);
  final sources = _asList(_loksewa['sources']);
  final updates = _asList(_loksewa['officialUpdates']);

  return '''
    <section class="app-hero loksewa-hero">
      <div>
        <p class="eyebrow">Learning endpoint / PSC Lok Sewa</p>
        <h2>${_h(_headline('लोकसेवा तयारी केन्द्र', 'Loksewa Preparation Centre'))}</h2>
        <p>${_t('दर्शनशास्त्र, ethics, reasoning, governance, essay/interview practice, र official PSC links।', 'Philosophy, ethics, reasoning, governance, essay/interview practice, and official PSC links.')}</p>
      </div>
      <a class="hero-link" href="https://psc.gov.np/" target="_blank" rel="noopener">PSC.gov.np</a>
    </section>

    <div class="grid four">
      ${tracks.map(_loksewaTrack).join()}
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Loksewa mock tests', 'Loksewa mock tests')}</h2>
        <div class="card-list">
          ${mocks.map(_mockCard).join()}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('PSC official updates', 'PSC official updates')}</h2>
        <div class="notice-stack">
          ${(updates.isEmpty ? sources : updates).map(_noticeCard).join()}
        </div>
      </div>
    </div>
  ''';
}

String _renderAiLab() {
  final aiEnabled = _coursework['aiEnabled'] == true;
  return '''
    <section class="sub-hero">
      <div>
        <p class="eyebrow">Groq AI / Server side</p>
        <h2>${_t('AI Tutor Lab', 'AI Tutor Lab')}</h2>
        <p>${aiEnabled ? _t('Ask, translation, test generation, र answer grading सक्रिय छन्।', 'Ask, translation, test generation, and answer grading are active.') : _t('GROQ_API_KEY नहुँदा fallback mode चल्छ।', 'Fallback mode is active until GROQ_API_KEY is set.')}</p>
      </div>
    </section>

    <div class="grid two">
      <div class="panel ai-mini">
        <h2>${_t('Ask anything', 'Ask anything')}</h2>
        <textarea id="aiQuestion" rows="5" placeholder="${_t('दर्शनशास्त्र, TU, syllabus, Loksewa...', 'Philosophy, TU, syllabus, Loksewa...')}"></textarea>
        <button id="aiAskBtn" class="primary" type="button">${_t('Ask AI', 'Ask AI')}</button>
        <div id="aiAnswer" class="ai-answer">${_t('AI answer यहाँ देखिन्छ।', 'AI answer appears here.')}</div>
      </div>
      <div class="panel ai-mini">
        <h2>${_t('Translate', 'Translate')}</h2>
        <textarea id="translateText" rows="5" placeholder="${_t('Translate गर्न text राख्नुहोस्', 'Paste text to translate')}"></textarea>
        <div class="segmented">
          <button class="secondary translate-btn" data-target="ne" type="button">नेपाली</button>
          <button class="secondary translate-btn" data-target="en" type="button">English</button>
        </div>
        <div id="translateResult" class="ai-answer light"></div>
      </div>
    </div>

    <div class="grid two">
      <div class="panel">
        <h2>${_t('Generate question test', 'Generate question test')}</h2>
        <input id="testTopic" class="text-input" value="प्रमाण र नीतिशास्त्र" aria-label="Test topic">
        <button id="manualGenerateTest" class="primary" type="button">${_t('Test बनाउनुहोस्', 'Generate test')}</button>
        <div id="testResult" class="ai-answer light"></div>
      </div>
      <div class="panel">
        <h2>${_t('Grade my answer', 'Grade my answer')}</h2>
        <textarea id="gradeQuestion" rows="2" placeholder="${_t('Question', 'Question')}"></textarea>
        <textarea id="gradeAnswer" rows="5" placeholder="${_t('आफ्नो उत्तर लेख्नुहोस्', 'Write your answer')}"></textarea>
        <button id="gradeBtn" class="primary" type="button">${_t('Grade', 'Grade')}</button>
        <div id="gradeResult" class="ai-answer light"></div>
      </div>
    </div>
  ''';
}

String _renderProfile() {
  if (!_hasCampusSession()) return _renderCampusSignIn();
  final profile = _profile();
  final employee = _firstMap(profile['EmployeeDetail']);
  final basic = _firstMap(_report()['BasicDetail']);
  final designation = employee['DesignationName'] ?? basic['DesignationName'];
  final department = employee['DepartmentName'] ?? basic['DepartmentName'];
  final office = employee['OfficeName'] ?? basic['ReportTitle'];
  final family = _asList(profile['EmployeeFamilyDetail']);
  final education = _asList(profile['EmployeeEducationDetail']);

  return '''
    <div class="panel">
      <h2>${_h(employee['Name'] ?? 'Employee Profile')}</h2>
      <div class="key-values">
        ${_kv(_t('Employee No', 'Employee No'), employee['EmployeeNo'])}
        ${_kv(_t('Designation', 'Designation'), designation)}
        ${_kv(_t('Department', 'Department'), department)}
        ${_kv(_t('Level', 'Level'), employee['LevelName'])}
        ${_kv(_t('Office', 'Office'), office)}
        ${_kv(_t('Service Date', 'Service Date'), _dateOnly(employee['ServiceDate']))}
      </div>
    </div>
    <div class="grid two">
      <div class="panel">
        <h2>${_t('Family detail', 'Family detail')}</h2>
        ${_genericTable(family, ['Name', 'RelationName', 'ContactNo', 'Occupation'])}
      </div>
      <div class="panel">
        <h2>${_t('Education detail', 'Education detail')}</h2>
        ${_genericTable(education, ['DegreeName', 'Institution', 'PassedYear', 'Division'])}
      </div>
    </div>
  ''';
}

String _renderSettings() {
  final settings = _asMap(_learningState['settings']);
  final language = '${settings['language'] ?? 'both'}';
  final attempts = _asList(_learningState['quizAttempts']);
  final bookmarks = _stateList('bookmarks');
  final signedIn = _firebaseUser.isNotEmpty;
  final accountName =
      _firebaseUser['displayName'] ?? _firebaseUser['email'] ?? 'Not signed in';
  final campusEndpoint = _asMap(_endpoints['campus']);
  final learningEndpoint = _asMap(_endpoints['learning']);
  final campusBase = _campusApiBase();
  final learningBase = _learningApiBase();
  return '''
    <div class="panel account-panel">
      <div class="section-head">
        <div>
          <h2>iCampus Learning Account</h2>
          <p class="muted">${_h(_syncMode == 'firebase' ? 'Google Sign-in saves CourseWork, Learning, Loksewa, notes, bookmarks, tests, and settings only.' : 'Learning state stays on this device until you sign in.')}</p>
        </div>
        ${signedIn ? '<button id="signOutBtn" class="secondary" type="button">Sign out</button>' : '<button id="googleSignInBtn" class="primary" type="button">Sign in for Learning</button>'}
      </div>
      <div class="key-values">
        ${_kv('User', accountName)}
        ${_kv('Learning backend', _syncMode == 'firebase' ? 'Firebase Auth + Firestore' : 'Device-only mode')}
        ${_kv('Attendance backend', campusBase.isEmpty ? 'Firebase-hosted Campus gateway' : campusBase)}
        ${_kv('Attendance auth', _hasCampusSession() ? 'Campus HRM session active' : 'Campus HRM sign-in required')}
      </div>
    </div>
    <div class="panel">
      <div class="section-head">
        <div>
          <h2>Campus HRM</h2>
          <p class="muted">${_hasCampusSession() ? 'Attendance session is active on this device only.' : 'Use a separate Campus HRM sign-in to load attendance.'}</p>
        </div>
        ${_hasCampusSession() ? '<button id="campusSignOutBtn" class="secondary" type="button">Disconnect Campus</button>' : '<button class="primary nav-jump" data-go="attendance" type="button">Connect Campus</button>'}
      </div>
    </div>
    <div class="panel">
      <h2>${_t('Language / Internationalization', 'Language / Internationalization')}</h2>
      <div class="segmented">
        ${_languageButton('ne', 'नेपाली', language)}
        ${_languageButton('en', 'English', language)}
        ${_languageButton('both', 'नेपाली + English', language)}
      </div>
    </div>
    <div class="grid three">
      ${_metric(_t('Completed lessons', 'Completed lessons'), _stateList('completedLessons').length, 'present')}
      ${_metric(_t('Bookmarks', 'Bookmarks'), bookmarks.length, '')}
      ${_metric(_t('Quiz attempts', 'Quiz attempts'), attempts.length, '')}
    </div>
    <div class="grid two">
      <div class="panel">
        <h2>${_t('Campus endpoint', 'Campus endpoint')}</h2>
        <p class="muted">${_h(_campusSyncStatus)}</p>
        <div class="key-values">
          ${_kv('Domain', campusEndpoint['domain'] ?? 'Campus HRM attendance')}
          ${_kv('API base', campusEndpoint['apiBase'] ?? (campusBase.isEmpty ? 'Same origin' : campusBase))}
          ${_kv('Primary data', campusEndpoint['primaryData'] ?? 'Attendance/Profile')}
          ${_kv('Google required', 'No')}
        </div>
      </div>
      <div class="panel">
        <h2>${_t('Learning endpoint', 'Learning endpoint')}</h2>
        <p class="muted">${_h(_learningSyncStatus)}</p>
        <div class="key-values">
          ${_kv('Domain', learningEndpoint['domain'] ?? 'CourseWork/Learning/Loksewa')}
          ${_kv('AI/API base', learningEndpoint['apiBase'] ?? (learningBase.isEmpty ? 'Same origin' : learningBase))}
          ${_kv('Primary data', learningEndpoint['primaryData'] ?? 'Syllabus, lessons, tests, notes')}
          ${_kv('Private sync', learningEndpoint['firebasePath'] ?? 'users/{uid}/state/learning')}
        </div>
      </div>
    </div>
    <div class="panel">
      <h2>${_t('Learning data', 'Learning data')}</h2>
      <button id="downloadLearning" class="secondary" type="button">${_t('Export learning JSON', 'Export learning JSON')}</button>
      <pre>${_h(const JsonEncoder.withIndent('  ').convert(_learningState))}</pre>
    </div>
  ''';
}

String _languageButton(String value, String label, String current) {
  final active = value == current ? 'active' : '';
  return '<button class="secondary lang-btn $active" data-lang="$value" type="button">${_h(label)}</button>';
}

String _quickNavCard(String tab, String title, String detail) {
  return '''
    <button class="quick-card nav-jump" data-go="$tab" type="button">
      <strong>${_h(title)}</strong>
      <span>${_h(detail)}</span>
    </button>
  ''';
}

String _syllabusCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <a class="study-card link-card" href="${_attr(item['url'])}" target="_blank" rel="noopener">
      <span>${_h(item['status'] ?? item['source'])}</span>
      <strong>${_t(item['titleNe'], item['titleEn'])}</strong>
      <p>${_t(item['summaryNe'], item['summaryEn'])}</p>
    </a>
  ''';
}

String _noticeCard(dynamic value) {
  final item = _asMap(value);
  final label = item['label'] ?? item['source'] ?? item['date'] ?? 'Source';
  final title = item['title'] ?? item['titleNe'] ?? item['label'] ?? '';
  final note = item['relevance'] ?? item['note'] ?? item['url'] ?? '';
  return '''
    <a class="notice-link" href="${_attr(item['url'])}" target="_blank" rel="noopener">
      <small>${_h(label)}</small>
      <strong>${_h(title)}</strong>
      <span>${_h(note)}</span>
    </a>
  ''';
}

String _glossaryCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <div class="glossary-card">
      <strong>${_h(item['ne'])}</strong>
      <span>${_h(item['en'])}</span>
      <small>${_h(item['hint'])}</small>
    </div>
  ''';
}

String _sourceCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <a class="source-card" href="${_attr(item['url'])}" target="_blank" rel="noopener">
      <strong>${_h(item['label'] ?? item['title'] ?? '')}</strong>
      <span>${_h(item['note'] ?? item['url'] ?? '')}</span>
    </a>
  ''';
}

String _lessonCard(
  Map<String, dynamic> item,
  bool completed,
  bool bookmarked,
  dynamic note,
) {
  final id = '${item['id']}';
  final noteText = '${note ?? ''}';
  return '''
    <article class="lesson-card ${completed ? 'done' : ''}">
      <div class="lesson-top">
        <span>${_h(item['level'])} / ${_h(item['duration'])}</span>
        <button class="icon-btn bookmark-btn ${bookmarked ? 'active' : ''}" data-bookmark="$id" type="button" title="Bookmark">★</button>
      </div>
      <h3>${_t(item['titleNe'], item['titleEn'])}</h3>
      <p>${_t(item['summaryNe'], item['summaryEn'])}</p>
      <div class="chips">
        ${_asList(item['keyTerms']).map((term) => '<span>${_h(term)}</span>').join()}
      </div>
      <ul class="objective-list">
        ${_asList(item['objectives']).map((objective) => '<li>${_h(objective)}</li>').join()}
      </ul>
      <textarea id="note-$id" rows="3" placeholder="${_t('नोट लेख्नुहोस्', 'Write notes')}">${_h(noteText)}</textarea>
      <div class="lesson-actions">
        <button class="secondary complete-btn" data-lesson="$id" type="button">${completed ? _t('पूरा हटाउनुहोस्', 'Mark incomplete') : _t('पूरा भयो', 'Mark complete')}</button>
        <button class="secondary note-save" data-note="$id" type="button">${_t('नोट save', 'Save note')}</button>
        <button class="primary generate-test" data-topic="${_attr(item['titleNe'])}" type="button">${_t('Test', 'Test')}</button>
      </div>
    </article>
  ''';
}

String _questionCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <article class="study-card">
      <span>${_h(item['type'])} / ${_h(item['topic'])}</span>
      <strong>${_t(item['questionNe'], item['questionEn'])}</strong>
      <button class="secondary generate-test" data-topic="${_attr(item['topic'])}" type="button">${_t('Practice', 'Practice')}</button>
    </article>
  ''';
}

String _mockCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <article class="study-card">
      <span>${_h(item['minutes'])} min</span>
      <strong>${_t(item['titleNe'], item['titleEn'])}</strong>
      <p>${_asList(item['topics']).map(_h).join(' / ')}</p>
      <button class="primary generate-test" data-topic="${_attr(item['titleNe'] ?? item['titleEn'])}" type="button">${_t('Start mock', 'Start mock')}</button>
    </article>
  ''';
}

String _resourceCard(dynamic value, bool bookmarked) {
  final item = _asMap(value);
  final id = '${item['id']}';
  return '''
    <div class="resource-card">
      <span>${_h(item['kind'])}</span>
      <a href="${_attr(item['url'])}" target="_blank" rel="noopener">${_h(item['title'])}</a>
      <p>${_h(item['note'])}</p>
      <button class="secondary bookmark-btn ${bookmarked ? 'active' : ''}" data-bookmark="$id" type="button">${bookmarked ? _t('Saved', 'Saved') : _t('Save', 'Save')}</button>
    </div>
  ''';
}

String _youtubeCard(dynamic value) {
  final item = _asMap(value);
  return '''
    <a class="resource-card link-card" href="${_attr(item['url'])}" target="_blank" rel="noopener">
      <span>YouTube / ${_h(item['language'])}</span>
      <strong>${_h(item['title'])}</strong>
      <p>${_h(item['topic'])}</p>
    </a>
  ''';
}

String _loksewaTrack(dynamic value) {
  final item = _asMap(value);
  return '''
    <article class="track-card">
      <span>Loksewa track</span>
      <strong>${_t(item['titleNe'], item['titleEn'])}</strong>
      <p>${_asList(item['tasks']).map(_h).join(' / ')}</p>
      <button class="secondary generate-test" data-topic="${_attr(item['titleNe'])}" type="button">${_t('Mock', 'Mock')}</button>
    </article>
  ''';
}

void _attachPageActions() {
  (querySelector('#campusSignInForm') as FormElement?)?.onSubmit.listen((
    event,
  ) {
    event.preventDefault();
    _signInToCampus();
  });

  querySelector('#campusSignOutBtn')?.onClick.listen((_) async {
    _clearCampusSession();
    await _loadData();
  });

  querySelector('#googleSignInBtn')?.onClick.listen((_) async {
    _setStatus('Opening Google Sign-in for Learning sync...', true);
    try {
      await _firebaseJson('signIn');
      await _loadData();
    } catch (error) {
      _setStatus('Google Sign-in failed: $error', true);
    }
  });

  querySelector('#signOutBtn')?.onClick.listen((_) async {
    _setStatus('Signing out...', true);
    try {
      await _firebaseJson('signOut');
      await _loadData();
    } catch (error) {
      _setStatus('Sign out failed: $error', true);
    }
  });

  querySelectorAll('.nav-jump').forEach((element) {
    element.onClick.listen((_) {
      _activeTab = element.getAttribute('data-go') ?? 'dashboard';
      window.location.hash = _activeTab;
      _render();
    });
  });

  querySelector(
    '#downloadJson',
  )?.onClick.listen((_) => _downloadJson(_data, 'icampus-attendance'));
  querySelector(
    '#downloadLearning',
  )?.onClick.listen((_) => _downloadJson(_learningState, 'learning-state'));

  querySelectorAll('.complete-btn').forEach((element) {
    element.onClick.listen((_) {
      _toggleStateListValue(
        'completedLessons',
        element.getAttribute('data-lesson') ?? '',
      );
    });
  });
  querySelectorAll('.bookmark-btn').forEach((element) {
    element.onClick.listen((_) {
      _toggleStateListValue(
        'bookmarks',
        element.getAttribute('data-bookmark') ?? '',
      );
    });
  });
  querySelectorAll('.note-save').forEach((element) {
    element.onClick.listen((_) {
      final id = element.getAttribute('data-note') ?? '';
      final textarea = querySelector('#note-$id') as TextAreaElement?;
      final notes = _asMap(_learningState['notes']);
      notes[id] = textarea?.value ?? '';
      _learningState['notes'] = notes;
      _saveLearningState(renderAfter: false);
      element.text = _t('Saved', 'Saved');
    });
  });

  querySelectorAll('.prompt-chip').forEach((element) {
    element.onClick.listen((_) {
      final question = querySelector('#aiQuestion') as TextAreaElement?;
      question?.value = element.getAttribute('data-prompt') ?? '';
      question?.focus();
    });
  });
  querySelector('#aiAskBtn')?.onClick.listen((_) => _askAi());
  querySelectorAll('.translate-btn').forEach((element) {
    element.onClick.listen(
      (_) => _translate(element.getAttribute('data-target') ?? 'ne'),
    );
  });
  querySelectorAll('.generate-test').forEach((element) {
    element.onClick.listen((_) {
      final topic =
          element.getAttribute('data-topic') ??
          (querySelector('#testTopic') as InputElement?)?.value ??
          'दर्शनशास्त्र';
      _generateTest(topic);
    });
  });
  querySelector('#manualGenerateTest')?.onClick.listen((_) {
    final topic =
        (querySelector('#testTopic') as InputElement?)?.value ?? 'दर्शनशास्त्र';
    _generateTest(topic);
  });
  querySelector('#gradeBtn')?.onClick.listen((_) => _gradeAnswer());

  querySelectorAll('.lang-btn').forEach((element) {
    element.onClick.listen((_) {
      final settings = _asMap(_learningState['settings']);
      settings['language'] = element.getAttribute('data-lang') ?? 'both';
      _learningState['settings'] = settings;
      _saveLearningState();
    });
  });
}

Future<void> _signInToCampus() async {
  final username =
      (querySelector('#campusUsername') as InputElement?)?.value?.trim() ?? '';
  final password =
      (querySelector('#campusPassword') as InputElement?)?.value ?? '';
  if (username.isEmpty || password.isEmpty) {
    _setStatus('Enter your Campus HRM username and password.', true);
    return;
  }
  _setStatus('Connecting securely to Campus HRM...', true);
  try {
    final request = await HttpRequest.request(
      _campusSessionUrl(),
      method: 'POST',
      sendData: jsonEncode({'username': username, 'password': password}),
      requestHeaders: {'Content-Type': 'application/json'},
    );
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    final session = '${response['session'] ?? ''}'.trim();
    if (response['ok'] != true || session.isEmpty) {
      throw StateError('${response['error'] ?? 'Campus HRM sign-in failed.'}');
    }
    _campusSession = session;
    window.sessionStorage['icampusCampusSession'] = session;
    (querySelector('#campusPassword') as InputElement?)?.value = '';
    await _loadData();
  } catch (error) {
    _setStatus('Campus HRM sign-in failed: $error', true);
  }
}

Future<void> _askAi() async {
  final question = querySelector('#aiQuestion') as TextAreaElement?;
  final answer = querySelector('#aiAnswer');
  final text = (question?.value ?? '').trim();
  if (text.isEmpty) {
    answer?.text = _t('प्रश्न लेख्नुहोस्।', 'Write a question first.');
    return;
  }
  answer?.setInnerHtml(
    '<span class="loading-dot"></span> Thinking...',
    treeSanitizer: NodeTreeSanitizer.trusted,
  );
  try {
    final headers = await _learningHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/ask'),
      method: 'POST',
      sendData: jsonEncode({'question': text, 'mode': _activeTab}),
      requestHeaders: headers,
    );
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    answer?.setInnerHtml(
      _markdownLite(
        '${response['answer'] ?? response['error'] ?? 'No answer.'}',
      ),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    answer?.text = 'AI request failed: $error';
  }
}

Future<void> _translate(String target) async {
  final input = querySelector('#translateText') as TextAreaElement?;
  final output = querySelector('#translateResult');
  output?.text = 'Translating...';
  try {
    final headers = await _learningHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/translate'),
      method: 'POST',
      sendData: jsonEncode({'text': input?.value ?? '', 'target': target}),
      requestHeaders: headers,
    );
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    output?.setInnerHtml(
      _markdownLite('${response['translation'] ?? ''}'),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    output?.text = 'Translate failed: $error';
  }
}

Future<void> _generateTest(String topic) async {
  final output = querySelector('#testResult');
  output?.text = 'Generating test...';
  try {
    final headers = await _learningHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/generate-test'),
      method: 'POST',
      sendData: jsonEncode({'topic': topic, 'level': 'TU BA / Loksewa'}),
      requestHeaders: headers,
    );
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    final test = _asMap(response['test']);
    output?.setInnerHtml(
      _testHtml(test),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
    final attempts = _asList(_learningState['quizAttempts']);
    attempts.add({
      'topic': topic,
      'createdAt': DateTime.now().toIso8601String(),
    });
    _learningState['quizAttempts'] = attempts;
    await _saveLearningState(renderAfter: false);
  } catch (error) {
    output?.text = 'Test generation failed: $error';
  }
}

Future<void> _gradeAnswer() async {
  final question =
      (querySelector('#gradeQuestion') as TextAreaElement?)?.value ?? '';
  final answer =
      (querySelector('#gradeAnswer') as TextAreaElement?)?.value ?? '';
  final output = querySelector('#gradeResult');
  output?.text = 'Grading...';
  try {
    final headers = await _learningHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/grade-answer'),
      method: 'POST',
      sendData: jsonEncode({'question': question, 'answer': answer}),
      requestHeaders: headers,
    );
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    output?.setInnerHtml(
      _gradeHtml(response),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    output?.text = 'Grade failed: $error';
  }
}

String _testHtml(Map<String, dynamic> test) {
  final questions = _asList(test['questions']);
  return '''
    <h3>${_h(test['title'] ?? 'Practice Test')}</h3>
    <p>${_h(test['instructions'] ?? '')}</p>
    ${questions.asMap().entries.map((entry) {
    final item = _asMap(entry.value);
    final options = _asList(item['options']);
    return '''
        <div class="test-question">
          <strong>${entry.key + 1}. ${_h(item['question'])}</strong>
          ${options.isEmpty ? '' : '<ul>${options.map((option) => '<li>${_h(option)}</li>').join()}</ul>'}
          ${item['answer'] == null ? '' : '<p><b>Answer:</b> ${_h(item['answer'])}</p>'}
          ${item['explanation'] == null ? '' : '<p>${_h(item['explanation'])}</p>'}
        </div>
      ''';
  }).join()}
  ''';
}

String _gradeHtml(Map<String, dynamic> result) {
  return '''
    <h3>Score: ${_h(result['score'] ?? '-')}</h3>
    <p><strong>${_h(result['band'] ?? '')}</strong></p>
    <p>${_h(result['feedback'] ?? '')}</p>
    <ul>${_asList(result['improvements']).map((item) => '<li>${_h(item)}</li>').join()}</ul>
    <p>${_h(result['modelAnswer'] ?? '')}</p>
  ''';
}

Future<void> _saveLastOpened() async {
  _learningState['lastOpened'] = _activeTab;
  await _saveLearningState(renderAfter: false);
}

Future<void> _toggleStateListValue(String key, String value) async {
  if (value.isEmpty) return;
  final list = _stateList(key);
  if (list.contains(value)) {
    list.remove(value);
  } else {
    list.add(value);
  }
  _learningState[key] = list;
  await _saveLearningState();
}

Future<void> _saveLearningState({bool renderAfter = true}) async {
  if (_syncMode == 'firebase' &&
      _firebaseUser.isNotEmpty &&
      _hasFirebaseBridge()) {
    try {
      final response = await _firebaseJson('saveUserState', [
        jsonEncode(_learningState),
      ]);
      _learningState = _asMap(response['state']);
      if (renderAfter) _render();
      return;
    } catch (error) {
      _setStatus('Firestore save failed, kept locally: $error', true);
    }
  }

  if (renderAfter) _render();
}

void _downloadJson(Map<String, dynamic> value, String prefix) {
  final pretty = const JsonEncoder.withIndent('  ').convert(value);
  final blob = Blob([pretty], 'application/json');
  final url = Url.createObjectUrlFromBlob(blob);
  final stamp = DateTime.now().toIso8601String().replaceAll(
    RegExp(r'[:.]'),
    '-',
  );
  final anchor = AnchorElement(href: url)
    ..download = '$prefix-$stamp.json'
    ..style.display = 'none';
  document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(seconds: 1), () => Url.revokeObjectUrl(url));
}

String _calendarGrid(List<dynamic> rows) {
  if (rows.isEmpty) return '<div class="empty">No calendar data.</div>';
  final first = DateTime.tryParse('${_asMap(rows.first)['Date'] ?? ''}');
  final leading = first == null ? 0 : first.weekday % 7;
  final cells = StringBuffer();
  for (final day in ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']) {
    cells.write('<div class="cal-head">$day</div>');
  }
  for (var i = 0; i < leading; i++) {
    cells.write('<div class="cal-cell empty"></div>');
  }
  for (final item in rows) {
    final row = _asMap(item);
    final date = _dateOnly(row['Date']);
    final day = date.length >= 10 ? date.substring(8, 10) : date;
    final klass = _statusClass(row);
    cells.write('''
      <div class="cal-cell $klass">
        <div class="cal-day">${_h(day)}</div>
        <div class="cal-status">${_statusTag(row)}</div>
      </div>
    ''');
  }
  final totalCells = leading + rows.length;
  final trailing = (7 - (totalCells % 7)) % 7;
  for (var i = 0; i < trailing; i++) {
    cells.write('<div class="cal-cell empty"></div>');
  }
  return '<div class="calendar-grid">${cells.toString()}</div>';
}

String _attendanceTable(List<dynamic> rows) {
  return _table(rows, [
    _Column(_t('मिति', 'Date'), (row) => _dateOnly(row['Date'])),
    _Column(_t('दिन', 'Day'), (row) => _weekday(row['WeekDay'])),
    _Column(_t('Shift', 'Shift'), (row) => row['ShiftTime']),
    _Column(_t('In', 'In'), (row) => row['CheckIn']),
    _Column(_t('Out', 'Out'), (row) => row['CheckOut']),
    _Column(_t('Worked', 'Worked'), (row) => row['WorkedHour']),
    _Column(
      _t('Remarks', 'Remarks'),
      (row) => row['CheckInRemarks'] ?? row['InRemarks'],
    ),
    _Column(_t('Status', 'Status'), (row) => _statusTag(row), raw: true),
  ], rowClass: _statusClass);
}

String _genericTable(List<dynamic> rows, List<String> preferredColumns) {
  if (rows.isEmpty) return '<div class="empty">No data</div>';
  final discovered = <String>{};
  for (final row in rows.take(8)) {
    discovered.addAll(_asMap(row).keys);
  }
  final preferred = preferredColumns.where(discovered.contains).toList();
  final columns = preferred.isNotEmpty
      ? preferred
      : discovered.take(6).toList();
  if (columns.isEmpty) return '<div class="empty">No data</div>';
  return _table(
    rows,
    columns
        .map((key) => _Column(_labelFor(key), (row) => _dateOrValue(row[key])))
        .toList(),
  );
}

String _table(
  List<dynamic> rows,
  List<_Column> columns, {
  String Function(Map<String, dynamic>)? rowClass,
}) {
  if (rows.isEmpty) return '<div class="empty">No data</div>';
  final head = columns.map((column) => '<th>${_h(column.label)}</th>').join();
  final body = rows.map((item) {
    final row = _asMap(item);
    final klass = rowClass == null ? '' : rowClass(row);
    final cells = columns.map((column) {
      final value = column.valueOf(row);
      return '<td>${column.raw ? value : _h(value)}</td>';
    }).join();
    return '<tr class="$klass">$cells</tr>';
  }).join();
  return '<div class="table-wrap"><table><thead><tr>$head</tr></thead><tbody>$body</tbody></table></div>';
}

String _metric(String label, dynamic value, String klass) {
  return '''
    <div class="metric $klass">
      <span>${_h(label)}</span>
      <strong>${_h(_number(value))}</strong>
    </div>
  ''';
}

String _legend(String label, dynamic value, String color) {
  return '''
    <div class="legend-row">
      <span class="swatch" style="background:$color"></span>
      <span>${_h(label)}: <strong>${_h(_number(value))}</strong></span>
    </div>
  ''';
}

String _trendBar(String label, dynamic value, dynamic total, String klass) {
  final totalNum = _toNum(total);
  final valueNum = _toNum(value);
  final pct = totalNum <= 0
      ? 0
      : (valueNum / totalNum * 100).clamp(0, 100).round();
  return '''
    <div class="trend-row $klass">
      <div><strong>${_h(label)}</strong><span>${_h(_number(value))}</span></div>
      <div class="bar"><span style="width:$pct%"></span></div>
    </div>
  ''';
}

String _donutStyle(Map<String, dynamic> summary) {
  final parts = [
    ['Present', _toNum(summary['Present']), '#2ca66f'],
    ['Absent', _toNum(summary['Absent']), '#e84b5f'],
    ['WeekOff', _toNum(summary['WeekOff']), '#179bd7'],
    ['Leave', _toNum(summary['Leave']), '#7c5cc4'],
    ['Visit', _toNum(summary['Visit']), '#c88713'],
    ['Field', _toNum(summary['Field']), '#4b5563'],
  ];
  final total = parts.fold<num>(0, (sum, item) => sum + (item[1] as num));
  if (total <= 0) return 'background:#e5e7eb';
  var start = 0.0;
  final segments = <String>[];
  for (final item in parts) {
    final value = item[1] as num;
    if (value <= 0) continue;
    final end = start + (value / total * 100);
    segments.add(
      '${item[2]} ${start.toStringAsFixed(2)}% ${end.toStringAsFixed(2)}%',
    );
    start = end;
  }
  return 'background:conic-gradient(${segments.join(',')})';
}

String _kv(String label, dynamic value) {
  return '''
    <div class="kv">
      <span>${_h(label)}</span>
      <strong>${_h(_dateOrValue(value))}</strong>
    </div>
  ''';
}

String _statusTag(Map<String, dynamic> row) {
  final klass = _statusClass(row);
  final label = _statusLabel(row['Status']);
  return '<span class="tag $klass">${_h(label)}</span>';
}

String _statusClass(Map<String, dynamic> row) {
  final status = '${row['Status'] ?? ''}';
  final code = status.contains('_') ? status.split('_').first : status;
  switch (code) {
    case '7':
      return 'present';
    case '8':
      return 'leave';
    case '9':
      return 'visit';
    case '10':
    case '11':
      return 'weekend';
    case '12':
      return 'absent';
    case '13':
      return 'field';
    default:
      return '';
  }
}

String _statusLabel(dynamic status) {
  final text = '${status ?? ''}';
  if (text.contains('_')) return text.substring(text.indexOf('_') + 1);
  return text.isEmpty ? '-' : text;
}

String _weekday(dynamic value) {
  const days = {
    1: 'Sunday',
    2: 'Monday',
    3: 'Tuesday',
    4: 'Wednesday',
    5: 'Thursday',
    6: 'Friday',
    7: 'Saturday',
  };
  final number = value is num ? value.toInt() : int.tryParse('$value');
  return days[number] ?? '${value ?? ''}';
}

String _markdownLite(String text) {
  final lines = text.trim().split('\n');
  return lines.map((line) {
    final trimmed = line.trim();
    if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
      return '<p class="ai-bullet">${_h(trimmed.substring(2))}</p>';
    }
    if (RegExp(r'^\d+[\.)]\s+').hasMatch(trimmed)) {
      return '<p class="ai-bullet">${_h(trimmed.replaceFirst(RegExp(r'^\d+[\.)]\s+'), ''))}</p>';
    }
    return trimmed.isEmpty ? '<br>' : '<p>${_h(trimmed)}</p>';
  }).join();
}

String _dateOrValue(dynamic value) {
  if (value == null) return '';
  return _dateOnly(value);
}

String _dateOnly(dynamic value) {
  if (value == null) return '';
  final text = '$value';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(text)) {
    return text.substring(0, 10);
  }
  return text;
}

String _labelFor(String key) {
  const labels = {
    'Leavetype': 'Leave Type',
    'LeaveTaken': 'Taken',
    'DS': 'Remaining',
    'VisitType': 'Visit Type',
    'AnnouncementDate': 'Date',
    'RemainingDays': 'Days Left',
    'FromMiti': 'From',
    'ToMiti': 'To',
    'DisplayDocNo': 'Document No.',
    'LeaveTypeName': 'Leave Type',
    'VisitTypeName': 'Visit Type',
    'FieldVisitTypeName': 'Field Type',
    'DateFrom': 'From',
    'DateTo': 'To',
    'TotalDays': 'Days',
    'RecommendStatus': 'Recommended',
    'ApproveStatus': 'Approved',
    'ServiceDate': 'Service Date',
  };
  return labels[key] ?? key;
}

String _number(dynamic value) {
  if (value == null) return '0';
  if (value is num && value == value.roundToDouble()) return '${value.round()}';
  return '$value';
}

num _toNum(dynamic value) {
  if (value is num) return value;
  return num.tryParse('${value ?? 0}') ?? 0;
}

String _t(dynamic ne, dynamic en) {
  final language = _language();
  final neText = '${ne ?? en ?? ''}';
  final enText = '${en ?? ne ?? ''}';
  if (language == 'ne') return neText;
  if (language == 'en') return enText;
  return neText == enText ? neText : '$neText / $enText';
}

String _language() =>
    '${_asMap(_learningState['settings'])['language'] ?? 'both'}';

String _headline(dynamic ne, dynamic en) =>
    _language() == 'en' ? '${en ?? ne ?? ''}' : '${ne ?? en ?? ''}';

Map<String, dynamic> _dashboard() => _asMap(_data['dashboard']);
Map<String, dynamic> _profile() => _asMap(_data['profile']);

Map<String, dynamic> _employee() {
  final dashEmployee = _firstMap(_dashboard()['EmployeeDetail']);
  if (dashEmployee.isNotEmpty) return dashEmployee;
  return _firstMap(_profile()['EmployeeDetail']);
}

Map<String, dynamic> _report() {
  final wrapper = _firstMap(_data['attendanceReport']);
  return _firstMap(wrapper['employeeAttendanceReport']);
}

Map<String, dynamic> _attendanceSummary() {
  return _firstMap(_report()['AttendanceDetail']);
}

List<dynamic> _attendanceRows() => _asList(_report()['AttendanceSummary']);

Map<String, dynamic> _todayOrLatestRow() {
  final rows = _attendanceRows();
  if (rows.isEmpty) return <String, dynamic>{};
  final today = DateTime.now().toIso8601String().substring(0, 10);
  for (final item in rows) {
    final row = _asMap(item);
    if (_dateOnly(row['Date']) == today) return row;
  }
  return _asMap(rows.last);
}

Map<String, dynamic> _learningCatalog() => _asMap(_coursework['learning']);
List<dynamic> _lessons() => _asList(_learningCatalog()['lessons']);

List<String> _stateList(String key) {
  return _asList(_learningState[key]).map((value) => '$value').toList();
}

Map<String, dynamic> _firstMap(dynamic value) {
  final list = _asList(value);
  if (list.isEmpty) return <String, dynamic>{};
  return _asMap(list.first);
}

List<dynamic> _asList(dynamic value) {
  if (value == null) return <dynamic>[];
  if (value is List) return value;
  return <dynamic>[value];
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, value) => MapEntry('$key', value));
  return <String, dynamic>{};
}

void _setContent(String html) {
  querySelector(
    '#content',
  )?.setInnerHtml(html, treeSanitizer: NodeTreeSanitizer.trusted);
}

void _setStatus(String text, bool visible) {
  final status = querySelector('#status');
  if (status == null) return;
  status.text = text;
  status.classes.toggle('show', visible);
}

String _h(dynamic value) => _htmlEscape.convert('${value ?? ''}');

String _attr(dynamic value) => _h(value).replaceAll('\n', ' ');

class _Column {
  const _Column(this.label, this.valueOf, {this.raw = false});

  final String label;
  final dynamic Function(Map<String, dynamic>) valueOf;
  final bool raw;
}
