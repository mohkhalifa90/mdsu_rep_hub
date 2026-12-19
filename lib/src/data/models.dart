// Plain data classes mapped from Supabase rows.

DateTime _dt(dynamic v) => DateTime.parse(v as String).toLocal();
DateTime? _dtn(dynamic v) => v == null ? null : DateTime.parse(v as String).toLocal();
int _int(dynamic v) => v == null ? 0 : (v as num).toInt();

class Profile {
  final String id;
  final String fullName;
  final String? department; // institution – one of the "Department (Institutional)" councils
  final String? email;
  final String role;
  final String? program;
  final String? academy;
  final int? studyYear;
  final bool isMember;
  final bool quizPassed;
  final bool shareContact;
  final bool active;
  final bool mustChangePassword; // got a temporary password from the Head of Education
  final String approval; // waiting | approved | rejected
  final DateTime? createdAt;
  final Map<String, dynamic> uiPrefs; // appearance

  Profile.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        fullName = (m['full_name'] ?? '') as String,
        email = m['email'] as String?,
        role = (m['role'] ?? 'rep') as String,
        program = m['program'] as String?,
        academy = m['academy'] as String?,
        department = m['department'] as String?,
        studyYear = m['study_year'] == null ? null : _int(m['study_year']),
        isMember = (m['is_member'] ?? false) as bool,
        quizPassed = (m['quiz_passed'] ?? false) as bool,
        shareContact = (m['share_contact'] ?? false) as bool,
        active = (m['active'] ?? true) as bool,
        mustChangePassword = (m['must_change_password'] ?? false) as bool,
        approval = (m['approval'] ?? 'approved') as String,
        createdAt = m['created_at'] == null ? null : DateTime.parse(m['created_at'] as String).toLocal(),
        uiPrefs = (m['ui_prefs'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// A new sign-up the Head of Education has not decided on yet
  bool get waitingForApproval => !active && approval == 'waiting';

  bool get isOfficer => role == 'officer' || role == 'admin';
  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }
}

class Semester {
  final String id;
  final String name;
  final DateTime startsOn;
  final DateTime endsOn;
  final DateTime reportDeadline;
  final DateTime? reminderDate;
  final int hourlyRate;
  final int halfHourRate;
  final int escalateAfter;
  final int agendaCallDays;
  final int agendaDeadlineDays;

  Semester.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        name = m['name'] as String,
        startsOn = DateTime.parse(m['starts_on'] as String),
        endsOn = DateTime.parse(m['ends_on'] as String),
        reportDeadline = DateTime.parse(m['report_deadline'] as String),
        reminderDate = m['reminder_date'] == null ? null : DateTime.parse(m['reminder_date'] as String),
        hourlyRate = _int(m['hourly_rate']),
        halfHourRate = _int(m['half_hour_rate']),
        escalateAfter = _int(m['escalate_after']),
        agendaCallDays = _int(m['agenda_call_days']),
        agendaDeadlineDays = _int(m['agenda_deadline_days']);
}

class Council {
  final String id;
  final String name;
  final String type;
  final String? academy;
  // programme details (programme councils)
  final String? city; // ESK | VÄS
  final String? studyMode; // campus | distans
  final String? intake; // HT | VT | HT_VT
  final double? lengthYears;
  final int? seats; // set by hand; null = worked out from intake and length
  final String? directorName;
  final String? directorEmail;
  final String? institution;
  final bool cancelled;
  final String? notes;
  Council.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        name = m['name'] as String,
        type = m['type'] as String,
        academy = m['academy'] as String?,
        city = m['city'] as String?,
        studyMode = m['study_mode'] as String?,
        intake = m['intake'] as String?,
        lengthYears = (m['length_years'] as num?)?.toDouble(),
        seats = m['seats'] as int?,
        directorName = m['director_name'] as String?,
        directorEmail = m['director_email'] as String?,
        institution = m['institution'] as String?,
        cancelled = (m['cancelled'] ?? false) as bool,
        notes = m['notes'] as String?;
  bool get isSiec => type == 'siec';
  bool get isProgramme => type == 'program';
}

/// One representative (by email) on a council; for programmes also their cohort, e.g. HT2025.
class RosterEntry {
  final String id;
  final String councilId;
  final String email;
  final String? cohort;
  final String? note;
  RosterEntry.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        councilId = m['council_id'] as String,
        email = m['email'] as String,
        cohort = m['cohort'] as String?,
        note = m['note'] as String?;
}

/// Councils with how many reps and meetings each has (officer Councils page).
class CouncilStats {
  final List<Council> councils;
  final Map<String, int> members;
  final Map<String, int> meetings;
  CouncilStats(this.councils, this.members, this.meetings);
}

class Meeting {
  final String id;
  final String councilId;
  final String title;
  final DateTime startsAt;
  final String? location;
  final bool inputRequested;
  final bool servesFood; // ask reps in the room for food preferences
  final DateTime? _inputDeadline;
  Meeting.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        councilId = m['council_id'] as String,
        title = m['title'] as String,
        startsAt = _dt(m['starts_at']),
        location = m['location'] as String?,
        inputRequested = (m['input_requested'] ?? false) as bool,
        servesFood = (m['serves_food'] ?? true) as bool,
        _inputDeadline = m['input_deadline'] == null ? null : DateTime.parse(m['input_deadline'] as String);
  bool get isPast => startsAt.isBefore(DateTime.now());
  /// Last day reps can send agenda items (set by the database, default 2 days before).
  DateTime get inputDeadline => _inputDeadline ?? startsAt.subtract(const Duration(days: 2));
}

/// One meeting in the Head of Education's list
class MeetingStats {
  final int members, room, online, absent, topics, newTopics, foodMissing;
  final bool agendaPosted;
  MeetingStats.fromMap(Map<String, dynamic> m)
      : members = _int(m['members']),
        room = _int(m['room']),
        online = _int(m['online']),
        absent = _int(m['absent']),
        topics = _int(m['topics']),
        newTopics = _int(m['new_topics']),
        foodMissing = _int(m['food_missing']),
        agendaPosted = (m['agenda_posted'] ?? false) as bool;
  int get answered => room + online + absent;
  int get noAnswer => members > answered ? members - answered : 0;
}

/// A post from the Head of Education. With [meetingId] it is that meeting's final agenda.
class Post {
  final String id;
  final String? authorId;
  final String title;
  final String body;
  final String? councilId; // null = all representatives
  final String? meetingId;
  final String? filePath;
  final String? fileName;
  final List<String> mentions;
  final DateTime? editedAt;
  final DateTime createdAt;
  final bool pinned; // kept at the top
  Post.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        authorId = m['author_id'] as String?,
        title = (m['title'] ?? '') as String,
        body = (m['body'] ?? '') as String,
        councilId = m['council_id'] as String?,
        meetingId = m['meeting_id'] as String?,
        filePath = m['file_path'] as String?,
        fileName = m['file_name'] as String?,
        mentions = ((m['mentions'] as List?) ?? const []).map((e) => '$e').toList(),
        editedAt = m['edited_at'] == null ? null : _dt(m['edited_at']),
        createdAt = _dt(m['created_at']),
        pinned = (m['pinned'] ?? false) as bool;
  bool get isFinalAgenda => meetingId != null;
  bool get isImage => RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(fileName ?? filePath ?? '');
}

/// How a representative attends a meeting.
class Attendance {
  final String meetingId;
  final String userId;
  final String mode; // offline | online | absent
  final List<String> food; // food preferences when in the room (empty = not answered)
  final String? foodOther;
  Attendance.fromMap(Map<String, dynamic> m)
      : meetingId = m['meeting_id'] as String,
        userId = m['user_id'] as String,
        mode = m['mode'] as String,
        food = ((m['food'] as List?) ?? const []).cast<String>(),
        foodOther = m['food_other'] as String?;

  /// e.g. "Vegan, Gluten free, Nut allergy"
  String get foodText => foodSummary(food, foodOther);
}

/// Food preference choices (same order as the old form)
const foodLabels = {
  'none': 'None',
  'vegetarian': 'Vegetarian',
  'vegan': 'Vegan',
  'lactose_free': 'Lactose intolerant / dairy free',
  'gluten_free': 'Gluten free',
  'other': 'Other',
};

String foodSummary(List<String> food, String? other) => [
      for (final f in food)
        if (f == 'other') ((other ?? '').trim().isEmpty ? 'Other' : other!.trim()) else foodLabels[f] ?? f,
    ].join(', ');

const attendanceLabels = {'offline': 'In the room', 'online': 'Online (Teams)', 'absent': 'Can\'t attend'};

class TimeEntry {
  final String id;
  final String userId;
  final DateTime workDate;
  final String activity;
  final String? councilId;
  final String? meetingId;
  final int minutes;
  final String description;
  final String? startTime; // 'HH:MM:SS'
  TimeEntry.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        userId = m['user_id'] as String,
        workDate = DateTime.parse(m['work_date'] as String),
        activity = m['activity'] as String,
        councilId = m['council_id'] as String?,
        meetingId = m['meeting_id'] as String?,
        minutes = _int(m['minutes']),
        description = (m['description'] ?? '') as String,
        startTime = m['start_time'] as String?;

  /// Started half hours for this activity (rounded up, like the Excel time report)
  int get halfHours => (minutes + 29) ~/ 30;

  /// 'HH:MM' start and end, or null when no start time was given
  String? get fromText => startTime == null ? null : startTime!.substring(0, 5);
  String? get toText {
    if (startTime == null) return null;
    final p = startTime!.split(':');
    final total = int.parse(p[0]) * 60 + int.parse(p[1]) + minutes;
    return '${((total ~/ 60) % 24).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
  }
}

class Attachment {
  final String id;
  final String entryId;
  final String storagePath;
  final String fileName;
  Attachment.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        entryId = m['entry_id'] as String,
        storagePath = m['storage_path'] as String,
        fileName = m['file_name'] as String;
}

/// One row of the `report_overview` view.
class ReportRow {
  final String userId;
  final String fullName;
  final String? program;
  final String? academy;
  final bool isMember;
  final String status;
  final String? reportId;
  final DateTime? submittedAt;
  final bool isLate;
  final String? reviewerComment;
  final int minutes;
  final int entries;
  final int entriesWithoutNotes;
  final int amount;
  final bool hasPersonalNumber;
  final int halfHours;

  ReportRow.fromMap(Map<String, dynamic> m)
      : userId = m['user_id'] as String,
        fullName = (m['full_name'] ?? '') as String,
        program = m['program'] as String?,
        academy = m['academy'] as String?,
        isMember = (m['is_member'] ?? false) as bool,
        status = (m['status'] ?? 'draft') as String,
        reportId = m['report_id'] as String?,
        submittedAt = _dtn(m['submitted_at']),
        isLate = (m['is_late'] ?? false) as bool,
        reviewerComment = m['reviewer_comment'] as String?,
        minutes = _int(m['minutes']),
        entries = _int(m['entries']),
        entriesWithoutNotes = _int(m['entries_without_notes']),
        amount = _int(m['amount']),
        hasPersonalNumber = (m['has_personal_number'] ?? false) as bool,
        halfHours = _int(m['half_hours']);

  bool get isLocked => status == 'submitted' || status == 'approved' || status == 'paid';
  bool get isDone => isLocked;
}

class AgendaItem {
  final String id;
  final String meetingId;
  final String userId;
  final String title;
  final String details;
  final String source;
  final int studentCount;
  final String status;
  AgendaItem.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        meetingId = m['meeting_id'] as String,
        userId = m['user_id'] as String,
        title = m['title'] as String,
        details = (m['details'] ?? '') as String,
        source = (m['source'] ?? '') as String,
        studentCount = _int(m['student_count']),
        status = m['status'] as String;
}

class Issue {
  final String id;
  final String councilId;
  final String? raisedAtMeeting;
  final String raisedBy;
  final String title;
  final String details;
  final String? responsible;
  final String status;
  final String? response;
  final DateTime createdAt;
  final DateTime? editedAt;
  final DateTime updatedAt;
  final String? lastActor; // who changed it last
  Issue.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        councilId = m['council_id'] as String,
        raisedAtMeeting = m['raised_at_meeting'] as String?,
        raisedBy = m['raised_by'] as String,
        title = m['title'] as String,
        details = (m['details'] ?? '') as String,
        responsible = m['responsible'] as String?,
        status = m['status'] as String,
        response = m['response'] as String?,
        createdAt = _dt(m['created_at']),
        editedAt = m['edited_at'] == null ? null : _dt(m['edited_at']),
        updatedAt = _dt(m['updated_at'] ?? m['created_at']),
        lastActor = m['last_actor'] as String?;
  bool get isOpen => status == 'awaiting' || status == 'escalated';

  /// created or changed by someone else after [since]
  bool isNewFor(String me, DateTime since) =>
      (updatedAt.isAfter(since) && lastActor != null && lastActor != me) ||
      (createdAt.isAfter(since) && raisedBy != me);
}

/// Row from rpc open_issues_for_meeting
class OpenIssue {
  final String id;
  final String title;
  final String? responsible;
  final String status;
  final String? raisedByName;
  final int meetingsWithoutAnswer;
  OpenIssue.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        title = m['title'] as String,
        responsible = m['responsible'] as String?,
        status = m['status'] as String,
        raisedByName = m['raised_by_name'] as String?,
        meetingsWithoutAnswer = _int(m['meetings_without_answer']);
}

class Channel {
  final String id;
  final String name;
  final String description;
  final String audience;
  final bool officerOnly;
  final int sortOrder;
  final String? color; // name from channelColors; null = picked from the id
  Channel.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        name = m['name'] as String,
        description = (m['description'] ?? '') as String,
        audience = m['audience'] as String,
        officerOnly = (m['officer_only'] ?? false) as bool,
        sortOrder = _int(m['sort_order']),
        color = m['color'] as String?;
}

class Message {
  final String id;
  final String channelId;
  final String authorId;
  final String body;
  final bool isAnnouncement;
  final DateTime createdAt;
  final String? filePath;
  final String? fileName;
  final String? parentId; // set = a comment under a post
  final DateTime? editedAt;
  final List<String> mentions; // tagged people (ids)
  Message.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        channelId = m['channel_id'] as String,
        authorId = m['author_id'] as String,
        body = m['body'] as String,
        isAnnouncement = (m['is_announcement'] ?? false) as bool,
        createdAt = _dt(m['created_at']),
        filePath = m['file_path'] as String?,
        fileName = m['file_name'] as String?,
        parentId = m['parent_id'] as String?,
        editedAt = m['edited_at'] == null ? null : _dt(m['edited_at']),
        mentions = ((m['mentions'] as List?) ?? const []).map((e) => '$e').toList();
}

/// An emoji reaction on a post or comment
class Reaction {
  final String messageId;
  final String userId;
  final String emoji;
  Reaction.fromMap(Map<String, dynamic> m)
      : messageId = m['message_id'] as String,
        userId = m['user_id'] as String,
        emoji = m['emoji'] as String;
}

/// A comment on a post or tutoring post (kind: post | tutoring)
class ItemComment {
  final String id;
  final String kind;
  final String itemId;
  final String authorId;
  final String body;
  final List<String> mentions;
  final DateTime? editedAt;
  final DateTime createdAt;
  ItemComment.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        kind = m['kind'] as String,
        itemId = m['item_id'] as String,
        authorId = m['author_id'] as String,
        body = m['body'] as String,
        mentions = ((m['mentions'] as List?) ?? const []).map((e) => '$e').toList(),
        editedAt = m['edited_at'] == null ? null : _dt(m['edited_at']),
        createdAt = _dt(m['created_at']);
}

/// An emoji on a post, tutoring post or comment (kind: post | tutoring | comment)
class ItemReaction {
  final String kind;
  final String itemId;
  final String userId;
  final String emoji;
  ItemReaction.fromMap(Map<String, dynamic> m)
      : kind = m['kind'] as String,
        itemId = m['item_id'] as String,
        userId = m['user_id'] as String,
        emoji = m['emoji'] as String;
}

class TutoringPost {
  final String id;
  final String kind;
  final String course;
  final String body;
  final String authorId;
  final bool hidden;
  final List<String> mentions;
  final DateTime? editedAt;
  final DateTime? solvedAt; // the writer found help / helped someone
  final DateTime createdAt;
  bool get solved => solvedAt != null;
  TutoringPost.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        kind = m['kind'] as String,
        course = m['course'] as String,
        body = (m['body'] ?? '') as String,
        authorId = m['author_id'] as String,
        hidden = (m['hidden'] ?? false) as bool,
        mentions = ((m['mentions'] as List?) ?? const []).map((e) => '$e').toList(),
        editedAt = m['edited_at'] == null ? null : _dt(m['edited_at']),
        solvedAt = m['solved_at'] == null ? null : _dt(m['solved_at']),
        createdAt = _dt(m['created_at']);
}

class AppNotification {
  final String id;
  final String title;
  final String body;
  final String? link;
  final DateTime createdAt;
  final DateTime? readAt;
  AppNotification.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        title = m['title'] as String,
        body = (m['body'] ?? '') as String,
        link = m['link'] as String?,
        createdAt = _dt(m['created_at']),
        readAt = _dtn(m['read_at']);
}

// ---------- surveys ----------
class Survey {
  final String id;
  final String slug;
  final String title;
  final String description;
  final String authorId;
  final String? councilId;
  final String? meetingId;
  final String status; // open | closed
  final DateTime? closesOn;
  final DateTime createdAt;
  Survey.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        slug = m['slug'] as String,
        title = m['title'] as String,
        description = (m['description'] ?? '') as String,
        authorId = m['author_id'] as String,
        councilId = m['council_id'] as String?,
        meetingId = m['meeting_id'] as String?,
        status = (m['status'] ?? 'open') as String,
        closesOn = m['closes_on'] == null ? null : DateTime.parse(m['closes_on'] as String),
        createdAt = _dt(m['created_at']);

  bool get isOpen {
    if (status != 'open') return false;
    final c = closesOn;
    if (c == null) return true;
    final now = DateTime.now();
    return !DateTime(now.year, now.month, now.day).isAfter(c);
  }
}

class SurveyQuestion {
  final String? id; // null while being written
  final String kind; // choice | multi | scale | text
  final String text;
  final List<String> options;
  final bool required;
  const SurveyQuestion({this.id, required this.kind, required this.text, this.options = const [], this.required = true});
  SurveyQuestion.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String?,
        kind = m['kind'] as String,
        text = m['text'] as String,
        options = ((m['options'] as List?) ?? const []).map((e) => '$e').toList(),
        required = (m['required'] ?? true) as bool;
}

const surveyKindLabels = {
  'choice': 'One choice',
  'multi': 'Several choices',
  'scale': 'Rating 1–5',
  'text': 'Written answer',
};

class SurveyResponse {
  final String id;
  final Map<String, dynamic> answers;
  final DateTime createdAt;
  SurveyResponse.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        answers = ((m['answers'] as Map?) ?? const {}).cast<String, dynamic>(),
        createdAt = _dt(m['created_at']);
}

/// A written answer that was marked (good / problem / idea) or pinned for the meeting
class SurveyMark {
  final String responseId;
  final String questionId;
  final String? tag; // good | problem | idea
  final bool pinned;
  const SurveyMark({required this.responseId, required this.questionId, this.tag, this.pinned = false});
  SurveyMark.fromMap(Map<String, dynamic> m)
      : responseId = m['response_id'] as String,
        questionId = m['question_id'] as String,
        tag = m['tag'] as String?,
        pinned = (m['pinned'] ?? false) as bool;
  String get key => '$responseId|$questionId';
}

/// One survey in the overview
class SurveyStats {
  final String surveyId;
  final String title;
  final String? councilId;
  final String authorId;
  final DateTime createdAt;
  final int answers;
  final int ratings; // how many 1–5 ratings were given
  final double? ratingAvg;
  final int happy; // 4 or 5
  final int unhappy; // 1 or 2
  SurveyStats.fromMap(Map<String, dynamic> m)
      : surveyId = m['survey_id'] as String,
        title = m['title'] as String,
        councilId = m['council_id'] as String?,
        authorId = m['author_id'] as String,
        createdAt = _dt(m['created_at']),
        answers = (m['answers'] as num?)?.toInt() ?? 0,
        ratings = (m['ratings'] as num?)?.toInt() ?? 0,
        ratingAvg = (m['rating_avg'] as num?)?.toDouble(),
        happy = (m['happy'] as num?)?.toInt() ?? 0,
        unhappy = (m['unhappy'] as num?)?.toInt() ?? 0;
}

/// A question of the SR quiz, as the Head of Education edits it (with the right answers)
class QuizQuestion {
  final String? id;
  final int position;
  final String text;
  final bool multi; // several answers allowed
  final List<String> options;
  final List<int> correct; // indexes into options
  final String explanation;
  final int? handbookPage; // old: a page number; new questions use handbookSection
  final String? handbookSection; // e.g. "11.1" – the page comes from the sections table
  final bool needsCheck;
  const QuizQuestion({
    this.id,
    required this.position,
    required this.text,
    required this.multi,
    required this.options,
    required this.correct,
    this.explanation = '',
    this.handbookPage,
    this.handbookSection,
    this.needsCheck = false,
  });
  QuizQuestion.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        position = (m['position'] as num?)?.toInt() ?? 0,
        text = m['text'] as String,
        multi = (m['multi'] ?? false) as bool,
        options = ((m['options'] as List?) ?? const []).map((e) => '$e').toList(),
        correct = ((m['correct'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        explanation = (m['explanation'] ?? '') as String,
        handbookPage = (m['handbook_page'] as num?)?.toInt(),
        handbookSection = m['handbook_section'] as String?,
        needsCheck = (m['needs_check'] ?? false) as bool;
  Map<String, dynamic> toMap() => {
        'position': position,
        'text': text.trim(),
        'multi': multi,
        'options': options.map((o) => o.trim()).toList(),
        'correct': correct,
        'explanation': explanation.trim(),
        'handbook_page': handbookPage,
        'handbook_section': handbookSection,
        'needs_check': needsCheck,
      };
}

/// A quiz question as a rep gets it: no right answers
class QuizItem {
  final String id;
  final String text;
  final bool multi;
  final List<String> options;
  final String? handbookSection;
  final int? handbookPage; // where the section starts
  QuizItem.fromMap(Map<String, dynamic> m)
      : id = m['id'] as String,
        text = m['text'] as String,
        multi = (m['multi'] ?? false) as bool,
        options = ((m['options'] as List?) ?? const []).map((e) => '$e').toList(),
        handbookSection = m['handbook_section'] as String?,
        handbookPage = (m['handbook_page'] as num?)?.toInt();
}

/// After answering one question: right or wrong, the right answer and why
class QuizCheck {
  final bool correct;
  final List<int> answer;
  final String explanation;
  final String? section;
  final int? page;
  QuizCheck.fromMap(Map<String, dynamic> m)
      : correct = (m['correct'] ?? false) as bool,
        answer = ((m['answer'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
        explanation = (m['explanation'] ?? '') as String,
        section = m['section'] as String?,
        page = (m['page'] as num?)?.toInt();
}

/// The result of a whole quiz
class QuizResult {
  final int score, total, percent, need;
  final bool passed;
  QuizResult.fromMap(Map<String, dynamic> m)
      : score = (m['score'] as num).toInt(),
        total = (m['total'] as num).toInt(),
        percent = (m['percent'] as num).toInt(),
        need = (m['need'] as num?)?.toInt() ?? 80,
        passed = (m['passed'] ?? false) as bool;
}

/// One rep in the quiz results (Head of Education)
class QuizStatus {
  final String userId;
  final String fullName;
  final bool passed;
  final int? bestPercent; // this semester
  final int attempts; // this semester
  final DateTime? lastAt;
  QuizStatus.fromMap(Map<String, dynamic> m)
      : userId = m['user_id'] as String,
        fullName = (m['full_name'] ?? '') as String,
        passed = (m['quiz_passed'] ?? false) as bool,
        bestPercent = (m['best_percent'] as num?)?.toInt(),
        attempts = (m['attempts'] as num?)?.toInt() ?? 0,
        lastAt = _dtn(m['last_at']);
}

/// A section of the handbook and the PDF page where it starts
class HandbookSection {
  final String section; // "11.1"
  final String title;
  final int page;
  const HandbookSection(this.section, this.title, this.page);
  HandbookSection.fromMap(Map<String, dynamic> m)
      : section = '${m['section'] ?? ''}',
        title = (m['title'] ?? '') as String,
        page = (m['page'] as num?)?.toInt() ?? 1;
  Map<String, dynamic> toMap() => {'section': section.trim(), 'title': title.trim(), 'page': page};
}

/// The handbook PDF, its sections and the quiz pass mark
class HandbookInfo {
  final String? url;
  final DateTime? updatedAt;
  final int passPercent;
  final List<HandbookSection> sections;
  final DateTime? pagesCheckedAt;
  const HandbookInfo(
      {this.url, this.updatedAt, this.passPercent = 80, this.sections = const [], this.pagesCheckedAt});

  /// A new PDF was uploaded after the page numbers were last checked
  bool get pagesNeedCheck =>
      url != null && updatedAt != null && (pagesCheckedAt == null || pagesCheckedAt!.isBefore(updatedAt!));

  /// Page where a section starts; "11.4" falls back to "11"
  int? pageFor(String? section) {
    var s = (section ?? '').trim();
    while (s.isNotEmpty) {
      for (final x in sections) {
        if (x.section == s) return x.page;
      }
      final dot = s.lastIndexOf('.');
      if (dot < 0) break;
      s = s.substring(0, dot);
    }
    return null;
  }

  String? titleFor(String? section) {
    for (final x in sections) {
      if (x.section == section) return x.title;
    }
    return null;
  }
}

/// One try of the quiz
class QuizAttempt {
  final int score, total, percent;
  final bool passed;
  final DateTime createdAt;
  final String? semesterName;
  QuizAttempt.fromMap(Map<String, dynamic> m)
      : score = (m['score'] as num).toInt(),
        total = (m['total'] as num).toInt(),
        percent = (m['percent'] as num).toInt(),
        passed = (m['passed'] ?? false) as bool,
        createdAt = _dt(m['created_at']),
        semesterName = (m['semesters'] as Map?)?['name'] as String?;
}
