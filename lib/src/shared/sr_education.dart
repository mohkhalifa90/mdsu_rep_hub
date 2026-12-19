import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../data/repo.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

// =====================================================================================
// SR education: the handbook (PDF) and the SR quiz.
// Reps read the handbook and take the quiz in the app; 80 % or more marks the quiz as passed for the
// semester (no time report can be sent before that). The Head of Education uploads the handbook,
// edits the questions and sees who has passed.
// =====================================================================================

/// Opens the handbook PDF, at a page if given (browsers' PDF viewers understand #page=N)
Future<void> openHandbook(BuildContext context, {int? page}) async {
  final h = await Repo.handbook();
  if (h.url == null) {
    if (context.mounted) showSnack(context, 'The handbook has not been uploaded yet – ask the Head of Education');
    return;
  }
  final url = page == null ? h.url! : '${h.url!}#page=$page';
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

Widget _handbookLink(BuildContext context, int? page, {String? section, String label = 'Read in the handbook'}) =>
    TextButton.icon(
      onPressed: () => openHandbook(context, page: page),
      icon: const Icon(Icons.menu_book_outlined, size: 18),
      label: Text(section != null ? '$label · section $section' : (page == null ? label : '$label · p. $page')),
    );

// ---------------------------------------------------------------- rep: handbook & quiz
class _Fact {
  final IconData icon;
  final String title, body;
  final String section; // handbook section – the page comes from the sections table
  const _Fact(this.icon, this.title, this.body, this.section);
}

const _facts = [
  _Fact(Icons.payments_outlined, 'Pay',
      '130 SEK per hour, counted as 65 SEK per started half hour – only while you are a union member.', '11'),
  _Fact(Icons.task_alt, 'Counts as work',
      'Gathering input, class visits, council and SIEC meetings, preparation, education-related Teams and email.', '11.1'),
  _Fact(Icons.block, 'Does not count',
      'Chats not about education, travel time without active work, association meetings not about student influence.',
      '11.2'),
  _Fact(Icons.description_outlined, 'Send with your report',
      'Your meeting notes or other material that shows the work you did.', '11'),
  _Fact(Icons.event_note_outlined, 'Before meetings',
      'Ask students for input. Read the agenda and documents. Answer the invite even if you cannot come.', '9.1'),
  _Fact(Icons.edit_note, 'After meetings',
      'Go through your notes, read the protocol, report back to your classmates and log your time.', '9.3'),
  _Fact(Icons.groups_outlined, 'SIEC', 'First Monday of each month (not January, July or August). Fill in the form before.',
      '8'),
  _Fact(Icons.schedule_send_outlined, 'Deadline',
      'Send your time report by the semester deadline. Late reports are paid at the end of next semester.', '5.2'),
  _Fact(Icons.support_agent_outlined, 'Who to contact',
      'Head of Education: utbildning@mdsu.se · Student ombud: studentombud@mdsu.se · Study environment: studiemiljo@mdsu.se',
      '14'),
  _Fact(Icons.logout, 'Leaving the position',
      'Email utbildning@mdsu.se with your reason and the date. Ask for your certificate there too.', '13'),
  _Fact(Icons.quiz_outlined, 'Quiz',
      'Take the quiz at the start of each semester and score at least 80 %. You can try as many times as you need.', '15'),
];

/// More → Handbook & quiz
class HandbookPage extends StatefulWidget {
  final Profile me;
  final VoidCallback? onChanged; // e.g. reload after the quiz was passed
  const HandbookPage({super.key, required this.me, this.onChanged});
  @override
  State<HandbookPage> createState() => _HandbookPageState();
}

class _HandbookPageState extends State<HandbookPage> {
  late Future<HandbookInfo> _f = Repo.handbook();
  late bool _passed = widget.me.quizPassed;

  Future<void> _quiz() async {
    final passed = await openQuiz(context);
    if (passed == true && mounted) {
      setState(() {
        _passed = true;
        _f = Repo.handbook();
      });
      widget.onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Loader<HandbookInfo>(
      future: _f,
      builder: (context, h) => CenteredList(maxWidth: 680, children: [
        Card(
          color: Color.alphaBlend(softBg(context, Colors.teal), t.cardColor),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.menu_book, size: 40, color: Colors.teal),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Student Representative Handbook', style: t.textTheme.titleMedium),
                  Text(
                      h.url == null
                          ? 'Not uploaded yet'
                          : 'All you need to know as a rep${h.updatedAt == null ? '' : ' · updated ${fmtDateY(h.updatedAt!)}'}',
                      style: t.textTheme.bodySmall),
                ]),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: h.url == null ? null : () => openHandbook(context),
                icon: const Icon(Icons.open_in_new, size: 18),
                label: const Text('Open'),
              ),
            ]),
          ),
        ),
        Card(
          color: Color.alphaBlend(softBg(context, _passed ? Colors.green : Colors.orange), t.cardColor),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(_passed ? Icons.verified : Icons.quiz_outlined,
                    size: 36, color: _passed ? Colors.green.shade700 : Colors.orange.shade800),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_passed ? 'Quiz passed this semester' : 'Take this semester\'s SR quiz',
                        style: t.textTheme.titleMedium),
                    Text(
                        _passed
                            ? 'Well done – you can send your time report.'
                            : 'Score at least ${h.passPercent} % to be appointed and paid. Unlimited tries.',
                        style: t.textTheme.bodySmall),
                  ]),
                ),
              ]),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: _passed
                    ? OutlinedButton.icon(
                        onPressed: _quiz, icon: const Icon(Icons.replay), label: const Text('Practise again'))
                    : FilledButton.icon(
                        onPressed: _quiz, icon: const Icon(Icons.play_arrow), label: const Text('Take the quiz')),
              ),
            ]),
          ),
        ),
        const SectionTitle('Quick facts'),
        for (final f in _facts)
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(f.icon, size: 22, color: t.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.title, style: t.textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(f.body),
                    ]),
                  ),
                ]),
                if (h.url != null)
                  Align(
                      alignment: Alignment.centerRight,
                      child: _handbookLink(context, h.pageFor(f.section), section: f.section, label: 'Read more')),
                if (h.url == null) const SizedBox(height: 8),
              ]),
            ),
          ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

/// Opens the quiz; returns true when it was passed
Future<bool?> openQuiz(BuildContext context) => Navigator.push<bool>(
    context,
    MaterialPageRoute(
        builder: (_) => Scaffold(appBar: AppBar(title: const Text('SR quiz')), body: const QuizPage())));

// ---------------------------------------------------------------- rep: the quiz
class QuizPage extends StatefulWidget {
  const QuizPage({super.key});
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  late Future<(List<QuizItem>, HandbookInfo)> _f = _load();
  bool _started = false;
  int _i = 0;
  final Set<int> _chosen = {};
  QuizCheck? _check;
  bool _busy = false;
  final Map<String, List<int>> _answers = {};
  int _right = 0;
  QuizResult? _result;

  Future<(List<QuizItem>, HandbookInfo)> _load() async => (await Repo.quizForMe(), await Repo.handbook());

  void _restart() => setState(() {
        _started = true;
        _i = 0;
        _chosen.clear();
        _check = null;
        _answers.clear();
        _right = 0;
        _result = null;
      });

  Future<void> _checkAnswer(QuizItem q) async {
    setState(() => _busy = true);
    try {
      final c = await Repo.quizCheck(q.id, _chosen.toList()..sort());
      if (!mounted) return;
      setState(() {
        _check = c;
        _answers[q.id] = _chosen.toList()..sort();
        if (c.correct) _right++;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next(List<QuizItem> qs) async {
    if (_i < qs.length - 1) {
      setState(() {
        _i++;
        _chosen.clear();
        _check = null;
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await Repo.quizSubmit(_answers);
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Loader<(List<QuizItem>, HandbookInfo)>(
        future: _f,
        onRetry: () => setState(() => _f = _load()),
        builder: (context, data) {
          final (qs, h) = data;
          if (qs.isEmpty) {
            return const EmptyState('The quiz has no questions yet.', icon: Icons.quiz_outlined);
          }
          if (_result != null) return _resultView(context, _result!);
          if (!_started) return _intro(context, qs.length, h);
          return _question(context, qs, h);
        },
      );

  Widget _intro(BuildContext context, int n, HandbookInfo h) {
    final t = Theme.of(context);
    Widget rule(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: t.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: t.textTheme.bodyLarge)),
          ]),
        );
    return CenteredList(maxWidth: 680, children: [
      const SizedBox(height: 8),
      Icon(Icons.quiz, size: 56, color: t.colorScheme.primary),
      const SizedBox(height: 8),
      Text('SR quiz', textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
      Text('Based on the Student Representative Handbook',
          textAlign: TextAlign.center, style: t.textTheme.bodyMedium),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            rule(Icons.format_list_numbered, '$n questions. Some have more than one right answer.'),
            rule(Icons.done_all, 'To get the point you must pick all the right answers – and only those.'),
            rule(Icons.emoji_events_outlined, 'You pass with at least ${h.passPercent} % right.'),
            rule(Icons.replay, 'You can try as many times as you need.'),
            rule(Icons.menu_book_outlined,
                'After each question you see the right answer and where it is in the handbook.'),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      if (h.url != null)
        OutlinedButton.icon(
          onPressed: () => openHandbook(context),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('Read the handbook first'),
        ),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: _restart,
        icon: const Icon(Icons.play_arrow),
        label: const Padding(padding: EdgeInsets.all(12), child: Text('Start the quiz')),
      ),
    ]);
  }

  Widget _question(BuildContext context, List<QuizItem> qs, HandbookInfo h) {
    final t = Theme.of(context);
    final q = qs[_i];
    final c = _check;
    final green = Colors.green.shade700, red = Colors.red.shade700;
    return CenteredList(maxWidth: 720, children: [
      Row(children: [
        Text('Question ${_i + 1} of ${qs.length}', style: t.textTheme.labelLarge),
        const Spacer(),
        Text(q.multi ? 'Several answers allowed' : 'One answer only', style: t.textTheme.labelMedium),
      ]),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: (_i + (c == null ? 0 : 1)) / qs.length, minHeight: 6),
      ),
      const SizedBox(height: 18),
      Text(q.text, style: t.textTheme.titleLarge),
      const SizedBox(height: 14),
      for (final (k, o) in q.options.indexed)
        Builder(builder: (context) {
          final picked = _chosen.contains(k);
          final isRight = c != null && c.answer.contains(k);
          final wrongPick = c != null && picked && !isRight;
          final color = isRight ? green : (wrongPick ? red : null);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: color != null
                  ? color.withValues(alpha: 0.10)
                  : (picked ? t.colorScheme.primaryContainer : t.colorScheme.surface),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                    color: color ?? (picked ? t.colorScheme.primary : t.colorScheme.outlineVariant),
                    width: picked || color != null ? 2 : 1),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: c != null
                    ? null
                    : () => setState(() {
                          if (q.multi) {
                            picked ? _chosen.remove(k) : _chosen.add(k);
                          } else {
                            _chosen
                              ..clear()
                              ..add(k);
                          }
                        }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: color ?? (picked ? t.colorScheme.primary : t.colorScheme.surfaceContainerHighest),
                      child: Text(String.fromCharCode(65 + k),
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: color != null || picked ? Colors.white : t.colorScheme.onSurface)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(o, style: t.textTheme.bodyLarge)),
                    if (isRight) Icon(Icons.check_circle, color: green),
                    if (wrongPick) Icon(Icons.cancel, color: red),
                    if (c == null && q.multi)
                      Icon(picked ? Icons.check_box : Icons.check_box_outline_blank,
                          color: picked ? t.colorScheme.primary : t.colorScheme.outline),
                  ]),
                ),
              ),
            ),
          );
        }),
      if (c != null) ...[
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.correct ? green : red),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              color: c.correct ? green : red,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Text(
                  c.correct
                      ? 'Correct'
                      : (q.multi ? 'Not quite – pick all the right answers' : 'Incorrect'),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (c.explanation.isNotEmpty) ...[
                  Text('Explanation', style: t.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(c.explanation),
                ],
                if (h.url != null)
                  Align(
                      alignment: Alignment.centerRight,
                      child: _handbookLink(context, c.page ?? q.handbookPage, section: c.section ?? q.handbookSection)),
                if (h.url == null) const SizedBox(height: 10),
              ]),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 18),
      Center(
        child: SizedBox(
          width: 320,
          child: c == null
              ? FilledButton(
                  onPressed: _chosen.isEmpty || _busy ? null : () => _checkAnswer(q),
                  child: const Padding(padding: EdgeInsets.all(12), child: Text('Check answer')))
              : FilledButton(
                  onPressed: _busy ? null : () => _next(qs),
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_i < qs.length - 1 ? 'Next question' : 'See my result'))),
        ),
      ),
      const SizedBox(height: 8),
      Text('$_right right so far', textAlign: TextAlign.center, style: t.textTheme.bodySmall),
      const SizedBox(height: 24),
    ]);
  }

  Widget _resultView(BuildContext context, QuizResult r) {
    final t = Theme.of(context);
    final color = r.passed ? Colors.green.shade700 : Colors.orange.shade800;
    return CenteredList(maxWidth: 560, children: [
      const SizedBox(height: 16),
      Icon(r.passed ? Icons.emoji_events : Icons.replay_circle_filled, size: 72, color: color),
      const SizedBox(height: 8),
      Text('${r.percent} %',
          textAlign: TextAlign.center,
          style: t.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800, color: color)),
      Text('${r.score} of ${r.total} right', textAlign: TextAlign.center, style: t.textTheme.titleMedium),
      const SizedBox(height: 12),
      Card(
        color: Color.alphaBlend(softBg(context, color), t.cardColor),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            r.passed
                ? 'You passed this semester\'s quiz. You can now send your time report.'
                : 'You need at least ${r.need} % to pass. Read the handbook pages from the explanations and try again – there is no limit.',
            textAlign: TextAlign.center,
            style: t.textTheme.bodyLarge,
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (r.passed)
        FilledButton(
            onPressed: () => Navigator.of(context).maybePop(true),
            child: const Padding(padding: EdgeInsets.all(12), child: Text('Done')))
      else ...[
        FilledButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.replay),
            label: const Padding(padding: EdgeInsets.all(12), child: Text('Try again'))),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: () => openHandbook(context),
            icon: const Icon(Icons.menu_book_outlined),
            label: const Text('Open the handbook')),
      ],
    ]);
  }
}

// ---------------------------------------------------------------- Head of Education
class SrEducationPage extends StatefulWidget {
  const SrEducationPage({super.key});
  @override
  State<SrEducationPage> createState() => _SrEducationPageState();
}

class _SrEducationPageState extends State<SrEducationPage> {
  String _view = 'results'; // results | questions | handbook

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'results', icon: Icon(Icons.leaderboard_outlined), label: Text('Results')),
              ButtonSegment(value: 'questions', icon: Icon(Icons.quiz_outlined), label: Text('Questions')),
              ButtonSegment(value: 'handbook', icon: Icon(Icons.menu_book_outlined), label: Text('Handbook')),
            ],
            selected: {_view},
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
        ),
        Expanded(
          child: switch (_view) {
            'questions' => const _QuestionsAdmin(),
            'handbook' => const _HandbookAdmin(),
            _ => const _ResultsAdmin(),
          },
        ),
      ]);
}

class _ResultsAdmin extends StatefulWidget {
  const _ResultsAdmin();
  @override
  State<_ResultsAdmin> createState() => _ResultsAdminState();
}

class _ResultsAdminState extends State<_ResultsAdmin> {
  late Future<(List<QuizStatus>, HandbookInfo)> _f = _load();
  String _filter = 'all'; // all | passed | missing | tried

  Future<(List<QuizStatus>, HandbookInfo)> _load() async => (await Repo.quizResults(), await Repo.handbook());

  void _toggle(String f) => setState(() => _filter = _filter == f ? 'all' : f);

  @override
  Widget build(BuildContext context) => Loader<(List<QuizStatus>, HandbookInfo)>(
        future: _f,
        onRetry: () => setState(() => _f = _load()),
        builder: (context, data) {
          final (all, h) = data;
          final t = Theme.of(context);
          // passed by the quiz, or ticked by hand under Representatives (no passing try this semester)
          bool byQuiz(QuizStatus s) => (s.bestPercent ?? -1) >= h.passPercent;
          final passed = all.where((s) => s.passed).toList();
          final byHand = passed.where((s) => !byQuiz(s)).length;
          final missing = all.where((s) => !s.passed).toList();
          final tried = missing.where((s) => s.attempts > 0).toList();
          final shown = switch (_filter) {
            'passed' => passed,
            'missing' => missing,
            'tried' => tried,
            _ => all,
          };
          final green = Colors.green.shade700, orange = Colors.orange.shade800;
          return CenteredList(maxWidth: 900, children: [
            Row(children: [
              Expanded(
                child: Text(
                    'Every active rep takes the quiz once per semester. ${h.passPercent} % or more is ticked automatically. '
                    'You can still tick it by hand under Representatives.',
                    style: t.textTheme.bodySmall),
              ),
              IconButton(
                  tooltip: 'Refresh',
                  onPressed: () => setState(() => _f = _load()),
                  icon: const Icon(Icons.refresh)),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 12, runSpacing: 12, children: [
              Kpi(
                  icon: Icons.verified,
                  color: green,
                  label: 'Passed',
                  value: '${passed.length}',
                  sub: all.isEmpty
                      ? 'no active reps'
                      : '${(passed.length * 100 / all.length).round()} % of ${all.length}'
                          '${byHand > 0 ? ' · $byHand by hand' : ''}',
                  selected: _filter == 'passed',
                  onTap: () => _toggle('passed')),
              Kpi(
                  icon: Icons.hourglass_empty,
                  color: orange,
                  label: 'Not passed yet',
                  value: '${missing.length}',
                  sub: 'cannot send a time report',
                  selected: _filter == 'missing',
                  onTap: () => _toggle('missing')),
              Kpi(
                  icon: Icons.replay,
                  color: Colors.blueGrey,
                  label: 'Tried, not passed',
                  value: '${tried.length}',
                  sub: 'may need help',
                  selected: _filter == 'tried',
                  onTap: () => _toggle('tried')),
            ]),
            if (_filter != 'all')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(children: [
                  Text(
                      switch (_filter) {
                        'passed' => 'Showing reps who passed',
                        'missing' => 'Showing reps who have not passed yet',
                        _ => 'Showing reps who tried but did not pass',
                      },
                      style: t.textTheme.labelLarge),
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => setState(() => _filter = 'all'), child: const Text('Show all')),
                ]),
              ),
            const SizedBox(height: 12),
            if (shown.isEmpty)
              EmptyState(
                  switch (_filter) {
                    'passed' => 'Nobody has passed yet this semester.',
                    'tried' => 'Nobody has tried without passing.',
                    'missing' => 'Everyone has passed 🎉',
                    _ => 'No active reps yet.',
                  },
                  icon: _filter == 'missing' ? Icons.verified : Icons.people_outline)
            else
              Card(
                child: Column(children: [
                  for (final (i, s) in shown.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: Icon(s.passed ? Icons.verified : Icons.hourglass_empty,
                          color: s.passed ? green : orange),
                      title: Text(s.fullName.isEmpty ? '(no name)' : s.fullName),
                      onTap: () => _showAttempts(context, s, h.passPercent),
                      subtitle: Text([
                        if (s.passed && !byQuiz(s)) 'Ticked by hand',
                        s.attempts == 0
                            ? 'not tried this semester'
                            : '${s.attempts} tr${s.attempts == 1 ? 'y' : 'ies'} this semester',
                        if (s.bestPercent != null) 'best ${s.bestPercent} %',
                        if (s.lastAt != null) 'last ${fmtDateY(s.lastAt!)}',
                      ].join(' · ')),
                      trailing: StatusChip(
                          s.passed ? (byQuiz(s) ? 'Passed' : 'Passed (by hand)') : (s.attempts > 0 ? 'Tried' : 'Not yet'),
                          s.passed ? green : (s.attempts > 0 ? Colors.blueGrey : orange)),
                    ),
                  ],
                ]),
              ),
            const SizedBox(height: 40),
          ]);
        },
      );
}

/// Every try of one rep, newest first
Future<void> _showAttempts(BuildContext context, QuizStatus s, int need) => showDialog<void>(
      context: context,
      builder: (ctx) {
        final t = Theme.of(ctx);
        return AlertDialog(
          title: Text(s.fullName.isEmpty ? 'Quiz tries' : s.fullName),
          content: SizedBox(
            width: 460,
            child: FutureBuilder<List<QuizAttempt>>(
              future: Repo.quizAttempts(s.userId),
              builder: (context, snap) {
                if (snap.hasError) return Text(errorText(snap.error!));
                if (!snap.hasData) {
                  return const SizedBox(height: 80, child: Center(child: CircularProgressIndicator()));
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return Text(s.passed
                      ? 'No tries in the app – the quiz was ticked by hand.'
                      : 'Has not taken the quiz in the app yet.');
                }
                return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${list.length} tr${list.length == 1 ? 'y' : 'ies'} in total · pass mark $need %',
                      style: t.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final (i, a) in list.indexed)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: (a.passed ? Colors.green.shade700 : Colors.orange.shade800)
                                .withValues(alpha: 0.15),
                            child: Text('${list.length - i}', style: t.textTheme.labelMedium),
                          ),
                          title: Row(children: [
                            Text('${a.percent} %', style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            Text('${a.score} of ${a.total} right', style: t.textTheme.bodySmall),
                            const SizedBox(width: 8),
                            // better or worse than the try before
                            if (i < list.length - 1 && a.percent != list[i + 1].percent)
                              Icon(a.percent > list[i + 1].percent ? Icons.trending_up : Icons.trending_down,
                                  size: 18,
                                  color: a.percent > list[i + 1].percent ? Colors.green.shade700 : Colors.red.shade700),
                          ]),
                          subtitle: Text(
                              '${fmtDateTime(a.createdAt)}${a.semesterName == null ? '' : ' · ${a.semesterName}'}'),
                          trailing: StatusChip(a.passed ? 'Passed' : 'Not passed',
                              a.passed ? Colors.green.shade700 : Colors.orange.shade800),
                        ),
                    ]),
                  ),
                ]);
              },
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        );
      },
    );

class _QuestionsAdmin extends StatefulWidget {
  const _QuestionsAdmin();
  @override
  State<_QuestionsAdmin> createState() => _QuestionsAdminState();
}

class _QuestionsAdminState extends State<_QuestionsAdmin> {
  late Future<(List<QuizQuestion>, HandbookInfo)> _f = _load();
  HandbookInfo _h = const HandbookInfo();

  Future<(List<QuizQuestion>, HandbookInfo)> _load() async {
    final r = (await Repo.quizQuestions(), await Repo.handbook());
    _h = r.$2;
    return r;
  }

  void _reload() => setState(() => _f = _load());

  Future<void> _edit(QuizQuestion? q, int nextPosition) async {
    final saved = await showDialog<QuizQuestion>(
        context: context, builder: (_) => _QuestionEditor(question: q, position: nextPosition, handbook: _h));
    if (saved == null || !mounted) return;
    if (await runAction(context, () => Repo.saveQuizQuestion(saved), success: 'Saved')) _reload();
  }

  Future<void> _move(List<QuizQuestion> qs, int i, int dir) async {
    final j = i + dir;
    if (j < 0 || j >= qs.length) return;
    final ok = await runAction(context, () async {
      // renumber everything so positions are 1..n, then swap the two
      for (final (k, q) in qs.indexed) {
        final pos = k == i ? j + 1 : (k == j ? i + 1 : k + 1);
        if (q.position != pos) await Repo.setQuizPosition(q.id!, pos);
      }
    });
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) => Loader<(List<QuizQuestion>, HandbookInfo)>(
        future: _f,
        onRetry: _reload,
        builder: (context, data) {
          final (qs, h) = data;
          final t = Theme.of(context);
          final toCheck = qs.where((q) => q.needsCheck).length;
          return Stack(children: [
            CenteredList(maxWidth: 900, children: [
              Text('${qs.length} questions. Reps never see the right answers list – only right/wrong and the '
                  'explanation after each answer.', style: t.textTheme.bodySmall),
              if (toCheck > 0)
                Card(
                  color: Color.alphaBlend(softBg(context, Colors.amber), t.cardColor),
                  child: ListTile(
                    leading: Icon(Icons.fact_check_outlined, color: Colors.amber.shade900),
                    title: Text('$toCheck answer${toCheck == 1 ? '' : 's'} to confirm'),
                    subtitle: const Text('These answers were filled in from the handbook. Open each one marked '
                        '"Check", correct it if needed and save – the mark goes away.'),
                  ),
                ),
              const SizedBox(height: 8),
              for (final (i, q) in qs.indexed)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(radius: 14, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(q.text, style: t.textTheme.titleSmall),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            StatusChip(q.multi ? 'Several answers' : 'One answer', Colors.blueGrey),
                            if (q.handbookSection != null)
                              StatusChip(
                                  'Section ${q.handbookSection}'
                                  '${h.pageFor(q.handbookSection) == null ? ' · not in the sections table' : ' · p. ${h.pageFor(q.handbookSection)}'}',
                                  h.pageFor(q.handbookSection) == null ? Colors.red.shade700 : Colors.teal)
                            else if (q.handbookPage != null)
                              StatusChip('Handbook p. ${q.handbookPage}', Colors.teal),
                            if (q.needsCheck) StatusChip('Check', Colors.amber.shade900),
                          ]),
                          const SizedBox(height: 6),
                          for (final (k, o) in q.options.indexed)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Row(children: [
                                Icon(q.correct.contains(k) ? Icons.check_circle : Icons.circle_outlined,
                                    size: 16,
                                    color: q.correct.contains(k) ? Colors.green.shade700 : t.colorScheme.outline),
                                const SizedBox(width: 6),
                                Expanded(
                                    child: Text('${String.fromCharCode(65 + k)}. $o',
                                        style: t.textTheme.bodySmall?.copyWith(
                                            fontWeight: q.correct.contains(k) ? FontWeight.w700 : null))),
                              ]),
                            ),
                        ]),
                      ),
                      Column(children: [
                        IconButton(
                            tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _edit(q, q.position)),
                        IconButton(
                            tooltip: 'Move up',
                            icon: const Icon(Icons.arrow_upward, size: 20),
                            onPressed: i == 0 ? null : () => _move(qs, i, -1)),
                        IconButton(
                            tooltip: 'Move down',
                            icon: const Icon(Icons.arrow_downward, size: 20),
                            onPressed: i == qs.length - 1 ? null : () => _move(qs, i, 1)),
                        IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Delete question ${i + 1}?', q.text, ok: 'Delete')) return;
                            if (!context.mounted) return;
                            if (await runAction(context, () => Repo.deleteQuizQuestion(q.id!), success: 'Deleted')) {
                              _reload();
                            }
                          },
                        ),
                      ]),
                    ]),
                  ),
                ),
              const SizedBox(height: 90),
            ]),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.extended(
                onPressed: () => _edit(null, qs.isEmpty ? 1 : qs.map((q) => q.position).reduce((a, b) => a > b ? a : b) + 1),
                icon: const Icon(Icons.add),
                label: const Text('New question'),
              ),
            ),
          ]);
        },
      );
}

class _QuestionEditor extends StatefulWidget {
  final QuizQuestion? question;
  final int position;
  final HandbookInfo handbook;
  const _QuestionEditor({this.question, required this.position, required this.handbook});
  @override
  State<_QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends State<_QuestionEditor> {
  late final _text = TextEditingController(text: widget.question?.text ?? '');
  late final _explanation = TextEditingController(text: widget.question?.explanation ?? '');
  late final _section = TextEditingController(text: widget.question?.handbookSection ?? '');
  late bool _multi = widget.question?.multi ?? false;
  late final List<TextEditingController> _options = [
    for (final o in widget.question?.options ?? const ['', '']) TextEditingController(text: o)
  ];
  late final Set<int> _correct = {...?widget.question?.correct};

  @override
  void dispose() {
    for (final c in [_text, _explanation, _section, ..._options]) {
      c.dispose();
    }
    super.dispose();
  }

  String? get _problem {
    if (_text.text.trim().isEmpty) return 'Write the question';
    final filled = _options.where((o) => o.text.trim().isNotEmpty).length;
    if (filled < 2) return 'At least two answers';
    if (_options.any((o) => o.text.trim().isEmpty)) return 'Fill in or remove empty answers';
    if (_correct.isEmpty) return 'Tick the right answer';
    if (!_multi && _correct.length != 1) return 'One-answer question: tick exactly one';
    final sec = _section.text.trim();
    if (sec.isNotEmpty && !RegExp(r'^[0-9]+(\.[0-9]+)*$').hasMatch(sec)) return 'Section like 11 or 11.1';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final problem = _problem;
    return AlertDialog(
      title: Text(widget.question == null ? 'New question' : 'Edit question'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Question'),
              onChanged: (_) => setState(() {}),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Several answers allowed'),
              subtitle: const Text('To get the point, reps must pick all the right answers'),
              value: _multi,
              onChanged: (v) => setState(() {
                _multi = v;
                if (!v && _correct.length > 1) {
                  final first = _correct.reduce((a, b) => a < b ? a : b);
                  _correct
                    ..clear()
                    ..add(first);
                }
              }),
            ),
            Text('Answers – tick the right one${_multi ? 's' : ''}', style: t.textTheme.labelLarge),
            for (final (k, c) in _options.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  Checkbox(
                    value: _correct.contains(k),
                    onChanged: (v) => setState(() {
                      if (!_multi) _correct.clear();
                      v == true ? _correct.add(k) : _correct.remove(k);
                    }),
                  ),
                  Text('${String.fromCharCode(65 + k)}.', style: t.textTheme.labelLarge),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: c,
                      decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: _options.length <= 2
                        ? null
                        : () => setState(() {
                              _options.removeAt(k).dispose();
                              final shifted = _correct.where((x) => x != k).map((x) => x > k ? x - 1 : x).toSet();
                              _correct
                                ..clear()
                                ..addAll(shifted);
                            }),
                  ),
                ]),
              ),
            if (_options.length < 12)
              TextButton.icon(
                onPressed: () => setState(() => _options.add(TextEditingController())),
                icon: const Icon(Icons.add),
                label: const Text('Add an answer'),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _explanation,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                  labelText: 'Explanation (shown after answering)', alignLabelWithHint: true),
            ),
            const SizedBox(height: 8),
            Builder(builder: (context) {
              final sec = _section.text.trim();
              final page = widget.handbook.pageFor(sec);
              final title = widget.handbook.titleFor(sec);
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 160,
                  child: TextField(
                    controller: _section,
                    decoration: const InputDecoration(labelText: 'Handbook section', hintText: '11.1'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Text(
                      sec.isEmpty
                          ? 'The section where the answer is. Reps get a button that opens the handbook there.'
                          : page == null
                              ? 'Not in the sections table – add it under Handbook, or the link opens the start of the PDF.'
                              : '${title ?? 'Section $sec'} – opens page $page',
                      style: t.textTheme.bodySmall?.copyWith(color: page == null && sec.isNotEmpty ? Colors.red.shade700 : null),
                    ),
                  ),
                ),
              ]);
            }),
            if (widget.question?.needsCheck ?? false)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Saving confirms this answer and removes the "Check" mark.',
                    style: t.textTheme.bodySmall?.copyWith(color: Colors.amber.shade900)),
              ),
          ]),
        ),
      ),
      actions: [
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(problem, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.error)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: problem != null
              ? null
              : () => Navigator.pop(
                  context,
                  QuizQuestion(
                    id: widget.question?.id,
                    position: widget.question?.position ?? widget.position,
                    text: _text.text,
                    multi: _multi,
                    options: _options.map((c) => c.text).toList(),
                    correct: _correct.toList()..sort(),
                    explanation: _explanation.text,
                    handbookPage: _section.text.trim().isEmpty ? widget.question?.handbookPage : null,
                    handbookSection: _section.text.trim().isEmpty ? null : _section.text.trim(),
                    needsCheck: false,
                  )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _HandbookAdmin extends StatefulWidget {
  const _HandbookAdmin();
  @override
  State<_HandbookAdmin> createState() => _HandbookAdminState();
}

class _Row {
  final TextEditingController section, title, page;
  _Row(HandbookSection s)
      : section = TextEditingController(text: s.section),
        title = TextEditingController(text: s.title),
        page = TextEditingController(text: '${s.page}');
  void dispose() {
    section.dispose();
    title.dispose();
    page.dispose();
  }
}

class _HandbookAdminState extends State<_HandbookAdmin> {
  late Future<HandbookInfo> _f = Repo.handbook();
  final _pass = TextEditingController();
  List<_Row>? _rows;

  @override
  void dispose() {
    _pass.dispose();
    for (final r in _rows ?? const <_Row>[]) {
      r.dispose();
    }
    super.dispose();
  }

  String? _rowsProblem() {
    final seen = <String>{};
    for (final r in _rows!) {
      final sec = r.section.text.trim();
      if (!RegExp(r'^[0-9]+(\.[0-9]+)*$').hasMatch(sec)) return 'Each section needs a number like 11 or 11.1';
      if (!seen.add(sec)) return 'Section $sec is in the table twice';
      final pg = int.tryParse(r.page.text.trim());
      if (pg == null || pg < 1) return 'Section $sec needs a page number';
    }
    return null;
  }

  Future<void> _saveSections() async {
    final problem = _rowsProblem();
    if (problem != null) {
      showSnack(context, problem);
      return;
    }
    final list = [
      for (final r in _rows!) HandbookSection(r.section.text.trim(), r.title.text.trim(), int.parse(r.page.text.trim()))
    ];
    if (await runAction(context, () => Repo.saveHandbookSections(list),
        success: 'Saved – all questions and quick facts now open the right pages')) {
      setState(() => _f = Repo.handbook());
    }
  }

  Future<void> _upload() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null || !mounted) return;
    if (await runAction(context, () => Repo.uploadHandbook(bytes), success: 'Handbook uploaded – reps see the new version')) {
      setState(() => _f = Repo.handbook());
    }
  }

  @override
  Widget build(BuildContext context) => Loader<HandbookInfo>(
        future: _f,
        builder: (context, h) {
          final t = Theme.of(context);
          if (_pass.text.isEmpty) _pass.text = '${h.passPercent}';
          _rows ??= [for (final x in h.sections) _Row(x)];
          return CenteredList(maxWidth: 760, children: [
            if (h.pagesNeedCheck)
              Card(
                color: Color.alphaBlend(softBg(context, Colors.amber), t.cardColor),
                child: ListTile(
                  leading: Icon(Icons.find_in_page_outlined, color: Colors.amber.shade900),
                  title: const Text('New handbook uploaded – check the page numbers'),
                  subtitle: const Text('Open the new PDF and check on which page each section starts '
                      '(table below). Fix what moved and press Save – every question and quick fact follows.'),
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.picture_as_pdf_outlined, size: 36, color: Colors.teal),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Student Representative Handbook', style: t.textTheme.titleMedium),
                        Text(
                            h.url == null
                                ? 'Not uploaded yet – reps see a message instead'
                                : 'Uploaded ${h.updatedAt == null ? '' : fmtDateY(h.updatedAt!)}',
                            style: t.textTheme.bodySmall),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 8, children: [
                    FilledButton.icon(
                      onPressed: _upload,
                      icon: const Icon(Icons.upload_file),
                      label: Text(h.url == null ? 'Upload the handbook (PDF)' : 'Upload a new version'),
                    ),
                    if (h.url != null)
                      OutlinedButton.icon(
                        onPressed: () => openHandbook(context),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open'),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  Text(
                      'Reps open it from More → Handbook & quiz, from the quick facts and from the quiz explanations. '
                      'Questions and quick facts point to a section; the table below says on which page each section starts.',
                      style: t.textTheme.bodySmall),
                ]),
              ),
            ),
            SectionTitle('Sections and pages',
                trailing: FilledButton.icon(
                    onPressed: _saveSections, icon: const Icon(Icons.save_outlined), label: const Text('Save'))),
            Text('Page = page in the PDF file (the cover is page 1). A question about 11.4 opens the page of 11 if '
                '11.4 is not in the table.', style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(children: [
                  Row(children: [
                    SizedBox(width: 70, child: Text('Section', style: t.textTheme.labelMedium)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Title', style: t.textTheme.labelMedium)),
                    SizedBox(width: 70, child: Text('Page', style: t.textTheme.labelMedium)),
                    const SizedBox(width: 88),
                  ]),
                  for (final (i, r) in _rows!.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(children: [
                        SizedBox(
                            width: 70,
                            child: TextField(
                                controller: r.section,
                                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: TextField(
                                controller: r.title,
                                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()))),
                        const SizedBox(width: 8),
                        SizedBox(
                            width: 62,
                            child: TextField(
                                controller: r.page,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.center,
                                decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()))),
                        IconButton(
                          tooltip: 'Open this page',
                          icon: const Icon(Icons.open_in_new, size: 18),
                          onPressed: h.url == null
                              ? null
                              : () => openHandbook(context, page: int.tryParse(r.page.text.trim())),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() => _rows!.removeAt(i).dispose()),
                        ),
                      ]),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _rows!.add(_Row(const HandbookSection('', '', 1)))),
                      icon: const Icon(Icons.add),
                      label: const Text('Add a section'),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  const Icon(Icons.emoji_events_outlined),
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Pass mark for the quiz')),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _pass,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(suffixText: '%', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      final v = int.tryParse(_pass.text.trim());
                      if (v == null || v < 1 || v > 100) {
                        showSnack(context, 'Write a number from 1 to 100');
                        return;
                      }
                      await runAction(context, () => Repo.setQuizPassPercent(v), success: 'Saved');
                    },
                    child: const Text('Save'),
                  ),
                ]),
              ),
            ),
          ]);
        },
      );
}
