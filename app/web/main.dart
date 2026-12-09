import 'dart:async';
import 'dart:convert';
import 'dart:html';
import 'dart:js' as js;
import 'dart:js_util' as js_util;

part 'workspace.dart';
part 'official.dart';

final _htmlEscape = HtmlEscape();

Map<String, dynamic> _data = {};
Map<String, dynamic> _coursework = {};
Map<String, dynamic> _learningState = {};
Map<String, dynamic> _loksewa = {};
Map<String, dynamic> _endpoints = {};
Map<String, dynamic> _officialNotices = {};
Map<String, dynamic> _firebaseUser = {};
String _activeTab = 'dashboard';
String _officialNoticeSearch = '';
String _officialNoticeSource = 'all';
String _campusSyncStatus = 'Campus attendance endpoint pending';
String _learningSyncStatus = 'Learning endpoint pending';
String _campusSession = '';
bool _campusGatewayReady = false;
bool _authLoading = true;
bool _campusLoading = false;
int _campusRevision = 0;
Future<void> _learningWrite = Future.value();
final Map<String, Completer<String>> _nativeCampusRequests = {};

void main() {
  _registerNativeCampusCallback();
  if (!_hasNativeCampusBridge()) {
    _campusSession = window.sessionStorage['icampusCampusSession'] ?? '';
  }
  _learningState = {
    ..._defaultLearningState(),
    ..._localObject(_learningCacheKey),
  };
  final hashTab = window.location.hash.replaceFirst('#', '');
  if (hashTab.isNotEmpty) _activeTab = _normalizeTab(hashTab);

  querySelectorAll('[data-tab]').forEach((element) {
    element.onClick.listen((event) {
      event.preventDefault();
      _navigate(element.getAttribute('data-tab') ?? 'dashboard');
    });
  });

  for (final id in [
    '#yearSelect',
    '#monthSelect',
    '#officeSelect',
    '#employeeSelect',
  ]) {
    querySelector(id)?.onChange.listen((_) => _refreshCampus());
  }
  querySelector('#refreshBtn')?.onClick.listen((_) => _refreshCampus());
  window.onHashChange.listen((_) {
    final tab = _normalizeTab(window.location.hash.replaceFirst('#', ''));
    if (tab != _activeTab) {
      _activeTab = tab;
      _render();
    }
  });

  _startApp();
}

void _navigate(String tab) {
  final next = _normalizeTab(tab);
  final changed = next != _activeTab;
  _activeTab = next;
  if (window.location.hash != '#$next') window.location.hash = next;
  _render();
  if (changed) window.scrollTo(0, 0);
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
    case 'dashboard':
    case 'classes':
    case 'planner':
    case 'resources':
    case 'attendance':
    case 'campus':
    case 'official':
    case 'coursework':
    case 'learning':
    case 'loksewa':
    case 'ai':
    case 'profile':
    case 'settings':
      return tab;
    default:
      return 'dashboard';
  }
}

Future<void> _startApp() async {
  _render();
  await Future.wait([
    _restoreLearningAccount(),
    _loadCatalog(),
    _restoreCampus(),
  ]);
}

Future<void> _loadCatalog() async {
  try {
    final results = await Future.wait([
      _loadStaticJson('/data/coursework.json?v=20261209-erp-split'),
      _loadStaticJson('/data/loksewa.json?v=20261209-erp-split'),
      _loadStaticJson('/data/endpoints.json?v=20261209-erp-split'),
      _loadStaticJson('/data/official_notices.json?v=20261209-erp-split'),
    ]);
    _coursework = results[0];
    _loksewa = results[1];
    _endpoints = results[2];
    _officialNotices = results[3];
    _render();
    unawaited(_checkLearningService());
  } catch (_) {
    _setStatus(
      'Some study materials could not be loaded. Refresh to retry.',
      true,
    );
  }
}

Future<void> _restoreCampus() async {
  if (_hasNativeCampusBridge()) {
    try {
      final state = _asMap(jsonDecode(await _nativeCampusRequest('status')));
      if (state['signedIn'] == true) _campusSession = 'native-phone';
    } catch (_) {
      _campusSyncStatus = 'Could not restore your campus session.';
    }
  }
  await _refreshCampus();
}

String get _learningCacheKey =>
    'icampus.learning.${_firebaseUser['uid'] ?? 'guest'}';

Map<String, dynamic> _localObject(String key) {
  try {
    return _asMap(jsonDecode(window.localStorage[key] ?? '{}'));
  } catch (_) {
    return {};
  }
}

bool _writeLocalObject(String key, Map<String, dynamic> value) {
  try {
    window.localStorage[key] = jsonEncode(value);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _restoreLearningAccount() async {
  Map<String, dynamic> user = {};
  try {
    final init = await _firebaseJson(
      'init',
    ).timeout(const Duration(seconds: 8));
    user = _asMap(init['user']);
  } catch (_) {}
  await _setLearningAccount(user);
}

Future<void> _setLearningAccount(Map<String, dynamic> user) async {
  if (_firebaseUser['uid'] != user['uid']) _clearWorkspace();
  _firebaseUser = user;
  final key = _learningCacheKey;
  final cached = _localObject(key);
  _learningState = {..._defaultLearningState(), ...cached};
  _authLoading = false;
  _learningSyncStatus = user.isEmpty
      ? 'Study progress is saved on this device.'
      : 'Opening your learning account…';
  _render();
  if (user.isEmpty) return;
  await Future.wait([
    _loadWorkspace().then((_) {
      if (key == _learningCacheKey &&
          const {
            'classes',
            'dashboard',
            'planner',
            'resources',
            'profile',
          }.contains(_activeTab))
        _render();
    }),
    _loadLearningState(key, cached),
  ]);
}

Future<void> _loadLearningState(String key, Map<String, dynamic> cached) async {
  try {
    if (_localObject('$key.pending').isNotEmpty) {
      await _saveLearningState(renderAfter: false);
      return;
    }
    final result = await _firebaseJson(
      'loadUserState',
    ).timeout(const Duration(seconds: 8));
    if (key != _learningCacheKey ||
        _localObject(key)['updatedAt'] != cached['updatedAt'])
      return;
    if (result['ok'] != true) throw StateError('Learning sync unavailable');
    final cloud = _asMap(result['state']);
    if (cloud.isNotEmpty && result['exists'] != false) {
      _learningState = {..._defaultLearningState(), ...cloud};
      _writeLocalObject(key, _learningState);
    }
    _learningSyncStatus = 'Learning progress is synced to your account.';
    if (const {
      'settings',
      'dashboard',
      'learning',
      'resources',
      'profile',
    }.contains(_activeTab))
      _render();
  } catch (_) {
    if (key == _learningCacheKey) {
      _learningSyncStatus =
          'Cloud sync is unavailable. Recent progress is available on this device.';
      _refreshDomainStatus();
    }
  }
}

Future<void> _checkLearningService() async {
  try {
    final raw = await HttpRequest.getString(
      _learningApiUrl('/health'),
    ).timeout(const Duration(seconds: 6));
    final status = _asMap(jsonDecode(raw));
    _coursework['aiService'] = status['ok'] == true;
  } catch (_) {
    _coursework['aiService'] = false;
  }
  querySelector('#aiServiceStatus')?.text = _aiServiceMessage();
}

Future<void> _refreshCampus() async {
  final revision = ++_campusRevision;
  _campusLoading = true;
  if (_activeTab == 'attendance') _setStatus('Loading staff attendance…', true);
  try {
    await _loadCampusDomainFromCampusEndpoint(revision);
  } finally {
    if (_campusRevision == revision) {
      _campusLoading = false;
      _populateControls();
      if (_activeTab == 'attendance' ||
          _activeTab == 'campus' ||
          _activeTab == 'profile') {
        _render();
      }
    }
  }
}

Future<void> _loadCampusDomainFromCampusEndpoint(int revision) async {
  if (!_hasCampusSession()) {
    _data = {};
    await _checkCampusGateway();
    return;
  }
  final base = _campusApiBase();
  try {
    final export = await _campusGet(_exportUrl());
    if (revision != _campusRevision) return;
    _data = _asMap(jsonDecode(export));
    _campusSyncStatus = _hasNativeCampusBridge()
        ? 'Live RRM Campus attendance loaded directly on this phone.'
        : base.isEmpty
        ? 'Campus attendance endpoint ready: same-origin HRM proxy'
        : 'Campus attendance endpoint ready: $base';
  } catch (error) {
    if (revision != _campusRevision) return;
    if ('$error'.contains('401')) _clearCampusSession();
    _data = {};
    final target = base.isEmpty ? 'same-origin campus gateway' : '$base/export';
    _campusSyncStatus =
        'Campus attendance is unavailable at $target. '
        'Sign in again with Campus HRM or try again shortly.';
  }
}

Future<void> _checkCampusGateway() async {
  if (_hasNativeCampusBridge()) {
    _campusGatewayReady = true;
    _campusSyncStatus =
        'Campus HRM is available through the Android connector.';
    return;
  }
  try {
    final text = await HttpRequest.getString(
      _campusApiUrl('/health'),
    ).timeout(const Duration(seconds: 8));
    final response = _asMap(jsonDecode(text));
    _campusGatewayReady = response['ok'] == true;
    _campusSyncStatus = _campusGatewayReady
        ? 'RRM Campus HRM gateway is ready.'
        : 'RRM Campus HRM gateway is not ready yet.';
  } catch (_) {
    _campusGatewayReady = false;
    _campusSyncStatus =
        'The web attendance service is unavailable. Try the Android app.';
  }
}

bool _hasNativeCampusBridge() =>
    js_util.hasProperty(js_util.globalThis, 'AndroidCampus');

bool _canSignInWithNativeGoogle() {
  if (!_hasNativeCampusBridge()) return false;
  final bridge = js_util.getProperty(js_util.globalThis, 'AndroidCampus');
  return js_util.hasProperty(bridge, 'canSignInWithGoogle') &&
      js_util.callMethod(bridge, 'canSignInWithGoogle', const []) == true;
}

Future<Map<String, dynamic>> _signInWithGoogle() async {
  if (!_canSignInWithNativeGoogle()) return _firebaseJson('signIn');
  final response = _asMap(
    jsonDecode(await _nativeCampusRequest('googleSignIn')),
  );
  if (response['cancelled'] == true) return response;
  final idToken = response['idToken'];
  if (response['ok'] != true || idToken is! String || idToken.isEmpty) {
    throw const _WorkspaceException(
      'Could not sign in with Google. Try again.',
    );
  }
  return _firebaseJson('signInWithGoogleIdToken', [idToken]);
}

void _registerNativeCampusCallback() {
  if (!_hasNativeCampusBridge()) return;
  js_util.setProperty(
    js_util.globalThis,
    '__iCampusCampusResult',
    js.allowInterop((String requestId, String payload) {
      final completer = _nativeCampusRequests.remove(requestId);
      if (completer != null && !completer.isCompleted)
        completer.complete(payload);
    }),
  );
}

Future<String> _nativeCampusRequest(
  String method, [
  Map<String, dynamic> payload = const {},
]) async {
  if (!_hasNativeCampusBridge()) {
    throw StateError('Campus phone connector is unavailable.');
  }
  final bridge = js_util.getProperty(js_util.globalThis, 'AndroidCampus');
  final requestId =
      '${js_util.callMethod(bridge, method, [jsonEncode(payload)])}';
  if (requestId.isEmpty || requestId == 'null') {
    throw StateError('Campus phone connector could not start the request.');
  }
  final completer = Completer<String>();
  _nativeCampusRequests[requestId] = completer;
  try {
    return await completer.future.timeout(const Duration(seconds: 90));
  } finally {
    _nativeCampusRequests.remove(requestId);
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
  if (configuredText.isEmpty || configuredText == 'null') return '/api/campus';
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
  if (configuredText.isEmpty || configuredText == 'null')
    return '/api/learning';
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
    throw const _WorkspaceException('Sign in to your learning account first.');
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

Future<Map<String, String>> _aiHeaders() {
  if (_coursework['aiService'] != true) {
    throw const _WorkspaceException(
      'The online tutor is unavailable. Try the practice questions in Study Studio.',
    );
  }
  return _learningHeaders();
}

String _feedbackMessage(Object error, String fallback) =>
    error is _WorkspaceException ? error.message : fallback;

Future<Map<String, dynamic>> _loadStaticJson(String url) async {
  final text = await HttpRequest.getString(
    url,
  ).timeout(const Duration(seconds: 10));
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

String _exportUrl() {
  final campus = _asMap(_endpoints['campus']);
  final path = '${campus['exportPath'] ?? '/export'}';
  if (_data.isEmpty) return path;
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
  if (_hasNativeCampusBridge()) {
    final text = await _nativeCampusRequest('exportAttendance', {'path': path});
    final response = _asMap(jsonDecode(text));
    if (response['ok'] == false) {
      throw StateError(
        '${response['status'] ?? ''} ${response['error'] ?? 'Campus HRM request failed.'}',
      );
    }
    return text;
  }
  final request = await HttpRequest.request(
    _campusApiUrl(path),
    method: 'GET',
    requestHeaders: {'Authorization': 'Bearer $_campusSession'},
  ).timeout(const Duration(seconds: 20));
  return request.responseText ?? '';
}

String _campusSessionUrl() {
  final campus = _asMap(_endpoints['campus']);
  return _campusApiUrl('${campus['sessionPath'] ?? '/session'}');
}

void _clearCampusSession() {
  if (_hasNativeCampusBridge()) {
    try {
      final bridge = js_util.getProperty(js_util.globalThis, 'AndroidCampus');
      js_util.callMethod(bridge, 'signOut', const []);
    } catch (_) {}
  }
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
  document.documentElement?.setAttribute(
    'data-theme',
    '${_asMap(_learningState['settings'])['theme'] ?? 'system'}',
  );
  _syncNav();
  _syncTopbarControls();
  _refreshDomainStatus();
  final title = querySelector('#pageTitle');
  if (title != null) title.text = _titleFor(_activeTab);
  final scope = querySelector('#workspaceScope');
  if (scope != null) {
    scope.text = switch (_activeTab) {
      'campus' || 'attendance' => 'Official campus · HRM',
      'official' => 'Official sources · Public notices',
      _ => 'iCampus learning',
    };
  }

  _setContent(switch (_activeTab) {
    'campus' => _renderOfficialCampus(),
    'official' => _renderOfficialNotices(),
    'attendance' => _renderAttendance(),
    'coursework' => _renderCoursework(),
    'learning' => _renderLearning(),
    'loksewa' => _renderLoksewa(),
    'ai' => _renderAiLab(),
    'profile' => _renderProfile(),
    'settings' => _renderSettings(),
    'classes' => _renderClasses(),
    'planner' => _renderPlanner(),
    'resources' => _renderResources(),
    _ => _renderDashboard(),
  });
  _attachPageActions();
}

String _titleFor(String tab) {
  final language = _language();
  switch (tab) {
    case 'campus':
      return 'My official record';
    case 'official':
      return 'Official notices';
    case 'attendance':
      return language == 'ne' ? 'हाजिरी' : 'Staff attendance';
    case 'classes':
      return _isLecturer ? 'Teaching' : 'Classes';
    case 'planner':
      return 'Planner';
    case 'resources':
      return 'Resources';
    case 'coursework':
      return language == 'ne' ? 'पाठ्यक्रम' : 'Syllabus';
    case 'learning':
      return language == 'ne' ? 'अध्ययन' : 'Study Studio';
    case 'loksewa':
      return language == 'ne' ? 'लोकसेवा' : 'Loksewa';
    case 'ai':
      return 'AI Tutor';
    case 'profile':
      return language == 'ne' ? 'प्रोफाइल' : 'Profile';
    case 'settings':
      return language == 'ne' ? 'सेटिङ' : 'Settings';
    default:
      return 'Dashboard';
  }
}

void _syncNav() {
  querySelectorAll('[data-tab]').forEach((element) {
    final active = element.getAttribute('data-tab') == _activeTab;
    element.classes.toggle('active', active);
    if (active) {
      element.setAttribute('aria-current', 'page');
    } else {
      element.removeAttribute('aria-current');
    }
  });
}

void _syncTopbarControls() {
  final actions = querySelector('.actions');
  if (actions == null) return;
  actions.classes.toggle('learning-only', !_usesCampusSelectors(_activeTab));
  (querySelector('#refreshBtn') as ButtonElement?)?.disabled = _campusLoading;
}

bool _usesCampusSelectors(String tab) {
  return tab == 'attendance' && _hasCampusSession();
}

void _refreshDomainStatus() {
  final status = _domainStatus();
  _setStatus(status, status.trim().isNotEmpty);
}

String _domainStatus() {
  switch (_activeTab) {
    case 'campus':
      return _campusLoading
          ? 'Refreshing official HRM records…'
          : _campusSyncStatus;
    case 'attendance':
      return _campusLoading ? 'Loading staff attendance…' : _campusSyncStatus;
    case 'settings':
      return _learningSyncStatus;
    default:
      return '';
  }
}

String _renderAttendance() {
  if (_campusLoading && _data.isEmpty)
    return '<p role="status">Checking campus session…</p>';
  if (!_hasCampusSession()) return _renderCampusSignInV2();
  if (_report().isEmpty) {
    return _workspaceEmpty(
      'No attendance report loaded',
      'Refresh to retry your Campus HRM connection.',
    );
  }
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

String _renderCampusSignInV2() {
  final phoneConnector = _hasNativeCampusBridge();
  final gatewayMessage = phoneConnector
      ? 'This phone connects directly to the RRM Campus HRM server.'
      : _campusGatewayReady
      ? 'Connect your RRM Campus HRM account.'
      : 'The browser attendance service is unavailable. Try the Android app.';
  return '''
    <section class="campus-access personal-access">
      <div class="campus-access-copy">
        <h2>Connect staff attendance</h2>
        <p>${_h(gatewayMessage)}</p>
        ${phoneConnector ? '<p class="security-note"><strong>Connection note:</strong> the official HRM server currently uses HTTP. The login and session are not encrypted while travelling over the network. Auto sign-in is stored encrypted on this phone only.</p>' : ''}
      </div>
      <form id="campusSignInForm" class="campus-form">
        <label for="campusUsername">Personalized HRM employee ID</label>
        <input id="campusUsername" class="text-input" type="text" autocomplete="username" value="315037" readonly aria-readonly="true">
        <label for="campusPassword">HRM password</label>
        <input id="campusPassword" class="text-input" type="password" autocomplete="current-password" maxlength="200" required>
        ${phoneConnector ? '<label class="remember-choice"><input id="campusRemember" type="checkbox" checked> <span><strong>Keep this phone signed in</strong><small>Save the password encrypted in Android Keystore and renew the HRM session automatically. Sign out here to erase it.</small></span></label>' : ''}
        <button id="campusSignInBtn" class="primary" type="submit" ${_gatewayDisabled ? 'disabled' : ''}>Sign in to HRM</button>
      </form>
    </section>
  ''';
}

bool get _gatewayDisabled => !_hasNativeCampusBridge() && !_campusGatewayReady;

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
        <h2>${_h(_headline('दर्शनशास्त्र Learning Studio', 'Philosophy Learning Studio'))}</h2>
        <p>${_t('Lessons, notes, books, questions, mock tests, QA, and YouTube references.', 'Lessons, notes, books, questions, mock tests, QA, and YouTube references.')}</p>
      </div>
      <button class="primary generate-test" data-topic="दर्शनशास्त्र Foundation" type="button">${_t('अभ्यास सुरु गर्नुहोस्', 'Start practice')}</button>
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
      <h2>${_t('अभ्यास', 'Practice')}</h2>
      <div id="testResult" class="ai-answer light" aria-live="polite">${_t('अभ्यास सुरु गर्न विषय छान्नुहोस्।', 'Choose a topic to open practice questions.')}</div>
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
    <div class="panel"><h2>Practice</h2><div id="testResult" class="ai-answer light" aria-live="polite">Open a mock test to begin.</div></div>
  ''';
}

String _renderAiLab() {
  return '''
    <section class="sub-hero">
      <div>
        <h2>${_t('AI Tutor Lab', 'AI Tutor Lab')}</h2>
        <p id="aiServiceStatus">${_h(_aiServiceMessage())}</p>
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

String _aiServiceMessage() => switch (_coursework['aiService']) {
  true =>
    'Ask a course question, translate a passage, or get feedback on a practice answer.',
  false =>
    'The online tutor is currently unavailable. You can still open practice questions in Study Studio.',
  _ => 'Checking the online tutor connection…',
};

String _renderProfile() {
  final identity =
      '''
    <section class="panel workspace-section">
      <h2>${_h(_firebaseUser['displayName'] ?? 'Learning profile')}</h2>
      ${_firebaseUser.isEmpty ? '<p class="muted">Sign in for access to your classes and account progress.</p>' : '''
        <p>${_h(_firebaseUser['email'])}</p>
        ${_workspace.isEmpty ? '' : '<span class="workspace-pill">${_isLecturer ? 'Lecturer' : 'Student'}</span>'}'''}
      <div class="workspace-actions">${_accountAction()}</div>
    </section>''';
  if (!_hasCampusSession()) return identity;
  final profile = _profile();
  final employee = _firstMap(profile['EmployeeDetail']);
  final basic = _firstMap(_report()['BasicDetail']);
  final designation = employee['DesignationName'] ?? basic['DesignationName'];
  final department = employee['DepartmentName'] ?? basic['DepartmentName'];
  final office = employee['OfficeName'] ?? basic['ReportTitle'];
  final family = _asList(profile['EmployeeFamilyDetail']);
  final education = _asList(profile['EmployeeEducationDetail']);

  return '''
    $identity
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

String _accountAction() {
  if (_authLoading) return '<p role="status">Restoring your account…</p>';
  if (_firebaseUser.isNotEmpty) {
    return '<button class="secondary" data-auth="sign-out" type="button">Sign out</button>';
  }
  if (_hasNativeCampusBridge() && !_canSignInWithNativeGoogle()) {
    return '<p class="muted">Google sign-in is unavailable in this app build. Update iCampus to connect your learning account.</p>';
  }
  return '<button class="primary" data-auth="sign-in" type="button">Sign in with Google</button>';
}

String _renderSettings() {
  final settings = _asMap(_learningState['settings']);
  final language = '${settings['language'] ?? 'both'}';
  final theme = '${settings['theme'] ?? 'system'}';
  return '''
    <section class="panel account-panel">
      <h2>Learning account</h2>
      <p class="muted">Sign in to join classes and sync study progress. Returning users keep their session until sign-out or expiration.</p>
      ${_firebaseUser.isEmpty ? '' : _kv('Account', _firebaseUser['email'])}
      ${_accountAction()}
    </section>
    <section class="panel">
      <div class="section-head">
        <div><h2>Staff attendance</h2>
          <p class="muted">${_hasCampusSession() ? 'Your Campus HRM session is active.' : 'Connect your staff account to view HRM attendance.'}</p></div>
        ${_hasCampusSession() ? '<button id="campusSignOutBtn" class="secondary" type="button">Disconnect Campus</button>' : _workspaceJump('attendance', 'Connect Campus')}
      </div>
    </section>
    <section class="panel">
      <h2>Appearance</h2>
      <div class="segmented">
        ${const {'system': 'Follow device', 'light': 'Light', 'dark': 'Dark'}.entries.map((entry) => '<button class="secondary theme-btn ${theme == entry.key ? 'active' : ''}" data-theme-choice="${entry.key}" aria-pressed="${theme == entry.key}" type="button">${entry.value}</button>').join()}
      </div>
    </section>
    <section class="panel">
      <h2>${_t('भाषा', 'Study language')}</h2>
      <div class="segmented">
        ${_languageButton('ne', 'नेपाली', language)}
        ${_languageButton('en', 'English', language)}
        ${_languageButton('both', 'नेपाली + English', language)}
      </div>
    </section>
    <section class="panel">
      <h2>${_t('अध्ययन डेटा', 'Study data')}</h2>
      <p class="muted">Download your notes, bookmarks, preferences, and progress.</p>
      <button id="downloadLearning" class="secondary" type="button">Export study data</button>
    </section>
  ''';
}

String _languageButton(String value, String label, String current) {
  final active = value == current ? 'active' : '';
  return '<button class="secondary lang-btn $active" data-lang="$value" aria-pressed="${value == current}" type="button">${_h(label)}</button>';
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
  _attachWorkspaceActions();
  _attachOfficialActions();
  (querySelector('#campusSignInForm') as FormElement?)?.onSubmit.listen((
    event,
  ) {
    event.preventDefault();
    _signInToCampus();
  });

  querySelector('#campusSignOutBtn')?.onClick.listen((_) async {
    _clearCampusSession();
    _render();
    await _refreshCampus();
  });

  for (final button in querySelectorAll(
    '[data-auth]',
  ).whereType<ButtonElement>()) {
    button.onClick.listen((_) async {
      final signIn = button.getAttribute('data-auth') == 'sign-in';
      button.disabled = true;
      _setStatus(signIn ? 'Opening Google sign-in…' : 'Signing out…', true);
      try {
        final result = signIn
            ? await _signInWithGoogle()
            : await _firebaseJson('signOut');
        if (result['cancelled'] == true) {
          _setStatus('Sign-in closed. You can try again when ready.', true);
          return;
        }
        await _setLearningAccount(_asMap(result['user']));
      } catch (_) {
        _setStatus(
          signIn
              ? 'Could not sign in with Google. Check your connection and try again.'
              : 'Could not sign out. Try again.',
          true,
        );
      } finally {
        button.disabled = false;
      }
    });
  }

  querySelectorAll('.nav-jump').forEach((element) {
    element.onClick.listen((_) {
      _navigate(element.getAttribute('data-go') ?? 'dashboard');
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
  _attachBookmarks();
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
  querySelectorAll('.theme-btn').forEach((element) {
    element.onClick.listen((_) {
      final settings = _asMap(_learningState['settings']);
      settings['theme'] = element.getAttribute('data-theme-choice') ?? 'system';
      _learningState['settings'] = settings;
      _saveLearningState();
    });
  });
}

void _attachBookmarks([Element? scope]) {
  final buttons =
      scope?.querySelectorAll('.bookmark-btn') ??
      querySelectorAll('.bookmark-btn');
  for (final element in buttons) {
    element.onClick.listen((_) {
      _toggleStateListValue(
        'bookmarks',
        element.getAttribute('data-bookmark') ?? '',
      );
    });
  }
}

Future<void> _signInToCampus() async {
  const username = '315037';
  final password =
      (querySelector('#campusPassword') as InputElement?)?.value ?? '';
  if (username.isEmpty || password.isEmpty) {
    _setStatus('Enter your Campus HRM username and password.', true);
    return;
  }
  final button = querySelector('#campusSignInBtn') as ButtonElement?;
  if (button?.disabled == true) return;
  button?.disabled = true;
  _setStatus('Connecting to Campus HRM...', true);
  try {
    if (_hasNativeCampusBridge()) {
      final text = await _nativeCampusRequest('signIn', {
        'username': username,
        'password': password,
        'remember':
            (querySelector('#campusRemember') as InputElement?)?.checked ==
            true,
      });
      final response = _asMap(jsonDecode(text));
      if (response['ok'] != true) {
        throw StateError(
          '${response['error'] ?? 'Campus HRM sign-in failed.'}',
        );
      }
      _campusSession = 'native-phone';
      (querySelector('#campusPassword') as InputElement?)?.value = '';
      _data = {};
      await _refreshCampus();
      return;
    }
    final request = await HttpRequest.request(
      _campusSessionUrl(),
      method: 'POST',
      sendData: jsonEncode({'username': username, 'password': password}),
      requestHeaders: {'Content-Type': 'application/json'},
    ).timeout(const Duration(seconds: 20));
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    final session = '${response['session'] ?? ''}'.trim();
    if (response['ok'] != true || session.isEmpty) {
      throw StateError('${response['error'] ?? 'Campus HRM sign-in failed.'}');
    }
    _campusSession = session;
    window.sessionStorage['icampusCampusSession'] = session;
    (querySelector('#campusPassword') as InputElement?)?.value = '';
    _data = {};
    await _refreshCampus();
  } catch (error) {
    _setStatus(
      error is StateError
          ? error.message
          : 'Could not sign in to Campus HRM. Check your credentials and connection.',
      true,
    );
  } finally {
    button?.disabled = false;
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
    final headers = await _aiHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/ask'),
      method: 'POST',
      sendData: jsonEncode({'question': text, 'mode': _activeTab}),
      requestHeaders: headers,
    ).timeout(const Duration(seconds: 60));
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    answer?.setInnerHtml(
      _markdownLite(
        '${response['answer'] ?? response['error'] ?? 'No answer.'}',
      ),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    answer?.text = _feedbackMessage(
      error,
      'Could not answer this question. Try again.',
    );
  }
}

Future<void> _translate(String target) async {
  final input = querySelector('#translateText') as TextAreaElement?;
  final output = querySelector('#translateResult');
  output?.text = 'Translating...';
  try {
    final headers = await _aiHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/translate'),
      method: 'POST',
      sendData: jsonEncode({'text': input?.value ?? '', 'target': target}),
      requestHeaders: headers,
    ).timeout(const Duration(seconds: 60));
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    output?.setInnerHtml(
      _markdownLite('${response['translation'] ?? ''}'),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    output?.text = _feedbackMessage(
      error,
      'Could not translate this passage. Try again.',
    );
  }
}

Future<void> _generateTest(String topic) async {
  final output = querySelector('#testResult');
  if (output == null) return;
  output.scrollIntoView();
  output.text = 'Opening practice…';
  Map<String, dynamic> test;
  try {
    final headers = await _aiHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/generate-test'),
      method: 'POST',
      sendData: jsonEncode({'topic': topic, 'level': 'TU BA / Loksewa'}),
      requestHeaders: headers,
    ).timeout(const Duration(seconds: 60));
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    test = _asMap(response['test']);
    if (test.isEmpty || response['fallback'] == true)
      test = _practiceFromCatalog(topic);
  } catch (_) {
    test = _practiceFromCatalog(topic);
  }
  if (document.body?.contains(output) != true) return;
  output.setInnerHtml(
    _testHtml(test),
    treeSanitizer: NodeTreeSanitizer.trusted,
  );
  final attempts = _asList(_learningState['quizAttempts']);
  attempts.add({'topic': topic, 'createdAt': DateTime.now().toIso8601String()});
  _learningState['quizAttempts'] = attempts.length > 300
      ? attempts.sublist(attempts.length - 300)
      : attempts;
  await _saveLearningState(renderAfter: false);
}

Map<String, dynamic> _practiceFromCatalog(String topic) {
  final bank = _entries(_learningCatalog()['questionBank']).toList();
  final term = topic.toLowerCase();
  final matching = bank.where((entry) {
    final tags = [
      entry['topic'],
      entry['questionEn'],
      entry['questionNe'],
    ].join(' ').toLowerCase();
    return term.isNotEmpty &&
        (tags.contains(term) ||
            term.contains('${entry['topic']}'.toLowerCase()));
  });
  final prompts = matching.isNotEmpty ? matching : bank;
  return {
    'title': matching.isNotEmpty ? '$topic practice' : 'Philosophy practice',
    'instructions':
        'Use the bundled question bank. Write your answers and compare them with the lesson readings.',
    'questions': [
      for (final entry in prompts)
        {'question': _t(entry['questionNe'], entry['questionEn'])},
    ],
  };
}

Future<void> _gradeAnswer() async {
  final question =
      (querySelector('#gradeQuestion') as TextAreaElement?)?.value ?? '';
  final answer =
      (querySelector('#gradeAnswer') as TextAreaElement?)?.value ?? '';
  final output = querySelector('#gradeResult');
  output?.text = 'Grading...';
  try {
    final headers = await _aiHeaders();
    final request = await HttpRequest.request(
      _learningApiUrl('/ai/grade-answer'),
      method: 'POST',
      sendData: jsonEncode({'question': question, 'answer': answer}),
      requestHeaders: headers,
    ).timeout(const Duration(seconds: 60));
    final response = _asMap(jsonDecode(request.responseText ?? '{}'));
    output?.setInnerHtml(
      response['fallback'] == true
          ? '<h3>Revision checklist</h3><ul>${_asList(response['improvements']).map((item) => '<li>${_h(item)}</li>').join()}</ul>'
          : _gradeHtml(response),
      treeSanitizer: NodeTreeSanitizer.trusted,
    );
  } catch (error) {
    output?.text = _feedbackMessage(
      error,
      'Could not grade this answer. Try again.',
    );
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
          ${item['answer'] == null ? '' : '<details><summary>Show answer</summary><p>${_h(item['answer'])}</p><p>${_h(item['explanation'])}</p></details>'}
          ${_asList(item['rubric']).isEmpty ? '' : '<details><summary>Self-assessment checklist</summary><ul>${_asList(item['rubric']).map((point) => '<li>${_h(point)}</li>').join()}</ul></details>'}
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
  final key = _learningCacheKey;
  final uid = _firebaseUser['uid'];
  final stamp = DateTime.now().toUtc().toIso8601String();
  _learningState['updatedAt'] = stamp;
  _learningState['lastOpened'] = _activeTab;
  final stored = _writeLocalObject(key, _learningState);
  if (renderAfter) _render();
  if (!stored)
    _setStatus(
      'Device storage is unavailable. Keep this page open to preserve recent changes.',
      true,
    );
  if (uid == null || !_hasFirebaseBridge()) return;

  _writeLocalObject('$key.pending', {'updatedAt': stamp});
  final snapshot = jsonEncode(_learningState);
  _learningWrite = _learningWrite.then((_) async {
    if (uid != _firebaseUser['uid'] || _learningState['updatedAt'] != stamp)
      return;
    try {
      await _firebaseJson('saveUserState', [
        snapshot,
        uid,
      ]).timeout(const Duration(seconds: 10));
      if (_localObject('$key.pending')['updatedAt'] == stamp) {
        _writeLocalObject('$key.pending', {});
      }
      if (uid == _firebaseUser['uid']) {
        _learningSyncStatus = 'Learning progress is synced to your account.';
        if (_activeTab == 'settings') _refreshDomainStatus();
      }
    } catch (_) {
      if (uid != _firebaseUser['uid']) return;
      _learningSyncStatus = stored
          ? 'Cloud sync is unavailable. Changes are saved on this device.'
          : 'Cloud and device storage are unavailable.';
      _setStatus(_learningSyncStatus, true);
    }
  });
  await _learningWrite;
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
  final columns = <String>[
    ...preferred,
    ...discovered
        .where((key) => !preferred.contains(key))
        .take(6 - preferred.length),
  ];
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
