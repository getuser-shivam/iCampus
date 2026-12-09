part of 'main.dart';

String _renderWorkspaceChooser() {
  final campusState = _campusSessionChecked
      ? (_hasCampusSession() ? 'Connected on this phone' : 'One-time HRM setup')
      : 'Check saved connection when opened';
  final courseState = _authLoading
      ? 'Google account restores when you open Course'
      : (_firebaseUser.isEmpty ? 'Study locally or connect Google for sync' : 'Signed in as ${_firebaseUser['displayName'] ?? _firebaseUser['email']}');

  return '''
    <section class="entry-header">
      <div class="entry-brand"><span class="entry-mark nav-icon" aria-hidden="true">school</span><div><strong>iCampus</strong><span>RRM Campus Janakpur · Tribhuvan University</span></div></div>
      <div class="entry-heading"><p class="workspace-kicker">YOUR CAMPUS, YOUR COURSE</p><h1>Where would you like to go?</h1><p>Official staff records and your learning workspace stay in separate accounts and data systems.</p></div>
    </section>
    <section class="workspace-choice-grid" aria-label="Choose a workspace">
      <article class="workspace-choice campus-choice">
        <div class="choice-topline"><span class="choice-icon nav-icon" aria-hidden="true">person</span><span class="choice-status"><span class="status-dot"></span>${_h(campusState)}</span></div>
        <p class="choice-kicker">OFFICIAL · RRM CAMPUS</p>
        <h2>Campus</h2>
        <p>Open your official staff profile, monthly attendance, calendar, and HRM application history for employee 315037.</p>
        <ul><li>Attendance from the campus HRM endpoint</li><li>Android remembers your session securely after setup</li><li>No Google or Firebase account used</li></ul>
        <button class="primary nav-jump" data-go="campus" type="button">Open Campus <span aria-hidden="true">→</span></button>
      </article>
      <article class="workspace-choice course-choice">
        <div class="choice-topline"><span class="choice-icon nav-icon" aria-hidden="true">school</span><span class="choice-status"><span class="status-dot course-dot"></span>${_h(courseState)}</span></div>
        <p class="choice-kicker">LEARNING · FIREBASE ACCOUNT</p>
        <h2>Course</h2>
        <p>Study दर्शनशास्त्र (Darshan Shastra), manage classwork, plan your week, and prepare for TU and Loksewa.</p>
        <ul><li>Classes, planner, assignments, and feedback</li><li>Syllabus, lessons, resources, and mock practice</li><li>Google sign-in is only for learning sync</li></ul>
        <button class="primary nav-jump" data-go="dashboard" type="button">Open Course <span aria-hidden="true">→</span></button>
      </article>
    </section>
    <footer class="entry-footer"><span>RRM Campus Janakpur</span><span>Campus HRM ≠ Course account</span><span>नेपाली · English</span></footer>
  ''';
}

String _renderCampusAccess() {
  if (_campusLoading && _data.isEmpty) {
    return '''<section class="campus-access-state" role="status"><span class="choice-icon nav-icon" aria-hidden="true">sync</span><h2>Opening Campus records</h2><p>Checking this phone's saved HRM connection and requesting your official attendance report.</p><button class="secondary nav-jump" data-go="start" type="button">Back to workspaces</button></section>''';
  }

  final unavailable = !_hasNativeCampusBridge() && !_campusGatewayReady;
  final detail = _campusError.isNotEmpty
      ? _campusError
      : (unavailable
          ? 'The official attendance service is not connected in this web build. Open iCampus on Android or restore the campus service before connecting.'
          : (_campusNeedsSetup
              ? 'Connect once with your official HRM username and password. On Android, iCampus saves the encrypted session on this phone and reconnects it when needed.'
              : 'No Campus HRM session is active. You can connect your official staff account from Campus access.'));
  final canSetup = !unavailable && _campusNeedsSetup;

  return '''
    <section class="campus-access-state">
      <div class="access-emblem nav-icon" aria-hidden="true">how_to_reg</div>
      <p class="workspace-kicker">OFFICIAL RRM CAMPUS HRM</p>
      <h2>${unavailable ? 'Attendance service unavailable' : (_campusNeedsSetup ? 'Connect your Campus account' : 'Campus records are not open')}</h2>
      <p>${_h(detail)}</p>
      ${_campusError.isNotEmpty ? '<p class="entry-error" role="alert">${_h(_campusError)}</p>' : ''}
      <div class="workspace-actions">
        ${canSetup ? '<button class="primary nav-jump" data-go="campus-setup" type="button">Connect Campus HRM</button>' : ''}
        <button class="secondary" id="campusRetryBtn" type="button">Retry connection</button>
        <button class="secondary nav-jump" data-go="start" type="button">Switch workspace</button>
      </div>
      <div class="boundary-note"><strong>Campus only</strong><span>These records come from RRM's HRM system. They are not stored in Firebase or mixed with coursework.</span></div>
    </section>
  ''';
}

String _renderCampusSetup() {
  final unavailable = !_hasNativeCampusBridge() && !_campusGatewayReady;
  final onPhone = _hasNativeCampusBridge();
  return '''
    <section class="setup-layout">
      <div class="setup-copy">
        <p class="workspace-kicker">ONE-TIME CONNECTION · EMPLOYEE 315037</p>
        <h2>Connect to RRM Campus HRM</h2>
        <p>Use the official campus account for attendance and staff records. This is not your Google or course login.</p>
        <div class="boundary-note"><strong>Separate and private</strong><span>${onPhone ? 'The HRM password and session are encrypted on this phone using Android Keystore. iCampus never sends them to Firebase. You can disconnect from the Campus workspace at any time.' : 'The browser connection uses a short-lived server session when the campus gateway is deployed. HRM credentials are not sent to Firebase.'}</span></div>
        <p class="security-warning"><strong>Connection security:</strong> the campus HRM address currently uses HTTP. Your credentials are not encrypted while in transit. Use only a trusted network; secure HTTPS requires support from the HRM operator.</p>
      </div>
      <form class="campus-form setup-form" id="campusSignInForm" autocomplete="on">
        <span class="workspace-pill">Personal staff account</span>
        <label for="campusUsername">HRM username</label>
        <input id="campusUsername" value="315037" readonly autocomplete="username" aria-readonly="true">
        <label for="campusPassword">HRM password</label>
        <input id="campusPassword" type="password" autocomplete="current-password" required maxlength="200" placeholder="Enter your HRM password">
        ${_campusError.isEmpty ? '' : '<p class="entry-error" role="alert">${_h(_campusError)}</p>'}
        <button class="primary" id="campusSignInBtn" type="submit" ${unavailable ? 'disabled' : ''}>${onPhone ? 'Connect and save on this phone' : 'Connect to Campus HRM'}</button>
        <p class="form-note">The password is used only to connect to the official HRM service. It is not placed in the app bundle or learning account.</p>
        ${unavailable ? '<p class="entry-error">Campus connection is unavailable in this web build.</p>' : ''}
        <button class="secondary nav-jump" data-go="campus" type="button">Cancel</button>
      </form>
    </section>
  ''';
}

String _renderCampusProfile() {
  if (_data.isEmpty) return _renderCampusAccess();
  final profile = _profile();
  final employee = _firstMap(profile['EmployeeDetail']);
  final basic = _firstMap(_report()['BasicDetail']);
  final family = _asList(profile['EmployeeFamilyDetail']);
  final education = _asList(profile['EmployeeEducationDetail']);
  return '''
    <section class="section-heading"><p class="workspace-kicker">OFFICIAL CAMPUS HRM · READ ONLY</p><h2>${_h(employee['Name'] ?? 'Staff profile')}</h2><p>This profile is retrieved from your official RRM Campus account.</p></section>
    <section class="panel"><div class="key-values">
      ${_kv('Employee number', employee['EmployeeNo'] ?? '315037')}
      ${_kv('Designation', employee['DesignationName'] ?? basic['DesignationName'])}
      ${_kv('Department', employee['DepartmentName'] ?? basic['DepartmentName'])}
      ${_kv('Level', employee['LevelName'])}
      ${_kv('Office', employee['OfficeName'] ?? basic['ReportTitle'])}
      ${_kv('Service date', _dateOnly(employee['ServiceDate']))}
    </div></section>
    <div class="grid two">
      <section class="panel"><h2>Family details</h2>${_genericTable(family, ['Name', 'RelationName', 'ContactNo', 'Occupation'])}</section>
      <section class="panel"><h2>Education details</h2>${_genericTable(education, ['DegreeName', 'Institution', 'PassedYear', 'Division'])}</section>
    </div>
    <div class="boundary-note"><strong>Official data boundary</strong><span>This information remains in the Campus HRM workspace. It is not part of your Course or Firebase learning profile.</span></div>
  ''';
}

class _CampusAccessError implements Exception {
  final String message;
  final int? status;

  const _CampusAccessError(this.message, {this.status});

  @override
  String toString() => message;
}
