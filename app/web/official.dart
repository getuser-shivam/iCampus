part of 'main.dart';

String _renderOfficialCampus() {
  if (_campusLoading && _data.isEmpty) {
    return '<section class="panel"><p role="status">Restoring the official Campus HRM session…</p></section>';
  }
  if (!_hasCampusSession()) return _renderCampusAccess();

  final employee = _employee();
  final report = _attendanceSummary();
  final applications = _asMap(_data['applications']);
  final leave = _asList(applications['leave']);
  final visit = _asList(applications['visit']);
  final field = _asList(applications['field']);
  final forgotten = _asList(applications['forgetEntry']);
  final applicationCount =
      leave.length + visit.length + field.length + forgotten.length;
  final updated = DateTime.tryParse('${_data['generatedAt'] ?? ''}')?.toLocal();
  final updatedLabel = updated == null
      ? 'Just now'
      : '${updated.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][updated.month - 1]} ${updated.year}, ${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';

  return '''
    <section class="official-hero">
      <div>
        <p class="workspace-kicker">OFFICIAL RECORD · RRM CAMPUS HRM</p>
        <h2>${_h(employee['Name'] ?? 'Campus staff record')}</h2>
        <p>${_h(employee['DesignationName'] ?? employee['DepartmentName'] ?? 'Personal staff workspace')} · ${_h(employee['OfficeName'] ?? 'RRM Campus')}</p>
      </div>
      <div class="workspace-actions">
        <button id="officialRefreshBtn" class="official-light-button" type="button">Refresh official data</button>
        <button id="campusSignOutBtn" class="official-outline-button" type="button">Sign out of HRM</button>
      </div>
    </section>
    <div class="official-data-stamp">Read only · Retrieved from the official HRM endpoint · Last retrieved ${_h(updatedLabel)}</div>
    <div class="grid four official-metrics">
      ${_metric('Present days', report['Present'], 'present')}
      ${_metric('Absent days', report['Absent'], 'absent')}
      ${_metric('Leave days', report['Leave'], 'leave')}
      ${_metric('HRM applications', applicationCount, '')}
    </div>
    <div class="grid two">
      <section class="panel workspace-section">
        <div class="section-head"><div><p class="workspace-kicker">PERSONAL STAFF RECORD</p><h2>Official profile</h2></div><button class="secondary nav-jump" data-go="campus-profile" type="button">Full profile</button></div>
        <div class="key-values">
          ${_kv('Employee number', employee['EmployeeNo'] ?? '315037')}
          ${_kv('Designation', employee['DesignationName'])}
          ${_kv('Department', employee['DepartmentName'])}
          ${_kv('Office', employee['OfficeName'])}
          ${_kv('Level', employee['LevelName'])}
          ${_kv('Service date', _dateOnly(employee['ServiceDate']))}
        </div>
      </section>
      <section class="panel workspace-section">
        <div class="section-head"><div><p class="workspace-kicker">OFFICIAL ATTENDANCE</p><h2>Current report</h2></div><button class="secondary nav-jump" data-go="attendance" type="button">Open report</button></div>
        <p>${_h(_asMap(_data['defaults'])['monthName'])} · ${_h(_asMap(_data['defaults'])['datefrom'])} to ${_h(_asMap(_data['defaults'])['dateto'])}</p>
        <p class="muted">Includes the HRM monthly summary, date calendar, and check-in details.</p>
      </section>
    </div>
    <section class="workspace-section official-application-section">
      <div class="section-head"><div><p class="workspace-kicker">CAMPUS HRM</p><h2>My submitted applications</h2></div><span class="workspace-pill">${applicationCount} records</span></div>
      <p class="muted">These are retrieved from your official HRM account. This app displays them and does not submit, edit, approve, or cancel HRM applications.</p>
      <div class="grid two">
        ${_officialApplicationPanel('Leave applications', leave, ['FromDate', 'ToDate', 'LeaveTypeName', 'Status', 'Remarks'])}
        ${_officialApplicationPanel('Visit applications', visit, ['FromDate', 'ToDate', 'VisitPurpose', 'Status', 'Remarks'])}
        ${_officialApplicationPanel('Field applications', field, ['FromDate', 'ToDate', 'FieldPurpose', 'Status', 'Remarks'])}
        ${_officialApplicationPanel('Forgot-entry requests', forgotten, ['EntryDate', 'CheckInTime', 'CheckOutTime', 'Status', 'Remarks'])}
      </div>
    </section>
    <section class="official-boundary-note"><strong>Official data boundary</strong><span>Attendance, staff identity, and application history stay in Campus HRM. Classes, learning resources, assignments, and study progress belong to iCampus.</span></section>
  ''';
}

String _officialApplicationPanel(
  String title,
  List<dynamic> rows,
  List<String> columns,
) {
  return '''
    <section class="panel workspace-section">
      <div class="section-head"><h3>${_h(title)}</h3><span class="workspace-pill">${rows.length}</span></div>
      ${rows.isEmpty ? '<p class="empty">No records returned by HRM.</p>' : _genericTable(rows, columns)}
    </section>
  ''';
}

String _renderOfficialNotices() {
  final sources = _asList(_officialNotices['sources']);
  final notices = _asList(_officialNotices['notices']);
  final checkedAt = DateTime.tryParse(
    '${_officialNotices['checkedAt'] ?? ''}',
  )?.toLocal();
  final checkedLabel = checkedAt == null
      ? 'Official source links'
      : 'Checked ${checkedAt.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][checkedAt.month - 1]} ${checkedAt.year}';
  final sourceNames = <String>{'all'};
  for (final value in notices) {
    final source = '${_asMap(value)['source'] ?? ''}';
    if (source.isNotEmpty) sourceNames.add(source);
  }
  return '''
    <section class="official-hero notice-hero">
      <div><p class="workspace-kicker">TRUSTED PUBLIC SOURCES</p><h2>Campus, TU & public service notices</h2><p>One place for current RRM Campus, Tribhuvan University, and Public Service Commission announcements.</p></div>
      <div class="notice-count"><strong>${notices.length}</strong><span>verified updates</span><button id="officialFeedRefreshBtn" class="official-light-button" type="button">Refresh RRM & TU feeds</button></div>
    </section>
    <div class="official-data-stamp">${_h(checkedLabel)} · Always open the original notice before acting on a deadline.</div>
    <div class="notice-tools">
      <label>Search notices<input id="officialNoticeSearch" type="search" value="${_attr(_officialNoticeSearch)}" placeholder="Exam, admission, result, class…"></label>
      <label>Source<select id="officialNoticeSource">${sourceNames.map((name) => '<option value="${_attr(name)}" ${name == _officialNoticeSource ? 'selected' : ''}>${name == 'all' ? 'All official sources' : _h(name)}</option>').join()}</select></label>
    </div>
    <div id="officialNoticeList" class="official-notice-list" aria-live="polite">
      ${notices.map(_officialNoticeCard).join()}
    </div>
    <section class="workspace-section">
      <div class="section-head"><div><p class="workspace-kicker">SOURCE OF TRUTH</p><h2>Official portals and study resources</h2></div><span class="workspace-pill">${sources.length} sources</span></div>
      <div class="official-source-grid">${sources.map(_officialSourceCard).join()}</div>
    </section>
    <section class="official-boundary-note"><strong>Freshness</strong><span>This notice list is a dated snapshot from public official pages. The source cards open live government pages, so check them for corrections, attachments, or newer deadlines.</span></section>
  ''';
}

String _officialNoticeCard(dynamic value) {
  final item = _asMap(value);
  final safeUrl = _safeWebUrl(item['url']);
  final source = '${item['source'] ?? ''}';
  final searchText = [
    item['title'],
    item['summary'],
    source,
    item['date'],
  ].join(' ').toLowerCase();
  return '''
    <article class="official-notice-card" data-notice-source="${_attr(source)}" data-notice-search="${_attr(searchText)}">
      <div class="notice-card-meta"><span class="workspace-pill">${_h(source)}</span><time datetime="${_attr(item['date'])}">${_h(item['date'])}</time></div>
      <h3>${_h(item['title'])}</h3><p>${_h(item['summary'])}</p>
      ${safeUrl.isEmpty ? '' : '<a class="notice-open-link" href="${_attr(safeUrl)}" target="_blank" rel="noopener noreferrer">Read the original notice <span aria-hidden="true">↗</span></a>'}
    </article>
  ''';
}

String _officialSourceCard(dynamic value) {
  final item = _asMap(value);
  final url = _safeWebUrl(item['url']);
  return '''
    <article class="official-source-card"><span class="source-mark">${_h(item['mark'] ?? '↗')}</span><div><span class="workspace-pill">${_h(item['type'])}</span><h3>${_h(item['title'])}</h3><p>${_h(item['summary'])}</p>${url.isEmpty ? '' : '<a href="${_attr(url)}" target="_blank" rel="noopener noreferrer">Open official site ↗</a>'}</div></article>
  ''';
}

void _attachOfficialActions() {
  querySelector('#officialRefreshBtn')?.onClick.listen((_) async {
    final button = querySelector('#officialRefreshBtn') as ButtonElement?;
    button?.disabled = true;
    _setStatus('Refreshing official HRM records…', true);
    await _refreshCampus();
    if (_activeTab == 'campus') _setStatus(_campusSyncStatus, true);
  });
  querySelector(
    '#officialFeedRefreshBtn',
  )?.onClick.listen((_) => _refreshOfficialNoticeFeed());
  querySelector('#officialNoticeSearch')?.onInput.listen((event) {
    _officialNoticeSearch = (event.target as InputElement).value ?? '';
    _filterOfficialNotices();
  });
  querySelector('#officialNoticeSource')?.onChange.listen((event) {
    _officialNoticeSource = (event.target as SelectElement).value ?? 'all';
    _filterOfficialNotices();
  });
  _filterOfficialNotices();
}

Future<void> _refreshOfficialNoticeFeed() async {
  final button = querySelector('#officialFeedRefreshBtn') as ButtonElement?;
  if (button?.disabled == true) return;
  var feedback = 'Official notice feed checked.';
  button?.disabled = true;
  if (button != null) button.text = 'Checking…';
  try {
    final response = await HttpRequest.getString(
      _learningApiUrl('/official/notices'),
    ).timeout(const Duration(seconds: 12));
    final payload = _asMap(jsonDecode(response));
    final fresh = _asList(payload['notices']);
    if (payload['ok'] == true && fresh.isNotEmpty) {
      final existing = _asList(_officialNotices['notices']);
      final merged = <String, Map<String, dynamic>>{};
      for (final notice in [...fresh, ...existing]) {
        final row = _asMap(notice);
        final url = _safeWebUrl(row['url']);
        if (url.isNotEmpty) merged.putIfAbsent(url, () => row);
      }
      _officialNotices = {
        ..._officialNotices,
        'notices': merged.values.toList()
          ..sort(
            (a, b) => '${b['date'] ?? ''}'.compareTo('${a['date'] ?? ''}'),
          ),
        'checkedAt': payload['checkedAt'] ?? DateTime.now().toIso8601String(),
      };
      feedback = payload['stale'] == true
          ? 'Live feeds are unavailable. Showing the last successful update.'
          : 'Official campus and TU notice feeds refreshed.';
    } else {
      feedback =
          'Live feeds returned no new notices. Your saved official links are still available.';
    }
  } catch (_) {
    feedback =
        'Live refresh is unavailable right now. Use the official source links below to check for newer notices.';
  } finally {
    if (_activeTab == 'official') {
      _render();
      _setStatus(feedback, true);
    }
  }
}

void _filterOfficialNotices() {
  final query = _officialNoticeSearch.trim().toLowerCase();
  final source = _officialNoticeSource;
  var visible = 0;
  for (final element in querySelectorAll('.official-notice-card')) {
    final matchesSource =
        source == 'all' || element.getAttribute('data-notice-source') == source;
    final text = (element.getAttribute('data-notice-search') ?? '')
        .toLowerCase();
    final matchesQuery =
        query.isEmpty || query.split(RegExp(r'\s+')).every(text.contains);
    final show = matchesSource && matchesQuery;
    element.hidden = !show;
    if (show) visible++;
  }
  final list = querySelector('#officialNoticeList');
  var empty = list?.querySelector('.notice-filter-empty');
  if (visible == 0 && list != null) {
    empty ??= Element.html(
      '<p class="empty notice-filter-empty">No notices match this search. Try another word or source.</p>',
    );
    if (empty.parent == null) list.append(empty);
  } else {
    empty?.remove();
  }
}
