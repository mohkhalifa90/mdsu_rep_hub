import 'package:excel/excel.dart' hide Border, TextSpan;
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
// Results: bars for choices, average for ratings, the written answers – and Excel
// =====================================================================================
class SurveyResultsPage extends StatelessWidget {
  final Survey survey;
  const SurveyResultsPage({super.key, required this.survey});

  Future<(List<SurveyQuestion>, List<SurveyResponse>)> _load() async =>
      (await Repo.surveyQuestions(survey.id), await Repo.surveyResponses(survey.id));

  @override
  Widget build(BuildContext context) => Loader<(List<SurveyQuestion>, List<SurveyResponse>)>(
        future: _load(),
        builder: (context, data) {
          final (questions, responses) = data;
          final t = Theme.of(context);
          return CenteredList(maxWidth: 860, children: [
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Kpi(
                  icon: Icons.how_to_vote_outlined,
                  color: Colors.indigo,
                  label: 'Answers',
                  value: '${responses.length}',
                  sub: responses.isEmpty ? 'none yet' : 'last ${fmtDateTime(responses.last.createdAt)}'),
              Kpi(
                  icon: survey.isOpen ? Icons.lock_open_outlined : Icons.lock_outline,
                  color: survey.isOpen ? Colors.green.shade700 : Colors.blueGrey,
                  label: 'Status',
                  value: survey.isOpen ? 'Open' : 'Closed',
                  sub: survey.closesOn == null ? 'no closing date' : 'closes ${fmtDate(survey.closesOn!)}'),
              OutlinedButton.icon(
                onPressed: () => showSurveyShare(context, survey),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Share'),
              ),
              FilledButton.icon(
                onPressed: responses.isEmpty
                    ? null
                    : () => runAction(context, () => _exportSurvey(survey, questions, responses),
                        success: 'Excel file saved'),
                icon: const Icon(Icons.download),
                label: const Text('Answers (Excel)'),
              ),
            ]),
            const SizedBox(height: 8),
            Text('Answers are anonymous – no names or emails are saved.', style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            if (responses.isEmpty)
              const EmptyState('No answers yet. Share the link or QR code with the students.',
                  icon: Icons.hourglass_empty),
            for (final (i, q) in questions.indexed) _QuestionResult(index: i, q: q, responses: responses),
            const SizedBox(height: 40),
          ]);
        },
      );
}

class _QuestionResult extends StatefulWidget {
  final int index;
  final SurveyQuestion q;
  final List<SurveyResponse> responses;
  const _QuestionResult({required this.index, required this.q, required this.responses});
  @override
  State<_QuestionResult> createState() => _QuestionResultState();
}

class _QuestionResultState extends State<_QuestionResult> {
  bool _allText = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final q = widget.q;
    final values = [
      for (final r in widget.responses)
        if (r.answers[q.id] != null) r.answers[q.id]
    ];
    Widget body;
    if (q.kind == 'choice' || q.kind == 'multi' || q.kind == 'scale') {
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
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (avg != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Text(avg.toStringAsFixed(1), style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(width: 6),
              Text('of 5 on average', style: t.textTheme.bodyMedium),
              const SizedBox(width: 8),
              for (var s = 1; s <= 5; s++)
                Icon(s <= avg.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                    color: Colors.amber.shade700, size: 22),
            ]),
          ),
        for (final l in labels) _bar(context, q.kind == 'scale' ? '$l ★' : l, counts[l]!, total),
      ]);
    } else {
      final texts = values.map((v) => '$v').where((v) => v.trim().isNotEmpty).toList().reversed.toList();
      final show = _allText ? texts : texts.take(5).toList();
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (texts.isEmpty) Text('No written answers yet', style: t.textTheme.bodySmall),
        for (final x in show)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerHigh.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10)),
            child: SelectableText(x),
          ),
        if (texts.length > 5)
          TextButton(
              onPressed: () => setState(() => _allText = !_allText),
              child: Text(_allText ? 'Show fewer' : 'Show all ${texts.length}')),
      ]);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.index + 1}. ${q.text}', style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text('${surveyKindLabels[q.kind]} · ${values.length} answered', style: t.textTheme.bodySmall),
          const SizedBox(height: 10),
          body,
        ]),
      ),
    );
  }

  Widget _bar(BuildContext context, String label, int n, int total) {
    final t = Theme.of(context);
    final share = total == 0 ? 0.0 : n / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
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
            child: Text('  $n · ${(share * 100).round()}%', style: t.textTheme.bodySmall, textAlign: TextAlign.right)),
      ]),
    );
  }
}

Future<void> _exportSurvey(Survey s, List<SurveyQuestion> questions, List<SurveyResponse> responses) async {
  final excel = Excel.createExcel();
  final first = excel.getDefaultSheet();
  final sheet = excel['Answers'];
  void put(int row, int col, Object v) {
    if (v is String && v.isEmpty) return;
    sheet.cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row)).value =
        v is int ? IntCellValue(v) : TextCellValue('$v');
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
