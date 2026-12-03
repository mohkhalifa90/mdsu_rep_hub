import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/repo.dart';
import '../shared/avatars.dart';
import '../shared/badges.dart';
import '../shared/posts.dart';
import '../shared/format.dart';
import '../shared/interactions.dart';
import '../shared/issue_dialogs.dart';
import '../shared/theme.dart';
import '../shared/tour.dart';
import '../shared/widgets.dart';
import 'rep_shell.dart';

class MorePage extends StatelessWidget {
  final RepData data;
  final VoidCallback onChanged;
  const MorePage({super.key, required this.data, required this.onChanged});

  void _push(BuildContext context, String title, Widget body) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));

  Widget _item(BuildContext context, IconData icon, Color color, String title, String? sub, VoidCallback onTap) =>
      ListTile(
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, color: color, size: 21),
        ),
        title: Text(title),
        subtitle: sub == null ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );

  Widget _group(BuildContext context, String title, List<Widget> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
            child: Text(title.toUpperCase(),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    letterSpacing: 0.8, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (final (i, w) in items.indexed) ...[
                if (i > 0) const Divider(height: 1, indent: 64),
                w,
              ],
            ]),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final me = data.me;
    final councils = data.myCouncils.map((c) => c.name).toList();
    return CenteredList(maxWidth: 640, children: [
      // ---- who I am ----
      Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _push(context, 'My profile', ProfilePage(data: data, onChanged: onChanged)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              UserAvatar(id: me.id, name: me.fullName, radius: 30, tappable: false),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(me.fullName.isEmpty ? 'Your profile' : me.fullName, style: t.textTheme.titleMedium),
                  Text([
                    if ((me.program ?? '').isNotEmpty) me.program!,
                    if (me.studyYear != null) 'year ${me.studyYear}',
                  ].join(' · '), style: t.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    StatusChip(me.isMember ? 'Union member' : 'Not a member',
                        me.isMember ? Colors.green.shade700 : Colors.red.shade700),
                    StatusChip(me.quizPassed ? 'Quiz passed' : 'Quiz not passed',
                        me.quizPassed ? Colors.green.shade700 : Colors.orange.shade800),
                  ]),
                ]),
              ),
              const Icon(Icons.chevron_right),
            ]),
          ),
        ),
      ),
      if (councils.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
          child: Text('Your councils: ${councils.join(' · ')}', style: t.textTheme.bodySmall),
        ),
      _group(context, 'Work', [
        _item(context, Icons.campaign_outlined, Colors.indigo, 'From the Head of Education',
            'News, instructions and final agendas', () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => PostsPage(councils: data.councils, standalone: true)))),
        _item(context, Icons.loop, Colors.deepOrange, 'Follow-ups', 'Issues raised and the university\'s answers',
            () => _push(context, 'Follow-ups', RepFollowUpsPage(data: data))),
        _item(context, Icons.menu_book_outlined, Colors.teal, 'Handbook – quick facts', null,
            () => _push(context, 'Handbook', const HandbookPage())),
      ]),
      _group(context, 'Community', [
        _item(context, Icons.school_outlined, Colors.green.shade700, 'Tutoring board', 'Students helping students',
            () => _push(context, 'Tutoring board', TutoringBoard(me: data.me))),
        _item(context, Icons.people_outline, Colors.blue, 'Rep directory', 'Reps who shared their contact details',
            () => _push(context, 'Rep directory', const DirectoryPage())),
      ]),
      _group(context, 'You', [
        _item(context, Icons.person_outline, Colors.purple, 'My profile & payment details', null,
            () => _push(context, 'My profile', ProfilePage(data: data, onChanged: onChanged))),
        _item(context, Icons.palette_outlined, Colors.pink, 'Appearance', 'Photo, light or dark, colour and banner',
            () => showAppearanceSheet(context)),
        _item(context, Icons.tips_and_updates_outlined, Colors.amber.shade800, 'Show the welcome tour', null,
            () => showTour(context, repTour, markSeen: false)),
      ]),
      if ((me.studyYear ?? 1) > 1)
        Card(
          margin: const EdgeInsets.only(top: 16),
          color: Color.alphaBlend(softBg(context, Colors.blue), t.cardColor),
          child: ListTile(
            leading: const Icon(Icons.handshake_outlined),
            title: const Text('Succession'),
            subtitle: Text('As a year ${me.studyYear} rep, help find a rep for year ${me.studyYear! - 1} before you move on.'),
          ),
        ),
      const SizedBox(height: 16),
      Center(
        child: TextButton.icon(
          onPressed: Repo.signOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
        ),
      ),
    ]);
  }
}

class RepFollowUpsPage extends StatefulWidget {
  final RepData data;
  final String? openIssueId; // from a notification
  const RepFollowUpsPage({super.key, required this.data, this.openIssueId});
  @override
  State<RepFollowUpsPage> createState() => _RepFollowUpsPageState();
}

class _RepFollowUpsPageState extends State<RepFollowUpsPage> {
  late Future<List<Issue>> _f = _load();
  bool _opened = false;
  String _filter = 'open';
  Map<String, String> _names = {};
  DateTime? _since; // when I opened Follow-ups before – newer changes by others are "new"
  Future<List<Issue>> _load() async {
    if (_since == null) {
      _since = await Repo.markSeen('followups').catchError((_) => DateTime.now());
      Badges.instance.refresh();
    }
    final list = await Repo.issues();
    _names = await Repo.memberNames().catchError((_) => <String, String>{});
    // opened from a notification: show that follow-up straight away
    if (!_opened && widget.openIssueId != null) {
      _opened = true;
      final hit = list.where((i) => i.id == widget.openIssueId);
      if (hit.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (mounted && await showIssueUpdateDialog(context, hit.first, officer: false)) _reload();
        });
      }
    }
    return list;
  }

  void _reload() => setState(() => _f = _load());

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            // SIEC is open to every rep, plus the councils they sit on
            final councils = [
              ...widget.data.councils.where((c) => c.isSiec),
              ...widget.data.myCouncils.where((c) => !c.isSiec),
            ];
            if (await showAddIssueDialog(context, councils: councils)) {
              _reload();
            }
          },
          icon: const Icon(Icons.add),
          label: const Text('Log issue'),
        ),
        body: Loader<List<Issue>>(
          future: _f,
          onRetry: _reload,
          builder: (context, issues) {
            bool isNew(Issue i) => _since != null && i.isNewFor(Repo.uid, _since!);
            bool inFilter(Issue i, String f) => f == 'all' || (f == 'open' ? i.isOpen : i.status == f);
            final list = issues.where((i) => inFilter(i, _filter)).toList()
              ..sort((a, b) => (isNew(b) ? 1 : 0).compareTo(isNew(a) ? 1 : 0)); // new ones first
            return CenteredList(children: [
              Text('Issues raised in your councils, followed until the university answers. '
                  'Open issues come back on the next agenda by themselves.',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (f, label) in const [
                  ('open', 'Open'),
                  ('answered', 'Answered'),
                  ('closed', 'Closed'),
                  ('all', 'All'),
                ])
                  ChoiceChip(
                    label: Text('$label (${issues.where((i) => inFilter(i, f)).length})'),
                    avatar: issues.any((i) => inFilter(i, f) && isNew(i))
                        ? const Icon(Icons.circle, size: 10, color: Colors.red)
                        : null,
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ]),
              const SizedBox(height: 12),
              if (issues.isEmpty)
                const EmptyState('No issues logged in your councils yet. Tap “Log issue” after a meeting.',
                    icon: Icons.loop)
              else if (list.isEmpty)
                const EmptyState('Nothing here', icon: Icons.check_circle_outline),
              for (final i in list)
                FollowUpCard(
                  issue: i,
                  council: widget.data.council(i.councilId)?.name ?? '',
                  raisedBy: i.raisedBy == Repo.uid ? 'You' : (_names[i.raisedBy] ?? ''),
                  isNew: isNew(i),
                  onTap: () async {
                    if (await showIssueUpdateDialog(context, i, officer: false)) _reload();
                  },
                ),
              const SizedBox(height: 72),
            ]);
          },
        ),
      );
}

/// Tutoring board (SIEC protocol 5.1). Officer can hide posts.
class TutoringBoard extends StatefulWidget {
  final Profile me;
  final String? focusId; // post to show first (from a notification)
  const TutoringBoard({super.key, required this.me, this.focusId});
  @override
  State<TutoringBoard> createState() => _TutoringBoardState();
}

class _TutoringBoardState extends State<TutoringBoard> {
  late Future<(List<TutoringPost>, Map<String, String>)> _f = _load();
  Future<(List<TutoringPost>, Map<String, String>)> _load() async => (await Repo.tutoring(), await Repo.memberNames());
  void _reload() => setState(() => _f = _load());
  late final _comments = Repo.itemComments('tutoring');
  late final _reactions = Repo.itemReactions('tutoring');

  /// New post, or edit [post]
  Future<void> _write(Map<String, String> names, {TutoringPost? post}) async {
    String kind = post?.kind ?? 'offer';
    final course = TextEditingController(text: post?.course ?? ''), body = TextEditingController(text: post?.body ?? '');
    final tags = <String>{...?post?.mentions};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(post == null ? 'New post' : 'Edit post'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (post == null)
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'offer', label: Text('I offer help')),
                    ButtonSegment(value: 'request', label: Text('I need help')),
                  ],
                  selected: {kind},
                  onSelectionChanged: (s) => setD(() => kind = s.first),
                ),
              const SizedBox(height: 10),
              TextField(controller: course, decoration: const InputDecoration(labelText: 'Course')),
              const SizedBox(height: 10),
              TextField(
                  controller: body, maxLines: 4, decoration: const InputDecoration(labelText: 'What, when, where?')),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.alternate_email),
                  label: const Text('Tag people'),
                  onPressed: () async {
                    await pickTags(ctx, names: names, meId: widget.me.id, into: body, tags: tags);
                    setD(() {});
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(post == null ? 'Post' : 'Save')),
          ],
        ),
      ),
    );
    if (ok != true || course.text.trim().isEmpty || !mounted) return;
    final mentions = tagsIn(body.text, tags, names);
    if (await runAction(
        context,
        () => post == null
            ? Repo.addTutoring(kind: kind, course: course.text.trim(), body: body.text.trim(), mentions: mentions)
            : Repo.editTutoring(post.id, course: course.text.trim(), body: body.text.trim(), mentions: mentions))) {
      _reload();
    }
  }

  String _filter = 'open'; // open | offer | request | noreply | solved | hidden | all
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// A request nobody has answered for 3 days or more
  bool _stale(TutoringPost p, int comments) =>
      p.kind == 'request' && !p.solved && !p.hidden && comments == 0 &&
      DateTime.now().difference(p.createdAt).inDays >= 3;

  Widget _post(TutoringPost p, Map<String, String> names, List<ItemComment> comments, List<ItemReaction> reactions) {
    final t = Theme.of(context);
    final mine = p.authorId == widget.me.id;
    final focus = p.id == widget.focusId;
    final offer = p.kind == 'offer';
    final kc = offer ? Colors.green.shade700 : Colors.blue.shade700;
    final stale = _stale(p, comments.length);
    final canSolve = (mine || widget.me.isOfficer) && !p.hidden;
    return Opacity(
      opacity: p.hidden ? 0.5 : (p.solved ? 0.75 : 1),
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: stale ? Color.alphaBlend(Colors.orange.withValues(alpha: 0.08), t.cardColor) : null,
        shape: focus
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14), side: BorderSide(color: t.colorScheme.primary, width: 2))
            : null,
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: p.solved ? Colors.grey : kc, width: 4))),
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  // what kind of post
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: kc.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(offer ? Icons.volunteer_activism : Icons.help_outline, size: 14, color: kc),
                      const SizedBox(width: 4),
                      Text(offer ? 'Offers help' : 'Needs help',
                          style: t.textTheme.labelSmall?.copyWith(color: kc, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  // the course
                  Text(p.course, style: t.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  if (p.solved) StatusChip('Solved ✓', Colors.green.shade700),
                  if (p.hidden) StatusChip('Hidden', Colors.grey),
                  if (stale)
                    StatusChip('No reply for ${DateTime.now().difference(p.createdAt).inDays} days',
                        Colors.orange.shade900),
                ]),
              ),
              if (widget.me.isOfficer)
                IconButton(
                  tooltip: p.hidden ? 'Show to everyone' : 'Hide from the board',
                  icon: Icon(p.hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20),
                  onPressed: () async {
                    await runAction(context, () => Repo.setTutoringHidden(p.id, !p.hidden));
                    _reload();
                  },
                ),
              EditDeleteMenu(
                canEdit: mine,
                canDelete: mine || widget.me.isOfficer,
                onEdit: () => _write(names, post: p),
                onDelete: () async {
                  if (await confirm(context, 'Delete this post?', 'The post and its comments are deleted.', ok: 'Delete') &&
                      mounted &&
                      await runAction(context, () => Repo.deleteTutoring(p.id))) {
                    _reload();
                  }
                },
              ),
            ]),
            if (p.body.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 6), child: mentionText(context, p.body, p.mentions, names)),
            const SizedBox(height: 8),
            Row(children: [
              UserAvatar(id: p.authorId, name: names[p.authorId] ?? '?', radius: 12),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${names[p.authorId] ?? ''} · ${fmtDate(p.createdAt)}${p.editedAt != null ? ' · edited' : ''}',
                    style: t.textTheme.bodySmall),
              ),
              if (canSolve)
                TextButton.icon(
                  onPressed: () async {
                    if (await runAction(context, () => Repo.setTutoringSolved(p.id, !p.solved),
                        success: p.solved ? 'Open again' : 'Marked as solved')) {
                      _reload();
                    }
                  },
                  icon: Icon(p.solved ? Icons.undo : Icons.task_alt, size: 18),
                  label: Text(p.solved ? 'Reopen' : 'Mark solved'),
                ),
            ]),
            ItemInteractions(
              kind: 'tutoring',
              itemId: p.id,
              meId: widget.me.id,
              officer: widget.me.isOfficer,
              names: names,
              comments: comments,
              reactions: reactions,
              canComment: !p.hidden,
              initiallyOpen: focus,
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Loader<(List<TutoringPost>, Map<String, String>)>(
        future: _f,
        onRetry: _reload,
        builder: (context, data) {
          final (all, names) = data;
          return Scaffold(
            floatingActionButton: FloatingActionButton.extended(
                onPressed: () => _write(names), icon: const Icon(Icons.add), label: const Text('New post')),
            body: StreamBuilder<List<ItemComment>>(
              stream: _comments,
              builder: (context, cs) => StreamBuilder<List<ItemReaction>>(
                stream: _reactions,
                builder: (context, rs) {
                  final t = Theme.of(context);
                  final comments = cs.data ?? const <ItemComment>[];
                  final reactions = rs.data ?? const <ItemReaction>[];
                  int count(String id) => comments.where((c) => c.itemId == id).length;
                  final visible = all.where((p) => !p.hidden).toList();
                  final open = visible.where((p) => !p.solved).toList();
                  final monthStart = DateTime(DateTime.now().year, DateTime.now().month);
                  bool matches(TutoringPost p, String f) => switch (f) {
                        'open' => !p.hidden && !p.solved,
                        'offer' => !p.hidden && !p.solved && p.kind == 'offer',
                        'request' => !p.hidden && !p.solved && p.kind == 'request',
                        'noreply' => _stale(p, count(p.id)),
                        'solved' => !p.hidden && p.solved,
                        'hidden' => p.hidden,
                        _ => true,
                      };
                  final q = _search.text.trim().toLowerCase();
                  final shown = all
                      .where((p) => matches(p, _filter))
                      .where((p) => q.isEmpty || p.course.toLowerCase().contains(q) || p.body.toLowerCase().contains(q))
                      .toList()
                    // the post from a notification first, then the newest
                    ..sort((a, b) {
                      if (a.id == widget.focusId) return -1;
                      if (b.id == widget.focusId) return 1;
                      return b.createdAt.compareTo(a.createdAt);
                    });
                  final officer = widget.me.isOfficer;
                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: CenteredList(maxWidth: 1100, children: [
                      Text('Students helping students: offer help in a course you are good at, or ask for help. '
                          'MDSU only hosts this board and is not responsible for the tutoring itself.',
                          style: t.textTheme.bodySmall),
                      const SizedBox(height: 12),
                      if (officer) ...[
                        Wrap(spacing: 12, runSpacing: 12, children: [
                          Kpi(
                              icon: Icons.help_outline,
                              color: Colors.blue.shade700,
                              label: 'Need help',
                              value: '${open.where((p) => p.kind == 'request').length}',
                              sub: 'open requests',
                              selected: _filter == 'request',
                              onTap: () => setState(() => _filter = 'request')),
                          Kpi(
                              icon: Icons.volunteer_activism_outlined,
                              color: Colors.green.shade700,
                              label: 'Offer help',
                              value: '${open.where((p) => p.kind == 'offer').length}',
                              sub: 'open offers',
                              selected: _filter == 'offer',
                              onTap: () => setState(() => _filter = 'offer')),
                          Kpi(
                              icon: Icons.task_alt,
                              color: Colors.teal,
                              label: 'Solved',
                              value: '${visible.where((p) => p.solvedAt != null && p.solvedAt!.isAfter(monthStart)).length}',
                              sub: 'this month',
                              selected: _filter == 'solved',
                              onTap: () => setState(() => _filter = 'solved')),
                          Kpi(
                              icon: Icons.mark_chat_unread_outlined,
                              color: Colors.orange.shade800,
                              label: 'No reply',
                              value: '${all.where((p) => _stale(p, count(p.id))).length}',
                              sub: 'requests, 3+ days',
                              newCount: all.where((p) => _stale(p, count(p.id))).length,
                              selected: _filter == 'noreply',
                              onTap: () => setState(() => _filter = 'noreply')),
                        ]),
                        const SizedBox(height: 12),
                      ],
                      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        for (final (f, label) in [
                          ('open', 'Open'),
                          ('offer', 'Offers help'),
                          ('request', 'Needs help'),
                          ('solved', 'Solved'),
                          if (officer) ('hidden', 'Hidden'),
                          ('all', 'All'),
                        ])
                          ChoiceChip(
                            label: Text('$label (${all.where((p) => matches(p, f)).length})'),
                            selected: _filter == f,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        SizedBox(
                          width: 220,
                          child: TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              isDense: true,
                              prefixIcon: const Icon(Icons.search),
                              hintText: 'Search course',
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: const Icon(Icons.close), onPressed: () => setState(() => _search.clear())),
                            ),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 12),
                      if (all.isEmpty)
                        EmptyState('Nothing here yet. Offer help in a course you are good at, or ask for help.',
                            icon: Icons.volunteer_activism_outlined,
                            actionLabel: 'New post',
                            onAction: () => _write(names))
                      else if (shown.isEmpty)
                        const EmptyState('Nothing here', icon: Icons.search_off),
                      // two columns on wide screens
                      LayoutBuilder(builder: (context, c) {
                        final two = c.maxWidth > 860;
                        final w = two ? (c.maxWidth - 12) / 2 : c.maxWidth;
                        return Wrap(spacing: 12, runSpacing: 0, children: [
                          for (final p in shown)
                            SizedBox(
                                width: w,
                                child: _post(p, names, comments.where((x) => x.itemId == p.id).toList(), reactions)),
                        ]);
                      }),
                      const SizedBox(height: 80),
                    ]),
                  );
                },
              ),
            ),
          );
        },
      );
}

class DirectoryPage extends StatelessWidget {
  const DirectoryPage({super.key});
  @override
  Widget build(BuildContext context) => Loader<List<Map<String, dynamic>>>(
        future: Repo.directory(),
        builder: (context, rows) => rows.isEmpty
            ? const EmptyState(
                'No one has shared contact details yet. Share yours under My profile → "Share my contact details".',
                icon: Icons.contacts_outlined)
            : ListView(children: [
                for (final r in rows)
                  ListTile(
                    leading: UserAvatar(id: r['id'] as String?, name: (r['full_name'] ?? '') as String),
                    title: Text((r['full_name'] ?? '') as String),
                    subtitle: Text('${r['program'] ?? ''} · ${r['department'] ?? r['academy'] ?? ''} · year ${r['study_year'] ?? '-'}\n'
                        '${r['email'] ?? ''}'),
                    isThreeLine: true,
                  ),
              ]),
      );
}


class ProfilePage extends StatefulWidget {
  final RepData data;
  final VoidCallback onChanged;
  const ProfilePage({super.key, required this.data, required this.onChanged});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late bool _share = widget.data.me.shareContact;
  late final _name = TextEditingController(text: widget.data.me.fullName);
  final _pnr = TextEditingController();
  final _address = TextEditingController();
  bool _hasPnr = false;

  @override
  void initState() {
    super.initState();
    Repo.myPrivateDetails().then((d) {
      if (!mounted || d == null) return;
      setState(() {
        _hasPnr = d['personal_number'] != null;
        _address.text = (d['address'] ?? '') as String;
      });
    });
  }

  Future<void> _savePrivate() async {
    final pnr = _pnr.text.trim();
    final ok = await runAction(
      context,
      () => Repo.savePrivateDetails(personalNumber: pnr.isEmpty ? null : pnr, address: _address.text),
      success: 'Saved',
    );
    if (ok && pnr.isNotEmpty) {
      _pnr.clear();
      setState(() => _hasPnr = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.data.me;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Center(
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => showAppearanceSheet(context),
          child: Stack(alignment: Alignment.bottomRight, children: [
            UserAvatar(id: me.id, name: me.fullName, radius: 44, tappable: false),
            const CircleAvatar(radius: 14, child: Icon(Icons.photo_camera_outlined, size: 16)),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      TextField(controller: _name, decoration: const InputDecoration(labelText: 'Full name')),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(
            onPressed: () async {
              if (await runAction(context, () => Repo.updateMyProfile(fullName: _name.text.trim()), success: 'Saved')) {
                widget.onChanged();
              }
            },
            child: const Text('Save name')),
      ),
      SwitchListTile(
        title: const Text('Share my contact details with other reps'),
        value: _share,
        onChanged: (v) async {
          if (await runAction(context, () => Repo.updateMyProfile(shareContact: v))) setState(() => _share = v);
        },
      ),
      const Divider(),
      ListTile(title: const Text('Union member (needed for payment)'), trailing: Icon(me.isMember ? Icons.check : Icons.close)),
      ListTile(title: const Text('Quiz passed this semester (≥80 %)'), trailing: Icon(me.quizPassed ? Icons.check : Icons.close)),
      ListTile(title: const Text('Councils'), subtitle: Text(widget.data.myCouncils.map((c) => c.name).join('\n'))),
      const Divider(),
      const ListTile(
        title: Text('Payment details for the time report'),
        subtitle: Text('Only you and the Head of Education can see these. No bank details needed.'),
      ),
      TextField(
        controller: _pnr,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Personal number / samordningsnummer',
          hintText: _hasPnr ? 'On file ✓ – type to change' : 'YYYYMMDD-XXXX',
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _address,
        decoration: const InputDecoration(labelText: 'Home address (Bostadsadress)', hintText: 'Street 1, 123 45 City'),
      ),
      const SizedBox(height: 10),
      FilledButton(onPressed: _savePrivate, child: const Text('Save payment details')),
      const Divider(height: 32),
      OutlinedButton.icon(
        onPressed: () => showChangePasswordDialog(context),
        icon: const Icon(Icons.key_outlined),
        label: const Text('Change my password'),
      ),
    ]);
  }
}

class HandbookPage extends StatelessWidget {
  const HandbookPage({super.key});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(16), children: const [
        _Fact('Pay', '130 SEK per hour, counted as 65 SEK per started half hour, only while you are a union member.'),
        _Fact('Counts as work', 'Gathering input, class visits, council and SIEC meetings, preparation, '
            'education-related Teams and email.'),
        _Fact('Does not count', 'Chats not about education, travel time without active work, '
            'association meetings not about student influence.'),
        _Fact('Before meetings', 'Ask students for input 1–2 weeks before. Read the agenda and documents.'),
        _Fact('After meetings', 'Report back to classmates and log your time right away. Keep your notes.'),
        _Fact('SIEC', 'First Monday of each month (not January, July or August).'),
        _Fact('Deadline', 'Submit your time report by the semester deadline. Late reports are paid next semester.'),
        _Fact('Succession', 'Help recruit a rep for the year group directly below yours.'),
        _Fact('Quiz', 'Redo the quiz at the start of each semester and score at least 80 %.'),
      ]);
}

class _Fact extends StatelessWidget {
  final String title, body;
  const _Fact(this.title, this.body);
  @override
  Widget build(BuildContext context) => Card(child: ListTile(title: Text(title), subtitle: Text(body)));
}
