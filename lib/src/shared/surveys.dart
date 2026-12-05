import 'package:excel/excel.dart' as xl;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

// ---------- the numbers behind the meeting page and the Excel summary ----------
String _shortQ(String text, [int max = 70]) {
  final t = text.replaceFirst(RegExp(r'^\s*\d+[.)]\s*'), '').trim();
  return t.length <= max ? t : '${t.substring(0, max - 1).trimRight()}…';
}

class _RatingStat {
  final SurveyQuestion q;
  final int number;
  final int n, unhappy, neutral, happy;
  final double avg;
  const _RatingStat(this.q, this.number, this.n, this.unhappy, this.neutral, this.happy, this.avg);
}

class _ChoiceStat {
  final SurveyQuestion q;
  final int number;
  final int answered;
  final List<(String, int)> counts; // most picked first
  const _ChoiceStat(this.q, this.number, this.answered, this.counts);
}

class _TextStat {
  final SurveyQuestion q;
  final int number;
  final int answered;
  final Map<String, int> tags;
  final List<String> pinned;
  const _TextStat(this.q, this.number, this.answered, this.tags, this.pinned);
}

/// A finding in one sentence; level: bad | good | info
typedef _Finding = ({String level, String text});

class _Analysis {
  final List<SurveyQuestion> questions;
  final List<SurveyResponse> responses;
  final List<_RatingStat> ratings = [];
  final List<_ChoiceStat> choices = [];
  final List<_TextStat> texts = [];
  int allRatings = 0, allHappy = 0, allUnhappy = 0;
  double? avg;

  _Analysis(this.questions, this.responses, Map<String, SurveyMark> marks) {
    var sum = 0.0;
    for (final (i, q) in questions.indexed) {
      final vals = [
        for (final r in responses)
          if (_answered(r.answers[q.id])) r.answers[q.id]
      ];
      if (q.kind == 'scale') {
        if (vals.isEmpty) continue;
        final nums = vals.map((v) => (v as num).toInt()).toList();
        final unhappy = nums.where((x) => x <= 2).length;
        final happy = nums.where((x) => x >= 4).length;
        final s = nums.fold<int>(0, (a, b) => a + b);
        ratings.add(_RatingStat(q, i + 1, nums.length, unhappy, nums.length - unhappy - happy, happy, s / nums.length));
        allRatings += nums.length;
        allHappy += happy;
        allUnhappy += unhappy;
        sum += s;
      } else if (q.kind == 'choice' || q.kind == 'multi') {
        final counts = {for (final o in q.options) o: 0};
        for (final v in vals) {
          for (final x in (v is List ? v.map((e) => '$e') : ['$v'])) {
            if (counts.containsKey(x)) counts[x] = counts[x]! + 1;
          }
        }
        final list = counts.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
        choices.add(_ChoiceStat(q, i + 1, vals.length, list));
      } else {
        final tags = <String, int>{};
        final pinned = <String>[];
        for (final r in responses) {
          final m = marks['${r.id}|${q.id}'];
          if (m == null) continue;
          if (m.tag != null) tags[m.tag!] = (tags[m.tag!] ?? 0) + 1;
          if (m.pinned && _answered(r.answers[q.id])) pinned.add('${r.answers[q.id]}');
        }
        texts.add(_TextStat(q, i + 1, vals.length, tags, pinned));
      }
    }
    if (allRatings > 0) avg = sum / allRatings;
  }

  int get complete => responses.where((r) => questions.every((q) => _answered(r.answers[q.id]))).length;
  int tagTotal(String tag) => texts.fold(0, (a, t) => a + (t.tags[tag] ?? 0));

  List<_RatingStat> get ratingsWorstFirst => [...ratings]..sort((a, b) => a.avg.compareTo(b.avg));

  List<_Finding> findings() {
    final out = <_Finding>[];
    if (allRatings > 0) {
      final happyShare = allHappy / allRatings, unhappyShare = allUnhappy / allRatings;
      if (unhappyShare >= 0.3) {
        out.add((level: 'bad', text: 'Many students are unhappy: ${_pct(allUnhappy, allRatings)} of all ratings were 1 or 2.'));
      } else if (happyShare >= 0.7) {
        out.add((level: 'good', text: 'Most students are happy: ${_pct(allHappy, allRatings)} of all ratings were 4 or 5.'));
      } else {
        out.add((level: 'info', text: 'Mixed picture: ${_pct(allHappy, allRatings)} happy (4–5), ${_pct(allUnhappy, allRatings)} unhappy (1–2).'));
      }
      final sorted = ratingsWorstFirst;
      final worst = sorted.first;
      if (worst.avg < 3.5) {
        out.add((
          level: 'bad',
          text: 'Weakest point: “${_shortQ(worst.q.text)}” – ${worst.avg.toStringAsFixed(1)} of 5, '
              '${_pct(worst.unhappy, worst.n)} unhappy.'
        ));
      }
      if (sorted.length >= 2 && sorted.last.avg >= 3.5 && sorted.last.avg > worst.avg) {
        final best = sorted.last;
        out.add((
          level: 'good',
          text: 'Strongest point: “${_shortQ(best.q.text)}” – ${best.avg.toStringAsFixed(1)} of 5.'
        ));
      }
    }
    for (final c in choices.where((c) => c.q.kind == 'choice' && c.answered > 0 && c.counts.isNotEmpty)) {
      final (top, n) = c.counts.first;
      if (n * 2 > c.answered) {
        out.add((level: 'info', text: '“${_shortQ(c.q.text, 50)}”: most answered $top (${_pct(n, c.answered)}).'));
      }
    }
    final problems = tagTotal('problem'), ideas = tagTotal('idea');
    if (problems > 0) {
      final most = [...texts]..sort((a, b) => (b.tags['problem'] ?? 0).compareTo(a.tags['problem'] ?? 0));
      out.add((
        level: 'bad',
        text: '$problems problem${problems == 1 ? '' : 's'} raised in the written answers'
            '${texts.length > 1 ? ' – most in “${_shortQ(most.first.q.text, 50)}”' : ''}.'
      ));
    }
    if (ideas > 0) out.add((level: 'good', text: '$ideas idea${ideas == 1 ? '' : 's'} from students to discuss.'));
    if (responses.length < 10) {
      out.add((level: 'info', text: 'Only ${responses.length} answer${responses.length == 1 ? '' : 's'} – read the numbers with care.'));
    }
    return out;
  }
}

Color _ratingColor(double avg) =>
    avg >= 4 ? Colors.green.shade700 : (avg >= 3 ? Colors.amber.shade800 : Colors.red.shade700);

const _chartColors = [
  Color(0xFF1E88E5),
  Color(0xFFFB8C00),
  Color(0xFF43A047),
  Color(0xFF8E24AA),
  Color(0xFFE53935),
  Color(0xFF00ACC1),
  Color(0xFF6D4C41),
  Color(0xFF757575),
];

/// One page for the meeting: big numbers, findings in plain words, simple charts, the pinned quotes
class _MeetingSummary extends StatelessWidget {
  final Survey survey;
  final List<SurveyQuestion> questions;
  final List<SurveyResponse> responses;
  final Map<String, SurveyMark> marks;
  _MeetingSummary({required this.survey, required this.questions, required this.responses, required this.marks});

  final GlobalKey _shot = GlobalKey();

  /// The summary as a PNG – to paste in PowerPoint, an email or the agenda
  Future<void> _savePicture() async {
    final boundary = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) throw Exception('Could not make the picture');
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (data == null) throw Exception('Could not make the picture');
    final name = survey.title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    await saveBytes('Survey_$name.png', data.buffer.asUint8List(), extension: 'png', title: 'Save picture');
  }

  String _dates() => '${fmtDate(responses.first.createdAt)} – ${fmtDate(responses.last.createdAt)}';

  String _plainText(_Analysis a) {
    final b = StringBuffer()
      ..writeln(survey.title)
      ..writeln('${responses.length} answers · ${_dates()} · anonymous');
    if (a.avg != null) {
      b.writeln('Average rating ${a.avg!.toStringAsFixed(1)} of 5 · happy ${_pct(a.allHappy, a.allRatings)} · '
          'unhappy ${_pct(a.allUnhappy, a.allRatings)}');
    }
    final f = a.findings();
    if (f.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Key findings');
      for (final x in f) {
        b.writeln('${x.level == 'bad' ? '⚠' : x.level == 'good' ? '✓' : '•'} ${x.text}');
      }
    }
    if (a.ratings.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Ratings (worst first)');
      for (final r in a.ratingsWorstFirst) {
        b.writeln('• ${_shortQ(r.q.text)}: ${r.avg.toStringAsFixed(1)} of 5 '
            '(happy ${_pct(r.happy, r.n)}, unhappy ${_pct(r.unhappy, r.n)})');
      }
    }
    for (final c in a.choices.where((c) => c.answered > 0)) {
      b
        ..writeln()
        ..writeln(_shortQ(c.q.text))
        ..writeln('   ${c.counts.where((e) => e.$2 > 0).map((e) => '${e.$1} ${_pct(e.$2, c.answered)}').join(' · ')}');
    }
    for (final t in a.texts.where((t) => t.pinned.isNotEmpty || t.tags.isNotEmpty)) {
      b
        ..writeln()
        ..writeln(_shortQ(t.q.text));
      if (t.tags.isNotEmpty) {
        b.writeln('   ${t.tags.entries.map((e) => '${e.value} ${_tagLabels[e.key]!.toLowerCase()}').join(' · ')}');
      }
      for (final p in t.pinned) {
        b.writeln('   – “$p”');
      }
    }
    return b.toString();
  }

  Widget _content(BuildContext context, _Analysis a) {
    final t = Theme.of(context);
    final findings = a.findings();
    Widget section(String title, IconData icon) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: Row(children: [
            Icon(icon, size: 20, color: t.colorScheme.primary),
            const SizedBox(width: 8),
            Text(title, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(survey.title, style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
      Text('${responses.length} answers · ${_dates()} · anonymous', style: t.textTheme.bodyMedium),
      const SizedBox(height: 16),
      // big numbers
      Wrap(spacing: 12, runSpacing: 12, children: [
        _tile(context, '${responses.length}', 'answers', Icons.how_to_vote_outlined, Colors.indigo),
        if (a.avg != null) ...[
          _tile(context, a.avg!.toStringAsFixed(1), 'average of 5', Icons.star_rounded, _ratingColor(a.avg!)),
          _tile(context, _pct(a.allHappy, a.allRatings), 'happy (4–5)', Icons.sentiment_satisfied_alt,
              Colors.green.shade700),
          _tile(context, _pct(a.allUnhappy, a.allRatings), 'unhappy (1–2)', Icons.sentiment_dissatisfied,
              Colors.red.shade700),
        ],
        if (a.tagTotal('problem') > 0)
          _tile(context, '${a.tagTotal('problem')}', 'problems raised', Icons.report_problem_outlined,
              Colors.red.shade700),
        if (a.tagTotal('idea') > 0)
          _tile(context, '${a.tagTotal('idea')}', 'ideas', Icons.lightbulb_outline, Colors.amber.shade800),
      ]),
      if (findings.isNotEmpty) ...[
        section('Key findings', Icons.flag_outlined),
        for (final f in findings) _finding(context, f),
      ],
      if (a.ratings.isNotEmpty) ...[
        section('Ratings at a glance – worst first', Icons.bar_chart),
        _legend(context),
        const SizedBox(height: 8),
        for (final r in a.ratingsWorstFirst) _ratingRow(context, r),
      ],
      if (a.choices.any((c) => c.answered > 0)) ...[
        section('Who answered and what they chose', Icons.pie_chart_outline),
        Wrap(spacing: 16, runSpacing: 16, children: [
          for (final c in a.choices.where((c) => c.answered > 0)) _choiceCard(context, c),
        ]),
      ],
      if (a.texts.any((x) => x.pinned.isNotEmpty || x.tags.isNotEmpty)) ...[
        section('In the students’ own words', Icons.format_quote),
        for (final x in a.texts.where((x) => x.pinned.isNotEmpty || x.tags.isNotEmpty)) _textBlock(context, x),
      ] else if (a.texts.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Text('Tip: in the Dashboard, mark written answers (problem / idea / good) and pin (📌) the best ones '
              '– they show up here as quotes.', style: t.textTheme.bodySmall),
        ),
    ]);
  }

  Widget _tile(BuildContext context, String value, String label, IconData icon, Color color) {
    final t = Theme.of(context);
    return Container(
      width: 150,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 6),
        Text(value, style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, color: color)),
        Text(label, style: t.textTheme.bodySmall),
      ]),
    );
  }

  Widget _finding(BuildContext context, _Finding f) {
    final (icon, color) = switch (f.level) {
      'bad' => (Icons.warning_amber_rounded, Colors.red.shade700),
      'good' => (Icons.check_circle_outline, Colors.green.shade700),
      _ => (Icons.info_outline, Colors.blueGrey),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(f.text, style: Theme.of(context).textTheme.bodyLarge)),
      ]),
    );
  }

  Widget _legend(BuildContext context) {
    final t = Theme.of(context);
    Widget dot(Color c, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 4),
          Text(label, style: t.textTheme.bodySmall),
        ]);
    return Wrap(spacing: 14, children: [
      dot(Colors.red.shade400, 'Unhappy (1–2)'),
      dot(Colors.blueGrey.shade200, 'Neutral (3)'),
      dot(Colors.green.shade500, 'Happy (4–5)'),
    ]);
  }

  Widget _ratingRow(BuildContext context, _RatingStat r) {
    final t = Theme.of(context);
    final color = _ratingColor(r.avg);
    Widget part(int n, Color c) => n == 0
        ? const SizedBox.shrink()
        : Expanded(
            flex: n,
            child: Container(
              color: c,
              alignment: Alignment.center,
              child: Text(_pct(n, r.n),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_shortQ(r.q.text, 90), style: t.textTheme.bodyMedium)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.star_rounded, color: Colors.white, size: 16),
              const SizedBox(width: 2),
              Text(r.avg.toStringAsFixed(1),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            ]),
          ),
        ]),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 22,
            child: Row(children: [
              part(r.unhappy, Colors.red.shade400),
              part(r.neutral, Colors.blueGrey.shade300),
              part(r.happy, Colors.green.shade500),
            ]),
          ),
        ),
        Text('${r.n} rating${r.n == 1 ? '' : 's'}', style: t.textTheme.labelSmall),
      ]),
    );
  }

  Widget _choiceCard(BuildContext context, _ChoiceStat c) {
    final t = Theme.of(context);
    final shown = c.counts.where((e) => e.$2 > 0).toList();
    final donut = c.q.kind == 'choice' && shown.length <= _chartColors.length;
    final most = shown.isEmpty ? 1 : shown.first.$2;
    return Container(
      width: 400,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.colorScheme.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_shortQ(c.q.text, 80), style: t.textTheme.titleSmall),
        Text('${c.answered} answered${c.q.kind == 'multi' ? ' · several choices allowed' : ''}',
            style: t.textTheme.labelSmall),
        const SizedBox(height: 10),
        if (donut)
          Row(children: [
            SizedBox(
              width: 120,
              height: 120,
              child: CustomPaint(
                painter: _DonutPainter([for (final e in shown) e.$2.toDouble()], _chartColors),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_pct(shown.first.$2, c.answered),
                        style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: _chartColors[0])),
                    SizedBox(
                      width: 70,
                      child: Text(shown.first.$1,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.labelSmall),
                    ),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (i, e) in shown.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Container(
                          width: 12,
                          height: 12,
                          decoration:
                              BoxDecoration(color: _chartColors[i], borderRadius: BorderRadius.circular(3))),
                      const SizedBox(width: 6),
                      Expanded(child: Text(e.$1, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      Text(_pct(e.$2, c.answered), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
              ]),
            ),
          ])
        else
          for (final (i, e) in shown.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                SizedBox(width: 120, child: Text(e.$1, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: e.$2 / most,
                      child: Container(
                        height: 16,
                        decoration: BoxDecoration(
                            color: _chartColors[i % _chartColors.length], borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                    width: 48,
                    child: Text(_pct(e.$2, c.answered),
                        textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700))),
              ]),
            ),
      ]),
    );
  }

  Widget _textBlock(BuildContext context, _TextStat x) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_shortQ(x.q.text, 100), style: t.textTheme.titleSmall),
        const SizedBox(height: 6),
        if (x.tags.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final k in ['problem', 'idea', 'good'])
              if ((x.tags[k] ?? 0) > 0)
                Chip(
                  avatar: Icon(_tagIcons[k], size: 16, color: _tagColor(k)),
                  label: Text('${x.tags[k]} ${_tagLabels[k]!.toLowerCase()}${x.tags[k] == 1 ? '' : 's'}'),
                  side: BorderSide(color: _tagColor(k).withValues(alpha: 0.4)),
                  backgroundColor: _tagColor(k).withValues(alpha: 0.07),
                  visualDensity: VisualDensity.compact,
                ),
          ]),
        for (final p in x.pinned)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerHigh.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: t.colorScheme.primary, width: 4)),
            ),
            child: Text('“$p”', style: t.textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = _Analysis(questions, responses, marks);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 10, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _plainText(a)));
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
                  data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.25)),
                  child: CenteredList(maxWidth: 1100, children: [_content(ctx, a)]),
                ),
              ),
            ),
          ),
          icon: const Icon(Icons.fullscreen),
          label: const Text('Show on screen'),
        ),
        OutlinedButton.icon(
          onPressed: () => runAction(context, _savePicture, success: 'Picture saved – paste it in PowerPoint or an email'),
          icon: const Icon(Icons.image_outlined),
          label: const Text('Save as picture'),
        ),
      ]),
      const SizedBox(height: 12),
      RepaintBoundary(
        key: _shot,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _content(context, a),
            const SizedBox(height: 16),
            Text('MDSU · made with MDSU Rep Hub', style: Theme.of(context).textTheme.labelSmall),
          ]),
        ),
      ),
    ]);
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  _DonutPainter(this.values, this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;
    const stroke = 18.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    var start = -1.5707963267948966; // top
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * 6.283185307179586;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = colors[i % colors.length];
      canvas.drawArc(rect, start, sweep - (values.length > 1 ? 0.03 : 0), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.values != values;
}

// ---------- Excel: a summary sheet that reads like the meeting page ----------
Future<void> _exportSurvey(Survey s, List<SurveyQuestion> questions, List<SurveyResponse> responses,
    [Map<String, SurveyMark> marks = const {}]) async {
  final a = _Analysis(questions, responses, marks);
  final excel = xl.Excel.createExcel();
  final first = excel.getDefaultSheet();

  xl.ExcelColor hex(String argb) => xl.ExcelColor.fromHexString(argb);
  const red = 'FFC62828', amber = 'FFEF6C00', green = 'FF2E7D32', grey = 'FF607D8B', blue = 'FF1565C0';
  const redBg = 'FFFDECEA', amberBg = 'FFFFF3E0', greenBg = 'FFE8F5E9', greyBg = 'FFECEFF1', blueBg = 'FFE3F2FD';
  String avgColor(double v) => v >= 4 ? green : (v >= 3 ? amber : red);
  String avgBg(double v) => v >= 4 ? greenBg : (v >= 3 ? amberBg : redBg);
  String bar(int n, int total, [int width = 20]) => total == 0 ? '' : '█' * ((n * width / total).round());

  // ---- Summary ----
  final sum = excel['Summary'];
  void put(int row, int col, Object? v,
      {bool bold = false, int? size, String? color, String? bg, bool italic = false, bool wrap = false}) {
    if (v == null || (v is String && v.isEmpty)) return;
    final c = sum.cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row));
    c.value = v is int
        ? xl.IntCellValue(v)
        : v is double
            ? xl.DoubleCellValue(double.parse(v.toStringAsFixed(1)))
            : xl.TextCellValue('$v');
    c.cellStyle = xl.CellStyle(
      bold: bold,
      italic: italic,
      fontSize: size,
      fontColorHex: color == null ? xl.ExcelColor.black : hex(color),
      backgroundColorHex: bg == null ? xl.ExcelColor.none : hex(bg),
      textWrapping: wrap ? xl.TextWrapping.WrapText : null,
      verticalAlign: xl.VerticalAlign.Center,
    );
  }

  var row = 0;
  put(row++, 0, s.title, bold: true, size: 18, color: blue);
  put(row++, 0, '${responses.length} answers · ${fmtDate(responses.first.createdAt)} – '
      '${fmtDate(responses.last.createdAt)} · anonymous', color: grey, italic: true);
  row++;

  // big numbers: label row + value row
  final tiles = <(String, Object, String, String)>[
    ('Answers', responses.length, blue, blueBg),
    if (a.avg != null) ('Average (of 5)', a.avg!, avgColor(a.avg!), avgBg(a.avg!)),
    if (a.avg != null) ('Happy (4–5)', _pct(a.allHappy, a.allRatings), green, greenBg),
    if (a.avg != null) ('Unhappy (1–2)', _pct(a.allUnhappy, a.allRatings), red, redBg),
    if (a.tagTotal('problem') > 0) ('Problems raised', a.tagTotal('problem'), red, redBg),
    if (a.tagTotal('idea') > 0) ('Ideas', a.tagTotal('idea'), amber, amberBg),
  ];
  for (final (i, (label, value, color, bg)) in tiles.indexed) {
    put(row, i, label, color: grey, bg: bg, bold: true);
    put(row + 1, i, value, size: 20, bold: true, color: color, bg: bg);
  }
  sum.setRowHeight(row + 1, 34);
  row += 3;

  final findings = a.findings();
  if (findings.isNotEmpty) {
    put(row++, 0, 'Key findings', bold: true, size: 14, color: blue);
    for (final f in findings) {
      final (mark, color, bg) = switch (f.level) {
        'bad' => ('⚠', red, redBg),
        'good' => ('✓', green, greenBg),
        _ => ('•', grey, greyBg),
      };
      put(row, 0, '$mark ${f.text}', color: color, bg: bg);
      for (var c = 1; c < 6; c++) {
        put(row, c, ' ', bg: bg);
      }
      row++;
    }
    row++;
  }

  if (a.ratings.isNotEmpty) {
    put(row++, 0, 'Ratings – worst first', bold: true, size: 14, color: blue);
    for (final (i, h) in ['Question', 'Average', 'Unhappy 1–2', 'Neutral 3', 'Happy 4–5', 'Answers', 'Happy share']
        .indexed) {
      put(row, i, h, bold: true, bg: greyBg);
    }
    row++;
    for (final r in a.ratingsWorstFirst) {
      put(row, 0, _shortQ(r.q.text, 90), wrap: true);
      put(row, 1, r.avg, bold: true, color: avgColor(r.avg), bg: avgBg(r.avg));
      put(row, 2, _pct(r.unhappy, r.n), color: red);
      put(row, 3, _pct(r.neutral, r.n), color: grey);
      put(row, 4, _pct(r.happy, r.n), color: green);
      put(row, 5, r.n);
      put(row, 6, bar(r.happy, r.n), color: green);
      row++;
    }
    row++;
  }

  for (final c in a.choices.where((c) => c.answered > 0)) {
    put(row++, 0, _shortQ(c.q.text, 90), bold: true, size: 12, color: blue);
    for (final (i, h) in ['Answer', 'Count', 'Share', '', '', '', 'Chart'].indexed) {
      if (h.isNotEmpty) put(row, i, h, bold: true, bg: greyBg);
    }
    row++;
    for (final (i, e) in c.counts.indexed) {
      put(row, 0, e.$1, bold: i == 0 && e.$2 > 0);
      put(row, 1, e.$2);
      put(row, 2, _pct(e.$2, c.answered), bold: i == 0 && e.$2 > 0);
      put(row, 6, bar(e.$2, c.answered), color: blue);
      row++;
    }
    row++;
  }

  final quoted = a.texts.where((x) => x.pinned.isNotEmpty || x.tags.isNotEmpty).toList();
  if (quoted.isNotEmpty) {
    put(row++, 0, 'In the students’ own words', bold: true, size: 14, color: blue);
    for (final x in quoted) {
      put(row++, 0, _shortQ(x.q.text, 90), bold: true);
      if (x.tags.isNotEmpty) {
        put(row++, 0,
            ['problem', 'idea', 'good'].where((k) => (x.tags[k] ?? 0) > 0).map((k) => '${x.tags[k]} ${_tagLabels[k]!.toLowerCase()}').join(' · '),
            color: grey);
      }
      for (final p in x.pinned) {
        put(row++, 0, '“$p”', italic: true, wrap: true);
      }
      row++;
    }
  }
  sum.setColumnWidth(0, 60);
  for (var c = 1; c <= 5; c++) {
    sum.setColumnWidth(c, 16);
  }
  sum.setColumnWidth(6, 26);

  // ---- All answers ----
  final sheet = excel['Answers'];
  void cell(int r, int col, Object v, {bool bold = false}) {
    if (v is String && v.isEmpty) return;
    final c = sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
    c.value = v is int ? xl.IntCellValue(v) : xl.TextCellValue('$v');
    if (bold) c.cellStyle = xl.CellStyle(bold: true, backgroundColorHex: hex(greyBg));
  }

  cell(0, 0, 'Answered', bold: true);
  for (final (i, q) in questions.indexed) {
    cell(0, i + 1, q.text, bold: true);
  }
  for (final (r, resp) in responses.indexed) {
    cell(r + 1, 0, fmtDateTime(resp.createdAt));
    for (final (i, q) in questions.indexed) {
      final v = resp.answers[q.id];
      if (v == null) continue;
      cell(r + 1, i + 1, v is List ? v.join(', ') : (v is num ? v.toInt() : '$v'));
    }
  }
  sheet.setColumnWidth(0, 18);
  for (var i = 0; i < questions.length; i++) {
    sheet.setColumnWidth(i + 1, 32);
  }

  // ---- Marked answers ----
  if (marks.isNotEmpty) {
    final m = excel['Marked answers'];
    void putM(int r, int col, String v, {String? color, bool bold = false}) {
      if (v.isEmpty) return;
      final c = m.cell(xl.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: r));
      c.value = xl.TextCellValue(v);
      if (color != null || bold) {
        c.cellStyle = xl.CellStyle(
          bold: bold,
          fontColorHex: color == null ? xl.ExcelColor.black : hex(color),
          backgroundColorHex: bold ? hex(greyBg) : xl.ExcelColor.none,
        );
      }
    }

    for (final (i, h) in ['Question', 'Answer', 'Mark', 'Pinned'].indexed) {
      putM(0, i, h, bold: true);
    }
    var r = 1;
    for (final q in questions) {
      for (final resp in responses) {
        final mk = marks['${resp.id}|${q.id}'];
        if (mk == null) continue;
        putM(r, 0, _shortQ(q.text, 90));
        putM(r, 1, '${resp.answers[q.id] ?? ''}');
        if (mk.tag != null) {
          putM(r, 2, _tagLabels[mk.tag]!,
              color: mk.tag == 'problem' ? red : (mk.tag == 'idea' ? amber : green));
        }
        putM(r, 3, mk.pinned ? '📌 Yes' : '');
        r++;
      }
    }
    m.setColumnWidth(0, 45);
    m.setColumnWidth(1, 70);
    m.setColumnWidth(2, 12);
    m.setColumnWidth(3, 10);
  }

  excel.setDefaultSheet('Summary');
  if (first != null && first != 'Summary') excel.delete(first);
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
