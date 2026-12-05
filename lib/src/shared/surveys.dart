import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../data/repo.dart';
import '../officer/save_file_io.dart' if (dart.library.js_interop) '../officer/save_file_web.dart';
import 'avatars.dart';
import 'format.dart';
import 'widgets.dart';

/// Where the answer page lives (the web app). Can be changed at build time with --dart-define=WEB_APP_URL=…
const webAppUrl = String.fromEnvironment('WEB_APP_URL', defaultValue: 'https://mdsu-rep-hub.pages.dev');
String surveyLink(String slug) => '$webAppUrl/?s=$slug';

// =====================================================================================
// The list: reps see their own surveys, the Head of Education sees everyone's.
// =====================================================================================
class SurveysPage extends StatefulWidget {
  final Profile me;
  final List<Council> councils;
  const SurveysPage({super.key, required this.me, required this.councils});
  @override
  State<SurveysPage> createState() => _SurveysPageState();
}

class _SurveysPageState extends State<SurveysPage> {
  late Future<(List<Survey>, Map<String, (int, DateTime?)>, Map<String, String>, List<Meeting>)> _f = _load();
  String _filter = 'all'; // all | mine | open | closed
  String _mode = 'list'; // list | overview (Head of Education)
  bool get _officer => widget.me.isOfficer;

  Future<(List<Survey>, Map<String, (int, DateTime?)>, Map<String, String>, List<Meeting>)> _load() async {
    final r = await Future.wait<Object>([
      Repo.surveys(),
      Repo.surveyCounts(),
      Repo.memberNames(),
      Repo.meetings().catchError((_) => <Meeting>[]),
    ]);
    return (
      r[0] as List<Survey>,
      r[1] as Map<String, (int, DateTime?)>,
      r[2] as Map<String, String>,
      r[3] as List<Meeting>,
    );
  }

  void _reload() => setState(() => _f = _load());

  Meeting? _meetingById(List<Meeting> list, String? id) {
    for (final m in list) {
      if (m.id == id) return m;
    }
    return null;
  }

  String _councilName(String? id) {
    for (final c in widget.councils) {
      if (c.id == id) return c.name;
    }
    return '';
  }

  Future<void> _edit(List<Meeting> meetings, {Survey? survey, int answers = 0}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SurveyEditor(councils: widget.councils, meetings: meetings, survey: survey, answers: answers),
      ),
    );
    if (saved == true) _reload();
  }

  Future<void> _results(Survey s) => Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => Scaffold(appBar: AppBar(title: Text(s.title)), body: SurveyResultsPage(survey: s))));

  @override
  Widget build(BuildContext context) =>
      Loader<(List<Survey>, Map<String, (int, DateTime?)>, Map<String, String>, List<Meeting>)>(
        future: _f,
        onRetry: _reload,
        builder: (context, data) {
          final (all, counts, names, meetings) = data;
          final t = Theme.of(context);
          int answers(Survey s) => counts[s.id]?.$1 ?? 0;
          bool matches(Survey s, String f) => switch (f) {
                'mine' => s.authorId == widget.me.id,
                'open' => s.isOpen,
                'closed' => !s.isOpen,
                _ => true,
              };
          final shown = all.where((s) => matches(s, _filter)).toList();
          final weekAgo = DateTime.now().subtract(const Duration(days: 7));
          return Scaffold(
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _edit(meetings),
              icon: const Icon(Icons.add),
              label: const Text('New survey'),
            ),
            body: RefreshIndicator(
              onRefresh: () async => _reload(),
              child: CenteredList(maxWidth: 860, children: [
                Text(
                    'Ask students what they think – about a course, a teacher, the study environment. '
                    'They answer through a link or QR code, without an account, and anonymously. '
                    '${_officer ? 'You see every survey, also the ones the reps make.' : 'You and the Head of Education see the results.'}',
                    style: t.textTheme.bodySmall),
                const SizedBox(height: 12),
                if (_officer) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'list', icon: Icon(Icons.list_alt), label: Text('Surveys')),
                      ButtonSegment(value: 'overview', icon: Icon(Icons.insights_outlined), label: Text('Overview')),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (v) => setState(() => _mode = v.first),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_officer && _mode == 'overview')
                  SurveyOverview(councils: widget.councils, names: names, meId: widget.me.id)
                else ...[
                if (_officer) ...[
                  Wrap(spacing: 12, runSpacing: 12, children: [
                    Kpi(
                        icon: Icons.poll_outlined,
                        color: Colors.indigo,
                        label: 'Open surveys',
                        value: '${all.where((s) => s.isOpen).length}',
                        sub: 'taking answers now',
                        selected: _filter == 'open',
                        onTap: () => setState(() => _filter = 'open')),
                    Kpi(
                        icon: Icons.how_to_vote_outlined,
                        color: Colors.teal,
                        label: 'Answers',
                        value: '${counts.values.fold<int>(0, (a, c) => a + c.$1)}',
                        sub: 'in all surveys',
                        selected: _filter == 'all',
                        onTap: () => setState(() => _filter = 'all')),
                    Kpi(
                        icon: Icons.groups_outlined,
                        color: Colors.orange.shade800,
                        label: 'Made by reps',
                        value: '${all.where((s) => s.authorId != widget.me.id).length}',
                        sub: 'surveys',
                        newCount: all.where((s) => s.authorId != widget.me.id && s.createdAt.isAfter(weekAgo)).length,
                        selected: false,
                        onTap: () => setState(() => _filter = 'all')),
                  ]),
                  const SizedBox(height: 12),
                ],
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (f, label) in [
                    ('all', 'All'),
                    if (_officer) ('mine', 'Mine'),
                    ('open', 'Open'),
                    ('closed', 'Closed'),
                  ])
                    ChoiceChip(
                      label: Text('$label (${all.where((s) => matches(s, f)).length})'),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                ]),
                const SizedBox(height: 12),
                if (all.isEmpty)
                  EmptyState('No surveys yet. Make one, then share its link or QR code with your classmates.',
                      icon: Icons.poll_outlined, actionLabel: 'New survey', onAction: () => _edit(meetings))
                else if (shown.isEmpty)
                  const EmptyState('Nothing here', icon: Icons.search_off),
                for (final s in shown)
                  _SurveyCard(
                    survey: s,
                    answers: answers(s),
                    lastAnswer: counts[s.id]?.$2,
                    author: s.authorId == widget.me.id ? 'You' : (names[s.authorId] ?? ''),
                    authorId: s.authorId,
                    council: _councilName(s.councilId),
                    meeting: _meetingById(meetings, s.meetingId),
                    onShare: () => showSurveyShare(context, s),
                    onResults: () => _results(s),
                    onEdit: () => _edit(meetings, survey: s, answers: answers(s)),
                    onOpenClose: () async {
                      if (await runAction(context, () => Repo.setSurveyOpen(s.id, !s.isOpen),
                          success: s.isOpen ? 'Survey closed – no more answers' : 'Survey open again')) {
                        _reload();
                      }
                    },
                    onDelete: () async {
                      if (await confirm(context, 'Delete this survey?',
                              '“${s.title}” and all ${answers(s)} answers are deleted.',
                              ok: 'Delete') &&
                          mounted &&
                          await runAction(context, () => Repo.deleteSurvey(s.id), success: 'Survey deleted')) {
                        _reload();
                      }
                    },
                  ),
                ],
                const SizedBox(height: 80),
              ]),
            ),
          );
        },
      );
}

class _SurveyCard extends StatelessWidget {
  final Survey survey;
  final int answers;
  final DateTime? lastAnswer;
  final String author, authorId, council;
  final Meeting? meeting;
  final VoidCallback onShare, onResults, onEdit, onOpenClose, onDelete;
  const _SurveyCard(
      {required this.survey,
      required this.answers,
      required this.lastAnswer,
      required this.author,
      required this.authorId,
      required this.council,
      required this.meeting,
      required this.onShare,
      required this.onResults,
      required this.onEdit,
      required this.onOpenClose,
      required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = survey;
    final c = s.isOpen ? Colors.indigo : Colors.blueGrey;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(border: Border(left: BorderSide(color: c, width: 4))),
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(s.title, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
            StatusChip(s.isOpen ? 'Open' : 'Closed', s.isOpen ? Colors.green.shade700 : Colors.blueGrey),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) {
                if (v == 'edit') onEdit();
                if (v == 'open') onOpenClose();
                if (v == 'delete') onDelete();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Edit'))),
                PopupMenuItem(
                    value: 'open',
                    child: ListTile(
                        leading: Icon(s.isOpen ? Icons.lock_outline : Icons.lock_open_outlined),
                        title: Text(s.isOpen ? 'Close (stop answers)' : 'Open again'))),
                const PopupMenuItem(
                    value: 'delete', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Delete'))),
              ],
            ),
          ]),
          if (s.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 8),
              child: Text(s.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.bodyMedium),
            ),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              UserAvatar(id: authorId, name: author, radius: 10),
              const SizedBox(width: 4),
              Text('$author · ${fmtDate(s.createdAt)}', style: t.textTheme.bodySmall),
            ]),
            if (council.isNotEmpty) _meta(context, Icons.groups_outlined, council),
            if (meeting != null) _meta(context, Icons.event_outlined, '${meeting!.title} · ${fmtDate(meeting!.startsAt)}'),
            if (s.closesOn != null) _meta(context, Icons.timer_outlined, 'closes ${fmtDate(s.closesOn!)}'),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Icon(Icons.how_to_vote_outlined, size: 18, color: c),
            const SizedBox(width: 6),
            Text('$answers answer${answers == 1 ? '' : 's'}',
                style: t.textTheme.titleSmall?.copyWith(color: c, fontWeight: FontWeight.w700)),
            if (lastAnswer != null)
              Text('  · last ${fmtDateTime(lastAnswer!)}', style: t.textTheme.bodySmall),
            const Spacer(),
            TextButton.icon(onPressed: onShare, icon: const Icon(Icons.qr_code_2, size: 18), label: const Text('Share')),
            FilledButton.tonalIcon(
                onPressed: onResults, icon: const Icon(Icons.bar_chart, size: 18), label: const Text('Results')),
          ]),
        ]),
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

/// Link and QR code to give to students
Future<void> showSurveyShare(BuildContext context, Survey s) {
  final link = surveyLink(s.slug);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Share “${s.title}”'),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!s.isOpen)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('This survey is closed – open it again to take answers.',
                  style: TextStyle(color: Colors.orange.shade900)),
            ),
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(12),
            child: QrImageView(data: link, size: 220, backgroundColor: Colors.white),
          ),
          const SizedBox(height: 8),
          const Text('Show the QR code in class, or send the link in Teams. Answers are anonymous.',
              textAlign: TextAlign.center),
          const SizedBox(height: 10),
          SelectableText(link, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
      ),
      actions: [
        TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open')),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: link));
            if (ctx.mounted) showSnack(ctx, 'Link copied');
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy link'),
        ),
      ],
    ),
  );
}

// =====================================================================================
// Make or change a survey
// =====================================================================================
class SurveyEditor extends StatefulWidget {
  final List<Council> councils;
  final List<Meeting> meetings;
  final Survey? survey;
  final int answers; // questions are locked once someone has answered
  const SurveyEditor({super.key, required this.councils, required this.meetings, this.survey, this.answers = 0});
  @override
  State<SurveyEditor> createState() => _SurveyEditorState();
}

class _QDraft {
  String kind;
  final TextEditingController text;
  final TextEditingController options; // one per line
  bool required;
  _QDraft({this.kind = 'choice', String text = '', List<String> options = const [], this.required = true})
      : text = TextEditingController(text: text),
        options = TextEditingController(text: options.join('\n'));
}

class _SurveyEditorState extends State<SurveyEditor> {
  late final _title = TextEditingController(text: widget.survey?.title ?? '');
  late final _desc = TextEditingController(text: widget.survey?.description ?? '');
  late String? _council = widget.survey?.councilId;
  late String? _meeting = widget.survey?.meetingId;
  late DateTime? _closes = widget.survey?.closesOn;
  final _qs = <_QDraft>[];
  bool _loading = true, _saving = false;
  bool get _locked => widget.answers > 0;

  @override
  void initState() {
    super.initState();
    if (widget.survey == null) {
      _qs.add(_QDraft(kind: 'scale', text: 'How satisfied are you with the course?'));
      _qs.add(_QDraft(kind: 'text', text: 'What should be better?', required: false));
      _loading = false;
    } else {
      Repo.surveyQuestions(widget.survey!.id).then((list) {
        if (!mounted) return;
        setState(() {
          _qs.addAll(list.map((q) => _QDraft(kind: q.kind, text: q.text, options: q.options, required: q.required)));
          _loading = false;
        });
      });
    }
  }

  List<String> _opts(_QDraft q) =>
      q.options.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      showSnack(context, 'Give the survey a title');
      return;
    }
    if (_qs.isEmpty) {
      showSnack(context, 'Add at least one question');
      return;
    }
    for (final (i, q) in _qs.indexed) {
      if (q.text.text.trim().isEmpty) {
      showSnack(context, 'Question ${i + 1} has no text');
      return;
    }
      if ((q.kind == 'choice' || q.kind == 'multi') && _opts(q).length < 2) {
        {
      showSnack(context, 'Question ${i + 1} needs at least two choices (one per line)');
      return;
    }
      }
    }
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => Repo.saveSurvey(
        id: widget.survey?.id,
        title: _title.text.trim(),
        description: _desc.text.trim(),
        councilId: _council,
        meetingId: _meeting,
        closesOn: _closes,
        questions: _locked
            ? null
            : [
                for (final q in _qs)
                  SurveyQuestion(
                    kind: q.kind,
                    text: q.text.text.trim(),
                    options: (q.kind == 'choice' || q.kind == 'multi') ? _opts(q) : const [],
                    required: q.required,
                  ),
              ],
      ),
      success: widget.survey == null ? 'Survey made – share its link or QR code' : 'Survey saved',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final councils = [...widget.councils]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final soon = DateTime.now().subtract(const Duration(days: 30));
    final meetings = widget.meetings
        .where((m) => m.startsAt.isAfter(soon) && (_council == null || m.councilId == _council))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    if (_meeting != null && !meetings.any((m) => m.id == _meeting)) _meeting = null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.survey == null ? 'New survey' : 'Edit survey'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
          ),
        ],
      ),
      body: _loading
          ? const SkeletonList()
          : CenteredList(maxWidth: 760, children: [
              TextField(controller: _title, decoration: const InputDecoration(labelText: 'Title *')),
              const SizedBox(height: 10),
              TextField(
                controller: _desc,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: 'Short introduction (optional)',
                    hintText: 'Why you ask and what happens with the answers',
                    alignLabelWithHint: true),
              ),
              const SizedBox(height: 10),
              // optional: which council and meeting it is for
              DropdownMenu<String>(
                initialSelection: _council ?? '',
                expandedInsets: EdgeInsets.zero,
                label: const Text('Council (optional, type to search)'),
                enableFilter: true,
                enableSearch: true,
                requestFocusOnTap: true,
                menuHeight: 320,
                dropdownMenuEntries: [
                  const DropdownMenuEntry(value: '', label: '— none —'),
                  for (final c in councils) DropdownMenuEntry(value: c.id, label: c.name),
                ],
                onSelected: (v) => setState(() => _council = (v == null || v.isEmpty) ? null : v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                key: ValueKey('m$_council'),
                initialValue: _meeting,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'For a meeting (optional)'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('— none —')),
                  for (final m in meetings)
                    DropdownMenuItem<String?>(
                        value: m.id, child: Text('${fmtDate(m.startsAt)} · ${m.title}', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _meeting = v),
              ),
              const SizedBox(height: 10),
              Row(children: [
                const Icon(Icons.timer_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(_closes == null ? 'Open until you close it' : 'Closes after ${fmtDateY(_closes!)}')),
                TextButton(
                  onPressed: () async {
                    final d = await showDatePicker(
                        context: context,
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 365)),
                        initialDate: _closes ?? DateTime.now().add(const Duration(days: 14)));
                    if (d != null) setState(() => _closes = d);
                  },
                  child: Text(_closes == null ? 'Set a closing date' : 'Change'),
                ),
                if (_closes != null) TextButton(onPressed: () => setState(() => _closes = null), child: const Text('Remove')),
              ]),
              const Divider(height: 28),
              Text('Questions', style: t.textTheme.titleMedium),
              if (_locked)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      '${widget.answers} people have answered, so the questions cannot change any more '
                      '(the answers would not match). You can still change the title, introduction and dates.',
                      style: TextStyle(color: Colors.orange.shade900)),
                ),
              const SizedBox(height: 8),
              for (final (i, q) in _qs.indexed) _question(i, q),
              if (!_locked)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final e in surveyKindLabels.entries)
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _qs.add(_QDraft(kind: e.key))),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(e.value),
                    ),
                ]),
              const SizedBox(height: 40),
            ]),
    );
  }

  Widget _question(int i, _QDraft q) {
    final t = Theme.of(context);
    final choices = q.kind == 'choice' || q.kind == 'multi';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(radius: 12, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
            const SizedBox(width: 8),
            Expanded(
              child: _locked
                  ? Text(surveyKindLabels[q.kind] ?? q.kind, style: t.textTheme.labelLarge)
                  : DropdownButton<String>(
                      value: q.kind,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final e in surveyKindLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => q.kind = v ?? q.kind),
                    ),
            ),
            if (!_locked) ...[
              IconButton(
                  tooltip: 'Move up',
                  onPressed: i == 0 ? null : () => setState(() => _qs.insert(i - 1, _qs.removeAt(i))),
                  icon: const Icon(Icons.arrow_upward, size: 18)),
              IconButton(
                  tooltip: 'Move down',
                  onPressed: i == _qs.length - 1 ? null : () => setState(() => _qs.insert(i + 1, _qs.removeAt(i))),
                  icon: const Icon(Icons.arrow_downward, size: 18)),
              IconButton(
                  tooltip: 'Remove',
                  onPressed: () => setState(() => _qs.removeAt(i)),
                  icon: const Icon(Icons.delete_outline, size: 18)),
            ],
          ]),
          TextField(
            controller: q.text,
            enabled: !_locked,
            decoration: const InputDecoration(labelText: 'Question'),
          ),
          if (choices) ...[
            const SizedBox(height: 8),
            TextField(
              controller: q.options,
              enabled: !_locked,
              maxLines: null,
              minLines: 3,
              decoration: const InputDecoration(
                  labelText: 'Choices – one per line', hintText: 'Yes\nNo\nDon\'t know', alignLabelWithHint: true),
            ),
          ],
          if (q.kind == 'scale')
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Students pick 1 (bad) to 5 (very good).', style: t.textTheme.bodySmall),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Must be answered'),
            value: q.required,
            onChanged: _locked ? null : (v) => setState(() => q.required = v),
          ),
        ]),
      ),
    );
  }
}

// =====================================================================================
// Results as a dashboard: click a bar to filter everything, happy / unhappy shares,
// answers per day, common words, marks and pins – and a summary for the meeting
// =====================================================================================
typedef _Slice = ({String qid, Set<String> values, String label});

const _tagLabels = {'problem': 'Problem', 'idea': 'Idea', 'good': 'Good'};
const _tagIcons = {
  'problem': Icons.report_problem_outlined,
  'idea': Icons.lightbulb_outline,
  'good': Icons.thumb_up_alt_outlined,
};
Color _tagColor(String tag) => switch (tag) {
      'problem' => Colors.red.shade700,
      'idea' => Colors.amber.shade800,
      _ => Colors.green.shade700,
    };

bool _answered(Object? v) => v != null && !(v is String && v.trim().isEmpty) && !(v is List && v.isEmpty);

List<num> _ratings(List<SurveyResponse> rs, Iterable<SurveyQuestion> qs) => [
      for (final q in qs.where((q) => q.kind == 'scale'))
        for (final r in rs)
          if (r.answers[q.id] is num) r.answers[q.id] as num
    ];

String _pct(int n, int total) => total == 0 ? '–' : '${(n * 100 / total).round()}%';

/// Words that tell nothing on their own (English and Swedish)
const _stopWords = {
  'the', 'and', 'for', 'are', 'but', 'not', 'you', 'all', 'any', 'can', 'had', 'her', 'was', 'one', 'our',
  'out', 'has', 'have', 'him', 'his', 'how', 'its', 'may', 'new', 'now', 'old', 'see', 'two', 'way', 'who',
  'did', 'get', 'let', 'put', 'say', 'she', 'too', 'use', 'that', 'with', 'this', 'they', 'from', 'what',
  'were', 'when', 'your', 'said', 'each', 'which', 'their', 'will', 'other', 'about', 'many', 'then', 'them',
  'these', 'some', 'would', 'make', 'like', 'into', 'more', 'very', 'also', 'just', 'there', 'been', 'than',
  'should', 'could', 'because', 'much', 'only', 'think', 'really', 'lot', 'well', 'it\'s', 'don', 'dont',
  'och', 'att', 'det', 'som', 'den', 'för', 'med', 'var', 'inte', 'har', 'jag', 'kan', 'till', 'ett', 'men',
  'på', 'av', 'är', 'om', 'så', 'mycket', 'bra', 'vara', 'eller', 'från', 'när', 'vad', 'detta', 'alla',
};

List<(String, int)> _topWords(List<String> texts, {int max = 10}) {
  final counts = <String, int>{};
  final re = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  for (final t in texts) {
    final seen = <String>{};
    for (final m in re.allMatches(t.toLowerCase())) {
      final w = m.group(0)!;
      if (w.length < 3 || _stopWords.contains(w) || RegExp(r'^\d+$').hasMatch(w)) continue;
      if (seen.add(w)) counts[w] = (counts[w] ?? 0) + 1;
    }
  }
  final list = counts.entries.where((e) => e.value >= 2).map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2));
  return list.take(max).toList();
}

class SurveyResultsPage extends StatefulWidget {
  final Survey survey;
  const SurveyResultsPage({super.key, required this.survey});
  @override
  State<SurveyResultsPage> createState() => _SurveyResultsPageState();
}

class _SurveyResultsPageState extends State<SurveyResultsPage> {
  late final Future<(List<SurveyQuestion>, List<SurveyResponse>)> _f = _load();
  Map<String, SurveyMark> _marks = {};
  _Slice? _slice;
  String _view = 'dash'; // dash | meeting

  Survey get survey => widget.survey;

  Future<(List<SurveyQuestion>, List<SurveyResponse>)> _load() async {
    final r = await Future.wait<Object>([
      Repo.surveyQuestions(survey.id),
      Repo.surveyResponses(survey.id),
      Repo.surveyMarks(survey.id).catchError((_) => <SurveyMark>[]),
    ]);
    _marks = {for (final m in r[2] as List<SurveyMark>) m.key: m};
    return (r[0] as List<SurveyQuestion>, r[1] as List<SurveyResponse>);
  }

  bool _inSlice(SurveyResponse r, _Slice s) {
    final v = r.answers[s.qid];
    if (v is List) return v.any((x) => s.values.contains('$x'));
    return v != null && s.values.contains('$v');
  }

  void _setSlice(_Slice? s) => setState(() => _slice = (s != null && _slice?.qid == s.qid && _slice?.label == s.label) ? null : s);

  Future<void> _mark(String responseId, String questionId, {String? tag, required bool pinned}) async {
    final key = '$responseId|$questionId';
    final before = _marks[key];
    setState(() {
      if (tag == null && !pinned) {
        _marks.remove(key);
      } else {
        _marks[key] = SurveyMark(responseId: responseId, questionId: questionId, tag: tag, pinned: pinned);
      }
    });
    try {
      await Repo.setSurveyMark(survey.id, responseId, questionId, tag: tag, pinned: pinned);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (before == null) {
          _marks.remove(key);
        } else {
          _marks[key] = before;
        }
      });
      showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Loader<(List<SurveyQuestion>, List<SurveyResponse>)>(
        future: _f,
        builder: (context, data) {
          final (questions, all) = data;
          final t = Theme.of(context);
          final slice = _slice;
          final rs = slice == null ? all : all.where((r) => _inSlice(r, slice)).toList();
          return CenteredList(maxWidth: 900, children: [
            Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'dash', icon: Icon(Icons.insights_outlined), label: Text('Dashboard')),
                  ButtonSegment(value: 'meeting', icon: Icon(Icons.co_present_outlined), label: Text('For the meeting')),
                ],
                selected: {_view},
                onSelectionChanged: (v) => setState(() => _view = v.first),
              ),
              OutlinedButton.icon(
                onPressed: () => showSurveyShare(context, survey),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Share'),
              ),
              OutlinedButton.icon(
                onPressed: all.isEmpty
                    ? null
                    : () => runAction(context, () => _exportSurvey(survey, questions, all, _marks),
                        success: 'Excel file saved'),
                icon: const Icon(Icons.download),
                label: const Text('Answers (Excel)'),
              ),
            ]),
            const SizedBox(height: 6),
            Text('Answers are anonymous – no names or emails are saved.', style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            if (all.isEmpty)
              const EmptyState('No answers yet. Share the link or QR code with the students.', icon: Icons.hourglass_empty)
            else if (_view == 'meeting')
              _MeetingSummary(survey: survey, questions: questions, responses: all, marks: _marks)
            else ...[
              if (slice != null) _sliceBanner(context, questions, slice, rs.length, all.length),
              _kpis(context, questions, rs, all),
              const SizedBox(height: 12),
              if (all.length >= 2) _AnswersPerDay(responses: rs),
              for (final (i, q) in questions.indexed)
                _QuestionResult(
                  key: ValueKey(q.id),
                  index: i,
                  q: q,
                  responses: rs,
                  slice: slice,
                  onSlice: (values, label) => _setSlice((qid: q.id!, values: values, label: label)),
                  marks: _marks,
                  onMark: (responseId, {String? tag, required bool pinned}) =>
                      _mark(responseId, q.id!, tag: tag, pinned: pinned),
                ),
            ],
            const SizedBox(height: 40),
          ]);
        },
      );

  Widget _sliceBanner(BuildContext context, List<SurveyQuestion> qs, _Slice s, int shown, int total) {
    final t = Theme.of(context);
    final i = qs.indexWhere((q) => q.id == s.qid);
    return Card(
      color: t.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Icon(Icons.filter_alt, color: t.colorScheme.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(TextSpan(children: [
              const TextSpan(text: 'Showing only students who answered '),
              TextSpan(text: '“${s.label}”', style: const TextStyle(fontWeight: FontWeight.bold)),
              TextSpan(text: ' in question ${i + 1} – $shown of $total answers. Everything below is filtered.'),
            ])),
          ),
          TextButton.icon(
              onPressed: () => _setSlice(null), icon: const Icon(Icons.close), label: const Text('Show all')),
        ]),
      ),
    );
  }

  Widget _kpis(BuildContext context, List<SurveyQuestion> qs, List<SurveyResponse> rs, List<SurveyResponse> all) {
    final complete = rs.where((r) => qs.every((q) => _answered(r.answers[q.id]))).length;
    final ratings = _ratings(rs, qs);
    final happy = ratings.where((x) => x >= 4).length;
    final unhappy = ratings.where((x) => x <= 2).length;
    final avg = ratings.isEmpty ? null : ratings.fold<num>(0, (a, b) => a + b) / ratings.length;
    return Wrap(spacing: 12, runSpacing: 12, children: [
      Kpi(
          icon: Icons.how_to_vote_outlined,
          color: Colors.indigo,
          label: 'Answers',
          value: '${rs.length}',
          sub: _slice != null ? 'of ${all.length} (filtered)' : 'last ${fmtDateTime(all.last.createdAt)}'),
      Kpi(
          icon: Icons.task_alt,
          color: Colors.teal,
          label: 'Answered everything',
          value: _pct(complete, rs.length),
          sub: '$complete of ${rs.length} students'),
      if (ratings.isNotEmpty) ...[
        Kpi(
            icon: Icons.star_rounded,
            color: Colors.amber.shade800,
            label: 'Average rating',
            value: '${avg!.toStringAsFixed(1)} / 5',
            sub: 'all ${ratings.length} ratings'),
        Kpi(
            icon: Icons.sentiment_satisfied_alt,
            color: Colors.green.shade700,
            label: 'Happy (4–5)',
            value: _pct(happy, ratings.length),
            sub: '$happy ratings'),
        Kpi(
            icon: Icons.sentiment_dissatisfied,
            color: Colors.red.shade700,
            label: 'Unhappy (1–2)',
            value: _pct(unhappy, ratings.length),
            sub: '$unhappy ratings'),
      ],
      Kpi(
          icon: survey.isOpen ? Icons.lock_open_outlined : Icons.lock_outline,
          color: survey.isOpen ? Colors.green.shade700 : Colors.blueGrey,
          label: 'Status',
          value: survey.isOpen ? 'Open' : 'Closed',
          sub: survey.closesOn == null ? 'no closing date' : 'closes ${fmtDate(survey.closesOn!)}'),
    ]);
  }
}

/// Answers per day as small bars
class _AnswersPerDay extends StatelessWidget {
  final List<SurveyResponse> responses;
  const _AnswersPerDay({required this.responses});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (responses.isEmpty) return const SizedBox.shrink();
    DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
    final perDay = <DateTime, int>{};
    for (final r in responses) {
      final d = day(r.createdAt.toLocal());
      perDay[d] = (perDay[d] ?? 0) + 1;
    }
    var first = perDay.keys.reduce((a, b) => a.isBefore(b) ? a : b);
    final last = perDay.keys.reduce((a, b) => a.isAfter(b) ? a : b);
    if (last.difference(first).inDays > 29) first = last.subtract(const Duration(days: 29));
    final days = [for (var d = first; !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) d];
    final most = days.map((d) => perDay[d] ?? 0).fold<int>(1, (a, b) => a > b ? a : b);
    final best = days.reduce((a, b) => (perDay[a] ?? 0) >= (perDay[b] ?? 0) ? a : b);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Answers per day', style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text('Most answers on ${fmtDate(best)} (${perDay[best]}). Few new answers? Share the link again.',
              style: t.textTheme.bodySmall),
          const SizedBox(height: 10),
          SizedBox(
            height: 90,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final d in days)
                Expanded(
                  child: Tooltip(
                    message: '${fmtDate(d)}: ${perDay[d] ?? 0}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        if ((perDay[d] ?? 0) > 0)
                          Text('${perDay[d]}', style: t.textTheme.labelSmall, maxLines: 1, overflow: TextOverflow.clip),
                        Container(
                          height: 4 + 62 * (perDay[d] ?? 0) / most,
                          decoration: BoxDecoration(
                            color: (perDay[d] ?? 0) == 0 ? t.colorScheme.surfaceContainerHighest : t.colorScheme.primary,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Text(fmtDate(days.first), style: t.textTheme.labelSmall),
            const Spacer(),
            if (days.length > 1) Text(fmtDate(days.last), style: t.textTheme.labelSmall),
          ]),
        ]),
      ),
    );
  }
}

class _QuestionResult extends StatefulWidget {
  final int index;
  final SurveyQuestion q;
  final List<SurveyResponse> responses;
  final _Slice? slice;
  final void Function(Set<String> values, String label) onSlice;
  final Map<String, SurveyMark> marks;
  final Future<void> Function(String responseId, {String? tag, required bool pinned}) onMark;
  const _QuestionResult(
      {super.key,
      required this.index,
      required this.q,
      required this.responses,
      required this.slice,
      required this.onSlice,
      required this.marks,
      required this.onMark});
  @override
  State<_QuestionResult> createState() => _QuestionResultState();
}

class _QuestionResultState extends State<_QuestionResult> {
  bool _allText = false;
  String _tag = 'all'; // all | problem | idea | good | pinned
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _selected(String label) => widget.slice?.qid == widget.q.id && widget.slice?.label == label;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final q = widget.q;
    final values = [
      for (final r in widget.responses)
        if (_answered(r.answers[q.id])) r.answers[q.id]
    ];
    final body = q.kind == 'text' ? _texts(context) : _choices(context, values);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.index + 1}. ${q.text}', style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text(
              '${surveyKindLabels[q.kind]} · ${values.length} answered'
              '${q.kind == 'text' ? '' : ' · click a bar to see only those students'}',
              style: t.textTheme.bodySmall),
          const SizedBox(height: 10),
          body,
        ]),
      ),
    );
  }

  Widget _choices(BuildContext context, List<Object?> values) {
    final t = Theme.of(context);
    final q = widget.q;
    final labels = q.kind == 'scale' ? ['1', '2', '3', '4', '5'] : q.options;
    final counts = {for (final l in labels) l: 0};
    for (final v in values) {
      final list = v is List ? v.map((e) => '$e') : ['$v'];
      for (final x in list) {
        if (counts.containsKey(x)) counts[x] = counts[x]! + 1;
      }
    }
    final total = q.kind == 'multi' ? values.length : counts.values.fold<int>(0, (a, b) => a + b);
    final avg = q.kind == 'scale' && values.isNotEmpty
        ? values.map((v) => (v as num).toDouble()).reduce((a, b) => a + b) / values.length
        : null;
    final happy = (counts['4'] ?? 0) + (counts['5'] ?? 0);
    final mid = counts['3'] ?? 0;
    final unhappy = (counts['1'] ?? 0) + (counts['2'] ?? 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (avg != null) ...[
        Row(children: [
          Text(avg.toStringAsFixed(1), style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(width: 6),
          Text('of 5 on average', style: t.textTheme.bodyMedium),
          const SizedBox(width: 8),
          for (var s = 1; s <= 5; s++)
            Icon(s <= avg.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                color: Colors.amber.shade700, size: 22),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final (label, vals, n, color, icon) in [
            ('Unhappy 1–2', {'1', '2'}, unhappy, Colors.red.shade700, Icons.sentiment_dissatisfied),
            ('Neutral 3', {'3'}, mid, Colors.blueGrey, Icons.sentiment_neutral),
            ('Happy 4–5', {'4', '5'}, happy, Colors.green.shade700, Icons.sentiment_satisfied_alt),
          ])
            FilterChip(
              avatar: Icon(icon, size: 18, color: color),
              label: Text('$label · ${_pct(n, total)}'),
              selected: _selected(label),
              onSelected: n == 0 && !_selected(label) ? null : (_) => widget.onSlice(vals, label),
            ),
        ]),
        const SizedBox(height: 8),
      ],
      for (final l in labels)
        _bar(context, q.kind == 'scale' ? '$l ★' : l, counts[l]!, total,
            onTap: counts[l] == 0 && !_selected(q.kind == 'scale' ? '$l ★' : l)
                ? null
                : () => widget.onSlice({l}, q.kind == 'scale' ? '$l ★' : l)),
    ]);
  }

  Widget _texts(BuildContext context) {
    final t = Theme.of(context);
    final q = widget.q;
    final entries = [
      for (final r in widget.responses.reversed)
        if (_answered(r.answers[q.id])) (r.id, '${r.answers[q.id]}')
    ];
    SurveyMark? markOf(String rid) => widget.marks['$rid|${q.id}'];
    int countTag(String tag) =>
        entries.where((e) => tag == 'pinned' ? (markOf(e.$1)?.pinned ?? false) : markOf(e.$1)?.tag == tag).length;
    final words = _topWords(entries.map((e) => e.$2).toList());
    final search = _search.text.trim().toLowerCase();
    final shownAll = entries.where((e) {
      if (search.isNotEmpty && !e.$2.toLowerCase().contains(search)) return false;
      final m = markOf(e.$1);
      return switch (_tag) {
        'pinned' => m?.pinned ?? false,
        'all' => true,
        _ => m?.tag == _tag,
      };
    }).toList();
    final show = _allText ? shownAll : shownAll.take(6).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (entries.isEmpty) Text('No written answers yet', style: t.textTheme.bodySmall),
      if (words.isNotEmpty) ...[
        Text('Words that come up most – click one to see those answers', style: t.textTheme.labelMedium),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (w, n) in words)
            FilterChip(
              label: Text('$w  $n'),
              selected: search == w,
              onSelected: (_) => setState(() => _search.text = search == w ? '' : w),
            ),
        ]),
        const SizedBox(height: 10),
      ],
      if (entries.length > 3) ...[
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            hintText: 'Search in the answers',
            border: const OutlineInputBorder(),
            suffixIcon: search.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _search.clear())),
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (entries.isNotEmpty) ...[
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (key, label, icon) in [
            ('all', 'All ${entries.length}', null),
            ('problem', 'Problems ${countTag('problem')}', _tagIcons['problem']),
            ('idea', 'Ideas ${countTag('idea')}', _tagIcons['idea']),
            ('good', 'Good ${countTag('good')}', _tagIcons['good']),
            ('pinned', 'Pinned ${countTag('pinned')}', Icons.push_pin_outlined),
          ])
            ChoiceChip(
              avatar: icon == null ? null : Icon(icon, size: 16),
              label: Text(label),
              selected: _tag == key,
              onSelected: (_) => setState(() => _tag = key),
            ),
        ]),
        const SizedBox(height: 4),
        Text('Mark each answer as a problem, an idea or good – and pin the ones to bring to the meeting.',
            style: t.textTheme.bodySmall),
        const SizedBox(height: 8),
      ],
      if (entries.isNotEmpty && shownAll.isEmpty) Text('No answers match', style: t.textTheme.bodySmall),
      for (final (rid, text) in show) _answer(context, rid, text, markOf(rid), search),
      if (shownAll.length > 6)
        TextButton(
            onPressed: () => setState(() => _allText = !_allText),
            child: Text(_allText ? 'Show fewer' : 'Show all ${shownAll.length}')),
    ]);
  }

  Widget _answer(BuildContext context, String rid, String text, SurveyMark? m, String search) {
    final t = Theme.of(context);
    final tag = m?.tag;
    final pinned = m?.pinned ?? false;
    final color = tag == null ? null : _tagColor(tag);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 4, 2, 4),
      decoration: BoxDecoration(
        color: (color ?? t.colorScheme.surfaceContainerHigh).withValues(alpha: color == null ? 0.6 : 0.08),
        borderRadius: BorderRadius.circular(10),
        border: color == null ? null : Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SelectableText.rich(_highlight(text, search, t)),
          ),
        ),
        if (tag != null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: StatusChip(_tagLabels[tag]!, color!),
          ),
        PopupMenuButton<String>(
          tooltip: 'Mark as…',
          icon: Icon(tag == null ? Icons.label_outline : _tagIcons[tag], color: color, size: 20),
          onSelected: (v) => widget.onMark(rid, tag: v == 'none' ? null : v, pinned: pinned),
          itemBuilder: (_) => [
            for (final k in ['problem', 'idea', 'good'])
              CheckedPopupMenuItem(
                value: k,
                checked: tag == k,
                child: Row(children: [
                  Icon(_tagIcons[k], size: 18, color: _tagColor(k)),
                  const SizedBox(width: 8),
                  Text(_tagLabels[k]!),
                ]),
              ),
            if (tag != null) const PopupMenuItem(value: 'none', child: Text('No mark')),
          ],
        ),
        IconButton(
          tooltip: pinned ? 'Unpin' : 'Pin for the meeting',
          icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined,
              size: 20, color: pinned ? t.colorScheme.primary : null),
          onPressed: () => widget.onMark(rid, tag: tag, pinned: !pinned),
        ),
      ]),
    );
  }

  TextSpan _highlight(String text, String search, ThemeData t) {
    final lower = text.toLowerCase();
    if (search.isEmpty || lower.length != text.length) return TextSpan(text: text);
    final spans = <TextSpan>[];
    var i = 0;
    while (true) {
      final j = lower.indexOf(search, i);
      if (j < 0) break;
      spans.add(TextSpan(text: text.substring(i, j)));
      spans.add(TextSpan(
          text: text.substring(j, j + search.length),
          style: TextStyle(backgroundColor: Colors.amber.withValues(alpha: 0.4), fontWeight: FontWeight.w600)));
      i = j + search.length;
    }
    spans.add(TextSpan(text: text.substring(i)));
    return TextSpan(children: spans);
  }

  Widget _bar(BuildContext context, String label, int n, int total, {VoidCallback? onTap}) {
    final t = Theme.of(context);
    final share = total == 0 ? 0.0 : n / total;
    final selected = _selected(label);
    final dim = widget.slice?.qid == widget.q.id && !selected;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
        decoration: selected
            ? BoxDecoration(color: t.colorScheme.primaryContainer, borderRadius: BorderRadius.circular(6))
            : null,
        child: Opacity(
          opacity: dim ? 0.45 : 1,
          child: Row(children: [
            SizedBox(width: 150, child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: share),
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => LinearProgressIndicator(
                      value: v, minHeight: 16, backgroundColor: t.colorScheme.surfaceContainerHighest),
                ),
              ),
            ),
            SizedBox(
                width: 80,
                child:
                    Text('  $n · ${(share * 100).round()}%', style: t.textTheme.bodySmall, textAlign: TextAlign.right)),
          ]),
        ),
      ),
    );
  }
}

/// One page to show (or paste) at the meeting: the numbers, and the answers you pinned
class _MeetingSummary extends StatelessWidget {
  final Survey survey;
  final List<SurveyQuestion> questions;
  final List<SurveyResponse> responses;
  final Map<String, SurveyMark> marks;
  const _MeetingSummary(
      {required this.survey, required this.questions, required this.responses, required this.marks});

  List<(SurveyQuestion, String)> _lines() {
    final out = <(SurveyQuestion, String)>[];
    for (final q in questions) {
      final vals = [
        for (final r in responses)
          if (_answered(r.answers[q.id])) r.answers[q.id]
      ];
      if (q.kind == 'scale') {
        if (vals.isEmpty) continue;
        final nums = vals.map((v) => (v as num).toDouble()).toList();
        final avg = nums.reduce((a, b) => a + b) / nums.length;
        out.add((
          q,
          '${avg.toStringAsFixed(1)} of 5 · happy (4–5) ${_pct(nums.where((x) => x >= 4).length, nums.length)}'
              ' · unhappy (1–2) ${_pct(nums.where((x) => x <= 2).length, nums.length)}'
        ));
      } else if (q.kind == 'choice' || q.kind == 'multi') {
        if (vals.isEmpty) continue;
        final counts = <String, int>{};
        for (final v in vals) {
          for (final x in (v is List ? v.map((e) => '$e') : ['$v'])) {
            counts[x] = (counts[x] ?? 0) + 1;
          }
        }
        final top = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        out.add((q, top.take(3).map((e) => '${e.key} ${_pct(e.value, vals.length)}').join(' · ')));
      }
    }
    return out;
  }

  List<String> _pinned(SurveyQuestion q) => [
        for (final r in responses)
          if (marks['${r.id}|${q.id}']?.pinned ?? false) '${r.answers[q.id]}'
      ];

  Map<String, int> _tagCounts(SurveyQuestion q) {
    final c = <String, int>{};
    for (final r in responses) {
      final tag = marks['${r.id}|${q.id}']?.tag;
      if (tag != null) c[tag] = (c[tag] ?? 0) + 1;
    }
    return c;
  }

  String _plainText() {
    final b = StringBuffer()
      ..writeln(survey.title)
      ..writeln('${responses.length} answers · ${fmtDate(responses.first.createdAt)}–${fmtDate(responses.last.createdAt)}')
      ..writeln();
    for (final (q, line) in _lines()) {
      b
        ..writeln('${questions.indexOf(q) + 1}. ${q.text}')
        ..writeln('   $line');
    }
    for (final q in questions.where((q) => q.kind == 'text')) {
      final pins = _pinned(q);
      final tags = _tagCounts(q);
      if (pins.isEmpty && tags.isEmpty) continue;
      b
        ..writeln()
        ..writeln('${questions.indexOf(q) + 1}. ${q.text}');
      if (tags.isNotEmpty) {
        b.writeln('   ${tags.entries.map((e) => '${e.value} ${_tagLabels[e.key]!.toLowerCase()}').join(' · ')}');
      }
      for (final p in pins) {
        b.writeln('   – “$p”');
      }
    }
    return b.toString();
  }

  Widget _content(BuildContext context, {bool big = false}) {
    final t = Theme.of(context);
    final textQs = questions.where((q) => q.kind == 'text').toList();
    final anyPins = textQs.any((q) => _pinned(q).isNotEmpty);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(survey.title, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      Text(
          '${responses.length} answers · ${fmtDate(responses.first.createdAt)} – ${fmtDate(responses.last.createdAt)} · anonymous',
          style: t.textTheme.bodyMedium),
      const Divider(height: 28),
      for (final (q, line) in _lines())
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${questions.indexOf(q) + 1}. ${q.text}', style: t.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(line, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: t.colorScheme.primary)),
          ]),
        ),
      for (final q in textQs) ...[
        if (_pinned(q).isNotEmpty || _tagCounts(q).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${questions.indexOf(q) + 1}. ${q.text}', style: t.textTheme.titleSmall),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final e in _tagCounts(q).entries) StatusChip('${e.value} ${_tagLabels[e.key]}', _tagColor(e.key)),
              ]),
              for (final p in _pinned(q))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: t.colorScheme.surfaceContainerHigh.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border(left: BorderSide(color: t.colorScheme.primary, width: 4)),
                  ),
                  child: Text('“$p”', style: t.textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
                ),
            ]),
          ),
      ],
      if (textQs.isNotEmpty && !anyPins && !big)
        Text('Tip: pin answers (📌) in the Dashboard and they show up here as quotes.',
            style: t.textTheme.bodySmall),
    ]);
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 10, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _plainText()));
              if (context.mounted) showSnack(context, 'Copied – paste it in the agenda, Teams or an email');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy as text'),
          ),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                fullscreenDialog: true,
                builder: (ctx) => Scaffold(
                  appBar: AppBar(title: const Text('Survey results')),
                  body: MediaQuery(
                    data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.3)),
                    child: CenteredList(maxWidth: 1000, children: [_content(ctx, big: true)]),
                  ),
                ),
              ),
            ),
            icon: const Icon(Icons.fullscreen),
            label: const Text('Show on screen'),
          ),
        ]),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(20), child: _content(context))),
      ]);
}

Future<void> _exportSurvey(Survey s, List<SurveyQuestion> questions, List<SurveyResponse> responses,
    [Map<String, SurveyMark> marks = const {}]) async {
  final excel = xl.Excel.createExcel();
  final first = excel.getDefaultSheet();
  final sheet = excel['Answers'];
  void put(int row, int col, Object v) {
    if (v is String && v.isEmpty) return;
    sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row)).value =
        v is int ? xl.IntCellValue(v) : xl.TextCellValue('$v');
  }

  put(0, 0, 'Answered');
  for (final (i, q) in questions.indexed) {
    put(0, i + 1, q.text);
  }
  for (final (r, resp) in responses.indexed) {
    put(r + 1, 0, fmtDateTime(resp.createdAt));
    for (final (i, q) in questions.indexed) {
      final v = resp.answers[q.id];
      if (v == null) continue;
      put(r + 1, i + 1, v is List ? v.join(', ') : (v is num ? v.toInt() : '$v'));
    }
  }
  sheet.setColumnWidth(0, 18);
  for (var i = 0; i < questions.length; i++) {
    sheet.setColumnWidth(i + 1, 32);
  }
  if (marks.isNotEmpty) {
    final m = excel['Marked answers'];
    void putM(int row, int col, String v) =>
        m.cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row)).value = xl.TextCellValue(v);
    putM(0, 0, 'Question');
    putM(0, 1, 'Answer');
    putM(0, 2, 'Mark');
    putM(0, 3, 'Pinned');
    var row = 1;
    for (final q in questions) {
      for (final r in responses) {
        final mk = marks['${r.id}|${q.id}'];
        if (mk == null) continue;
        putM(row, 0, q.text);
        putM(row, 1, '${r.answers[q.id] ?? ''}');
        putM(row, 2, mk.tag == null ? '' : _tagLabels[mk.tag]!);
        putM(row, 3, mk.pinned ? 'Yes' : '');
        row++;
      }
    }
    m.setColumnWidth(0, 40);
    m.setColumnWidth(1, 60);
    m.setColumnWidth(2, 12);
  }
  excel.setDefaultSheet('Answers');
  if (first != null && first != 'Answers') excel.delete(first);
  final bytes = excel.encode();
  if (bytes == null) throw Exception('Could not create the Excel file');
  final name = s.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
  await saveBytes('Survey_$name.xlsx', bytes, extension: 'xlsx', title: 'Save answers');
}

// =====================================================================================
// The public answer page (web): https://…/?s=<code> – no account needed
// =====================================================================================
class PublicSurveyPage extends StatefulWidget {
  final String slug;
  const PublicSurveyPage({super.key, required this.slug});
  @override
  State<PublicSurveyPage> createState() => _PublicSurveyPageState();
}

class _PublicSurveyPageState extends State<PublicSurveyPage> {
  late final Future<Map<String, dynamic>?> _f = Repo.publicSurvey(widget.slug);
  final _answers = <String, dynamic>{};
  final _texts = <String, TextEditingController>{};
  bool _sending = false, _done = false;
  String? _error;

  Future<void> _send(List<Map<String, dynamic>> questions) async {
    for (final q in questions) {
      final id = q['id'] as String;
      if (q['kind'] == 'text') _answers[id] = _texts[id]?.text.trim() ?? '';
      final v = _answers[id];
      final empty = v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty);
      if ((q['required'] ?? true) == true && empty) {
        setState(() => _error = 'Please answer: ${q['text']}');
        return;
      }
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await Repo.submitSurvey(widget.slug, _answers);
      if (mounted) setState(() => _done = true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _f,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final d = s.data;
          Widget page(List<Widget> children) => CenteredList(maxWidth: 680, children: [
                Row(children: [
                  Image.asset('assets/logo.png', height: 36, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  const SizedBox(width: 10),
                  Text('MDSU – student survey', style: t.textTheme.titleMedium),
                ]),
                const SizedBox(height: 16),
                ...children,
              ]);
          if (d == null) {
            return page([const EmptyState('This survey does not exist (check the link).', icon: Icons.link_off)]);
          }
          if (_done) {
            return page([
              const SizedBox(height: 40),
              Icon(Icons.check_circle, color: Colors.green.shade600, size: 72),
              const SizedBox(height: 12),
              Text('Thank you!', textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
              const SizedBox(height: 6),
              const Text('Your answers were sent to your student representative.', textAlign: TextAlign.center),
            ]);
          }
          if (d['open'] != true) {
            return page([
              Text(d['title'] as String, style: t.textTheme.headlineSmall),
              const SizedBox(height: 12),
              const EmptyState('This survey is closed and takes no more answers.', icon: Icons.lock_outline),
            ]);
          }
          final questions = ((d['questions'] as List?) ?? const []).cast<Map<String, dynamic>>();
          return page([
            Text(d['title'] as String, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            if ((d['description'] as String? ?? '').isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(d['description'] as String, style: t.textTheme.bodyLarge),
            ],
            const SizedBox(height: 6),
            Row(children: [
              Icon(Icons.lock_outline, size: 16, color: t.colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Anonymous – no name or email is saved.', style: t.textTheme.bodySmall),
              ),
            ]),
            const SizedBox(height: 16),
            for (final (i, q) in questions.indexed) _ask(i, q),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: t.colorScheme.error)),
              ),
            FilledButton(
              onPressed: _sending ? null : () => _send(questions),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Send answers'),
              ),
            ),
            const SizedBox(height: 40),
          ]);
        },
      ),
    );
  }

  Widget _ask(int i, Map<String, dynamic> q) {
    final t = Theme.of(context);
    final id = q['id'] as String;
    final kind = q['kind'] as String;
    final options = ((q['options'] as List?) ?? const []).map((e) => '$e').toList();
    final required = (q['required'] ?? true) == true;
    Widget input;
    switch (kind) {
      case 'choice':
        input = Column(children: [
          for (final o in options)
            RadioListTile<String>(
              value: o,
              groupValue: _answers[id] as String?,
              title: Text(o),
              dense: true,
              contentPadding: EdgeInsets.zero,
              onChanged: (v) => setState(() => _answers[id] = v),
            ),
        ]);
      case 'multi':
        final chosen = ((_answers[id] as List?) ?? <String>[]).cast<String>();
        input = Column(children: [
          for (final o in options)
            CheckboxListTile(
              value: chosen.contains(o),
              title: Text(o),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: (v) => setState(() {
                final next = [...chosen];
                v == true ? next.add(o) : next.remove(o);
                _answers[id] = next;
              }),
            ),
        ]);
      case 'scale':
        final v = _answers[id] as int?;
        input = Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Bad', style: t.textTheme.bodySmall),
          for (var n = 1; n <= 5; n++)
            ChoiceChip(label: Text('$n'), selected: v == n, onSelected: (_) => setState(() => _answers[id] = n)),
          Text('Very good', style: t.textTheme.bodySmall),
        ]);
      default:
        input = TextField(
          controller: _texts.putIfAbsent(id, () => TextEditingController()),
          maxLines: 4,
          maxLength: 2000,
          decoration: const InputDecoration(hintText: 'Your answer', counterText: ''),
        );
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${i + 1}. ${q['text']}'),
            if (required) TextSpan(text: ' *', style: TextStyle(color: Colors.red.shade700)),
          ]), style: t.textTheme.titleSmall),
          if (kind == 'multi') Text('Pick all that fit', style: t.textTheme.bodySmall),
          const SizedBox(height: 8),
          input,
        ]),
      ),
    );
  }
}

// =====================================================================================
// Overview for the Head of Education: all surveys together – per council, per rep,
// and whether the ratings go up or down from one survey to the next
// =====================================================================================
class SurveyOverview extends StatefulWidget {
  final List<Council> councils;
  final Map<String, String> names;
  final String meId;
  const SurveyOverview({super.key, required this.councils, required this.names, required this.meId});
  @override
  State<SurveyOverview> createState() => _SurveyOverviewState();
}

class _Group {
  final String label;
  final List<SurveyStats> surveys = [];
  _Group(this.label);
  int get answers => surveys.fold(0, (a, s) => a + s.answers);
  int get ratings => surveys.fold(0, (a, s) => a + s.ratings);
  int get happy => surveys.fold(0, (a, s) => a + s.happy);
  int get unhappy => surveys.fold(0, (a, s) => a + s.unhappy);
  double? get avg {
    final n = ratings;
    if (n == 0) return null;
    return surveys.fold<double>(0, (a, s) => a + (s.ratingAvg ?? 0) * s.ratings) / n;
  }
}

class _SurveyOverviewState extends State<SurveyOverview> {
  late final Future<List<SurveyStats>> _f = Repo.surveyDashboard();

  String _councilName(String? id) {
    for (final c in widget.councils) {
      if (c.id == id) return c.name;
    }
    return 'No council';
  }

  @override
  Widget build(BuildContext context) => Loader<List<SurveyStats>>(
        future: _f,
        builder: (context, all) {
          final t = Theme.of(context);
          if (all.isEmpty) {
            return const EmptyState('No surveys yet – the overview fills up when you or the reps make some.',
                icon: Icons.insights_outlined);
          }
          final total = _Group('All')..surveys.addAll(all);
          final byCouncil = <String, _Group>{};
          for (final s in all) {
            byCouncil.putIfAbsent(s.councilId ?? '-', () => _Group(_councilName(s.councilId))).surveys.add(s);
          }
          final byRep = <String, _Group>{};
          for (final s in all) {
            byRep
                .putIfAbsent(s.authorId,
                    () => _Group(s.authorId == widget.meId ? 'You' : (widget.names[s.authorId] ?? 'Someone')))
                .surveys
                .add(s);
          }
          // the same council (or the same title) asked more than once → is it getting better?
          final series = <String, _Group>{};
          for (final s in all.where((s) => s.ratingAvg != null)) {
            final key = s.councilId ?? 't:${s.title.trim().toLowerCase()}';
            series.putIfAbsent(key, () => _Group(s.councilId == null ? s.title : _councilName(s.councilId))).surveys.add(s);
          }
          final trends = series.values.where((g) => g.surveys.length >= 2).toList();
          for (final g in trends) {
            g.surveys.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          }
          final councils = byCouncil.values.toList()..sort((a, b) => b.answers.compareTo(a.answers));
          final reps = byRep.values.toList()..sort((a, b) => b.surveys.length.compareTo(a.surveys.length));
          final worst = councils.where((g) => g.avg != null).toList()..sort((a, b) => a.avg!.compareTo(b.avg!));

          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              Kpi(
                  icon: Icons.poll_outlined,
                  color: Colors.indigo,
                  label: 'Surveys',
                  value: '${all.length}',
                  sub: '${byRep.length} people made them'),
              Kpi(
                  icon: Icons.how_to_vote_outlined,
                  color: Colors.teal,
                  label: 'Answers',
                  value: '${total.answers}',
                  sub: 'about ${(total.answers / all.length).round()} per survey'),
              if (total.avg != null) ...[
                Kpi(
                    icon: Icons.star_rounded,
                    color: Colors.amber.shade800,
                    label: 'Average rating',
                    value: '${total.avg!.toStringAsFixed(1)} / 5',
                    sub: 'all ${total.ratings} ratings'),
                Kpi(
                    icon: Icons.sentiment_satisfied_alt,
                    color: Colors.green.shade700,
                    label: 'Happy (4–5)',
                    value: _pct(total.happy, total.ratings),
                    sub: 'unhappy ${_pct(total.unhappy, total.ratings)}'),
              ],
            ]),
            if (worst.length >= 2 && worst.first.avg! < 3.5) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.red.shade50,
                child: ListTile(
                  leading: Icon(Icons.priority_high, color: Colors.red.shade700),
                  title: Text('Lowest ratings: ${worst.first.label} – ${worst.first.avg!.toStringAsFixed(1)} of 5'),
                  subtitle: Text('${_pct(worst.first.unhappy, worst.first.ratings)} of the ratings were 1 or 2. '
                      'Worth a look before the next meeting.'),
                ),
              ),
            ],
            SectionTitle('By council'),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (final g in councils) _groupRow(context, g),
                ]),
              ),
            ),
            if (trends.isNotEmpty) ...[
              SectionTitle('Getting better or worse?'),
              Text('Councils (or surveys with the same title) that were asked more than once – the average rating each time.',
                  style: t.textTheme.bodySmall),
              const SizedBox(height: 6),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final g in trends) _trendRow(context, g),
                  ]),
                ),
              ),
            ] else ...[
              SectionTitle('Getting better or worse?'),
              Text('Ask the same council again next semester (or use the same title) and you see here whether '
                  'the ratings go up or down.', style: t.textTheme.bodySmall),
            ],
            SectionTitle('By person'),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (final g in reps)
                    ListTile(
                      dense: true,
                      leading: UserAvatar(
                          id: g.surveys.first.authorId, name: g.label == 'You' ? '' : g.label, radius: 14),
                      title: Text(g.label),
                      subtitle: Text('${g.surveys.length} survey${g.surveys.length == 1 ? '' : 's'} · '
                          '${g.answers} answers · last ${fmtDate(g.surveys.map((s) => s.createdAt).reduce((a, b) => a.isAfter(b) ? a : b))}'),
                      trailing: g.avg == null ? null : _stars(context, g.avg!),
                    ),
                ]),
              ),
            ),
          ]);
        },
      );

  Widget _stars(BuildContext context, double avg) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.star_rounded, color: Colors.amber.shade700, size: 18),
        const SizedBox(width: 2),
        Text(avg.toStringAsFixed(1), style: Theme.of(context).textTheme.titleSmall),
      ]);

  Widget _groupRow(BuildContext context, _Group g) {
    final t = Theme.of(context);
    final r = g.ratings;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(children: [
        Expanded(
          flex: 3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(g.label, style: t.textTheme.titleSmall),
            Text('${g.surveys.length} survey${g.surveys.length == 1 ? '' : 's'} · ${g.answers} answers',
                style: t.textTheme.bodySmall),
          ]),
        ),
        SizedBox(width: 60, child: g.avg == null ? const SizedBox() : _stars(context, g.avg!)),
        Expanded(
          flex: 3,
          child: r == 0
              ? Text('no ratings', style: t.textTheme.bodySmall)
              : Tooltip(
                  message: 'unhappy ${_pct(g.unhappy, r)} · neutral ${_pct(r - g.happy - g.unhappy, r)} · '
                      'happy ${_pct(g.happy, r)}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 14,
                      child: Row(children: [
                        if (g.unhappy > 0) Expanded(flex: g.unhappy, child: Container(color: Colors.red.shade400)),
                        if (r - g.happy - g.unhappy > 0)
                          Expanded(flex: r - g.happy - g.unhappy, child: Container(color: Colors.blueGrey.shade200)),
                        if (g.happy > 0) Expanded(flex: g.happy, child: Container(color: Colors.green.shade500)),
                      ]),
                    ),
                  ),
                ),
        ),
        SizedBox(
            width: 70,
            child: Text(r == 0 ? '' : '${_pct(g.happy, r)} 😊',
                textAlign: TextAlign.right, style: t.textTheme.bodySmall)),
      ]),
    );
  }

  Widget _trendRow(BuildContext context, _Group g) {
    final t = Theme.of(context);
    final first = g.surveys.first.ratingAvg!;
    final last = g.surveys.last.ratingAvg!;
    final diff = last - first;
    final (icon, color, word) = diff > 0.15
        ? (Icons.trending_up, Colors.green.shade700, 'better')
        : diff < -0.15
            ? (Icons.trending_down, Colors.red.shade700, 'worse')
            : (Icons.trending_flat, Colors.blueGrey, 'about the same');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${g.label} – $word (${diff >= 0 ? '+' : ''}${diff.toStringAsFixed(1)})',
                style: t.textTheme.titleSmall?.copyWith(color: color)),
            const SizedBox(height: 2),
            Wrap(spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final (i, s) in g.surveys.indexed) ...[
                if (i > 0) Icon(Icons.arrow_forward, size: 14, color: t.colorScheme.onSurfaceVariant),
                Tooltip(
                  message: s.title,
                  child: Text('${fmtDateY(s.createdAt)}: ${s.ratingAvg!.toStringAsFixed(1)}',
                      style: t.textTheme.bodySmall),
                ),
              ],
            ]),
          ]),
        ),
      ]),
    );
  }
}
