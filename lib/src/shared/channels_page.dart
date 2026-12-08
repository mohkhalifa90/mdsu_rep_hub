import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../push/app_badge_stub.dart' if (dart.library.js_interop) '../push/app_badge_web.dart';
import '../push/push_service.dart';
import '../data/models.dart';
import '../data/repo.dart';
import 'badges.dart';
import 'format.dart';
import 'formatting.dart';
import 'interactions.dart';
import 'theme.dart';
import 'avatars.dart';
import 'profile_card.dart';
import 'widgets.dart';

/// Teams-like channels. Used by both the rep app and the officer app.
/// Colours a channel can have
const channelColors = <String, Color>{
  'blue': Color(0xFF2F5AAE),
  'sky': Color(0xFF0B8BC4),
  'teal': Color(0xFF00897B),
  'green': Color(0xFF2E7D32),
  'amber': Color(0xFFC77C02),
  'orange': Color(0xFFE65100),
  'rose': Color(0xFFC2185B),
  'purple': Color(0xFF6A4BC4),
};

/// The channel's colour (chosen, or a steady one picked from its id)
Color channelColor(Channel c) {
  final chosen = channelColors[c.color];
  if (chosen != null) return chosen;
  final all = channelColors.values.toList();
  return all[c.id.codeUnits.fold<int>(0, (a, b) => a + b) % all.length];
}

class ChannelsPage extends StatefulWidget {
  final Profile me;
  final bool wide; // officer desktop: list + chat side by side
  final String? openChannelId; // from a notification
  final String? focusId; // the message to show first
  const ChannelsPage({super.key, required this.me, this.wide = false, this.openChannelId, this.focusId});
  @override
  State<ChannelsPage> createState() => _ChannelsPageState();
}

/// "now", "5m", "3h", "2d", or a date
String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return '${d.inDays}d';
  return fmtDate(t);
}

class _ChannelsPageState extends State<ChannelsPage> {
  late Future<(List<Channel>, Map<String, String>)> _f = _load();
  Channel? _selected;

  Future<(List<Channel>, Map<String, String>)> _load() async => (await Repo.channels(), await Repo.memberNames());
  bool _linkDone = false;
  Map<String, ({String? body, DateTime? at, String? author, int unread})> _ov = {};

  @override
  void initState() {
    super.initState();
    _loadOverview();
    Badges.instance.addListener(_loadOverview); // new posts / notifications → refresh the highlights
  }

  @override
  void dispose() {
    Badges.instance.removeListener(_loadOverview);
    super.dispose();
  }

  Future<void> _loadOverview() async {
    try {
      final ov = await Repo.channelOverview();
      if (mounted) setState(() => _ov = ov);
    } catch (_) {/* the list works without it */}
  }

  Future<void> _push(Channel c, Map<String, String> names, {String? focus}) async {
    await _pushRoute(c, names, focus: focus);
    _loadOverview(); // the channel is read now
  }

  Future<void> _pushRoute(Channel c, Map<String, String> names, {String? focus}) => Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => Scaffold(
                appBar: AppBar(
                  title: Text(c.name),
                  backgroundColor: channelColor(c),
                  foregroundColor: Colors.white,
                ),
                body: ChatView(channel: c, me: widget.me, names: names, focusId: focus),
              )));

  Future<void> _editChannel({Channel? channel}) async {
    final name = TextEditingController(text: channel?.name ?? '');
    final desc = TextEditingController(text: channel?.description ?? '');
    String audience = channel?.audience ?? 'all';
    bool officerOnly = channel?.officerOnly ?? true;
    String? color = channel?.color;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(channel == null ? 'New channel' : 'Edit channel'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 10),
              TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: audience,
                decoration: const InputDecoration(labelText: 'Members'),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All representatives')),
                  DropdownMenuItem(value: 'EST', child: Text('Academy EST')),
                  DropdownMenuItem(value: 'HVV', child: Text('Academy HVV')),
                  DropdownMenuItem(value: 'IDT', child: Text('Academy IDT')),
                  DropdownMenuItem(value: 'UKK', child: Text('Academy UKK')),
                ],
                onChanged: (v) => setD(() => audience = v ?? 'all'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only the Head of Education posts – others comment'),
                subtitle: const Text('Shown as posts with comments (e.g. SIEC, Resources)'),
                value: officerOnly,
                onChanged: (v) => setD(() => officerOnly = v),
              ),
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerLeft, child: Text('Colour', style: Theme.of(ctx).textTheme.labelLarge)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in channelColors.entries)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setD(() => color = e.key),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: e.value,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: color == e.key ? Theme.of(ctx).colorScheme.onSurface : Colors.transparent, width: 3),
                      ),
                      child: color == e.key ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                    ),
                  ),
              ]),
            ]),
          ),
          actions: [
            if (channel != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: const Text('Delete channel', style: TextStyle(color: Colors.red)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (result == 'delete' && channel != null) {
      if (await confirm(context, 'Delete “${channel.name}”?', 'All messages and files in the channel are deleted.',
              ok: 'Delete') &&
          await runAction(context, () => Repo.deleteChannel(channel.id), success: 'Channel deleted')) {
        setState(() {
          _selected = null;
          _f = _load();
        });
      }
      return;
    }
    if (result == 'save' && name.text.trim().isNotEmpty) {
      await runAction(
          context,
          () => Repo.saveChannel(
              id: channel?.id,
              name: name.text.trim(),
              description: desc.text.trim(),
              audience: audience,
              officerOnly: officerOnly,
              color: color));
      setState(() => _f = _load());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Loader<(List<Channel>, Map<String, String>)>(
      future: _f,
      onRetry: () => setState(() => _f = _load()),
      builder: (context, data) {
        final (channels, names) = data;
        // opened from a notification: that channel, with the message on top
        final linked = channels.where((c) => c.id == widget.openChannelId).toList();
        if (!_linkDone && linked.isNotEmpty) {
          _linkDone = true;
          if (widget.wide) {
            _selected = linked.first;
          } else {
            WidgetsBinding.instance.addPostFrameCallback((_) => _push(linked.first, names, focus: widget.focusId));
          }
        }
        final list = ListView(children: [
          for (final c in channels)
            ListTile(
              // something new in here: tinted row with a coloured bar on the left
              tileColor: (_ov[c.id]?.unread ?? 0) > 0 ? channelColor(c).withValues(alpha: 0.10) : null,
              shape: (_ov[c.id]?.unread ?? 0) > 0
                  ? Border(left: BorderSide(color: channelColor(c), width: 4))
                  : null,
              leading: Badge(
                isLabelVisible: (_ov[c.id]?.unread ?? 0) > 0,
                smallSize: 10,
                backgroundColor: Colors.red,
                child: CircleAvatar(
                  backgroundColor: channelColor(c).withValues(alpha: 0.15),
                  child: Icon(
                      c.name.toLowerCase().contains('resource')
                          ? Icons.folder_outlined
                          : (c.officerOnly ? Icons.campaign_outlined : Icons.forum_outlined),
                      color: channelColor(c)),
                ),
              ),
              selectedTileColor: channelColor(c).withValues(alpha: 0.10),
              selectedColor: channelColor(c),
              trailing: widget.me.isOfficer && !widget.wide
                  ? IconButton(
                      tooltip: 'Edit channel',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _editChannel(channel: c))
                  : null,
              title: Row(children: [
                Expanded(
                  child: Text(c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (_ov[c.id]?.unread ?? 0) > 0 ? const TextStyle(fontWeight: FontWeight.bold) : null),
                ),
                if (_ov[c.id]?.at != null)
                  Text(_ago(_ov[c.id]!.at!), style: Theme.of(context).textTheme.labelSmall),
              ]),
              subtitle: Row(children: [
                Expanded(
                  child: Text(
                    _ov[c.id]?.body == null
                        ? c.description
                        : '${names[_ov[c.id]!.author]?.split(' ').first ?? ''}: ${plainText(_ov[c.id]!.body!).replaceAll('\n', ' ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if ((_ov[c.id]?.unread ?? 0) > 0)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(color: channelColor(c), borderRadius: BorderRadius.circular(10)),
                    child: Text('${_ov[c.id]!.unread}',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
              ]),
              selected: widget.wide && _selected?.id == c.id,
              onTap: () {
                if (widget.wide) {
                  setState(() => _selected = c);
                  Future.delayed(const Duration(seconds: 2), _loadOverview);
                } else {
                  _push(c, names);
                }
              },
            ),
          if (widget.me.isOfficer)
            ListTile(leading: const Icon(Icons.add), title: const Text('New channel'), onTap: () => _editChannel()),
        ]);
        if (!widget.wide) return list;
        final sel = _selected ?? (channels.isEmpty ? null : channels.first);
        return Row(children: [
          SizedBox(width: 320, child: list),
          const VerticalDivider(width: 1),
          Expanded(
            child: sel == null
                ? const EmptyState('No channels yet')
                : Column(children: [
                    // the channel's colour band
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      color: channelColor(sel),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(sel.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                            if (sel.description.isNotEmpty)
                              Text(sel.description, style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
                          ]),
                        ),
                        if (widget.me.isOfficer)
                          IconButton(
                            tooltip: 'Edit channel',
                            color: Colors.white,
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _editChannel(channel: sel),
                          ),
                      ]),
                    ),
                    Expanded(
                      child: ChatView(
                          key: ValueKey(sel.id),
                          channel: sel,
                          me: widget.me,
                          names: names,
                          focusId: sel.id == widget.openChannelId ? widget.focusId : null),
                    ),
                  ]),
          ),
        ]);
      },
    );
  }
}

class ChatView extends StatefulWidget {
  final Channel channel;
  final Profile me;
  final Map<String, String> names;
  final String? focusId; // a post or comment to show first (from a notification)
  const ChatView({super.key, required this.channel, required this.me, required this.names, this.focusId});
  @override
  State<ChatView> createState() => _ChatViewState();
}


/// A channel. Normally a feed: the Head of Education posts, representatives comment under each
/// post. She can tag people, react, and edit or delete her posts. (A channel can still be set to
/// chat mode, where everyone writes.)
class _ChatViewState extends State<ChatView> {
  final _text = TextEditingController();
  final _title = TextEditingController();
  final _postTags = <String>{};
  bool _announcement = false;
  bool _sending = false;
  PlatformFile? _file;
  int _seenCount = -1;
  final _comment = <String, TextEditingController>{};
  final _commentTags = <String, Set<String>>{};
  final _expanded = <String>{}; // posts with all comments shown
  final _writing = <String>{}; // posts with the comment box open
  bool _focusApplied = false;
  int _limit = 80; // newest messages loaded; "Load older" raises it
  late Stream<List<Message>> _stream = Repo.messageStream(widget.channel.id, limit: _limit);
  late final Stream<List<Reaction>> _reactions = Repo.reactionStream(widget.channel.id);
  final _hidden = <String>{}; // deleted, waiting for Undo to run out

  void _loadOlder() => setState(() {
        _limit += 80;
        _stream = Repo.messageStream(widget.channel.id, limit: _limit);
      });

  bool get _feed => widget.channel.officerOnly;
  bool get _canPost => !widget.channel.officerOnly || widget.me.isOfficer;
  bool get _officer => widget.me.isOfficer;

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    for (final c in _comment.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Opening the channel (and every new message while it is open) counts as having seen it:
  /// reps see the Head of Education's posts, and everyone's notifications about this channel are read.
  void _markSeen(int count) {
    if (count == _seenCount) return;
    _seenCount = count;
    Repo.markChannelRead(widget.channel.id).then((_) => Badges.instance.refresh()).catchError((_) {});
  }

  List<String> _tagsIn(String text, Set<String> tags) => tagsIn(text, tags, widget.names);

  Future<void> _send() async {
    final text = withTitle(_officer ? _title.text : '', _text.text);
    if (text.isEmpty && _file == null) return;
    setState(() => _sending = true);
    final ok = await runAction(context, () async {
      String? path;
      if (_file?.bytes != null) path = await Repo.uploadChannelFile(_file!.name, _file!.bytes!);
      await Repo.sendMessage(widget.channel.id, text.isEmpty ? '📎 ${_file!.name}' : text,
          announcement: _officer && _announcement,
          filePath: path,
          fileName: _file?.name,
          mentions: _tagsIn(text, _postTags));
    });
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _text.clear();
        _title.clear();
        _file = null;
        _postTags.clear();
      }
    });
  }

  Future<void> _sendComment(Message post) async {
    final c = _comment[post.id];
    final text = c?.text.trim() ?? '';
    if (text.isEmpty) return;
    final tags = _tagsIn(text, _commentTags[post.id] ?? {});
    if (await runAction(context, () => Repo.sendMessage(widget.channel.id, text, parentId: post.id, mentions: tags))) {
      c!.clear();
      _commentTags.remove(post.id);
      setState(() {
        _expanded.add(post.id);
        _writing.remove(post.id);
      });
    }
  }

  /// Pick people to tag; "@Name" goes into the text
  Future<void> _tag(TextEditingController into, Set<String> tags) async {
    await pickTags(context, names: widget.names, meId: widget.me.id, into: into, tags: tags);
    setState(() {});
  }

  Future<void> _edit(Message m) async {
    final post = m.parentId == null;
    final (oldTitle, oldBody) = post ? splitTitle(m.body) : ('', m.body);
    final c = TextEditingController(text: oldBody.trim());
    final title = TextEditingController(text: oldTitle);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(post ? 'Edit post' : 'Edit comment'),
        content: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (post)
              TextField(
                controller: title,
                style: const TextStyle(fontWeight: FontWeight.w700),
                decoration: const InputDecoration(labelText: 'Title (optional)'),
              ),
            if (post) const SizedBox(height: 8),
            FormattedField(controller: c, autofocus: !post, minLines: 3, maxLines: 12),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
        ],
      ),
    );
    final text = withTitle(post ? title.text : '', c.text);
    if (ok != true || text.isEmpty || !mounted) return;
    await runAction(context, () => Repo.editMessage(m.id, text), success: 'Saved');
  }

  Future<void> _delete(Message m) async {
    final post = m.parentId == null;
    if (!post) {
      deleteWithUndo(context, 'Comment deleted', () => Repo.deleteMessage(m.id),
          hide: () => setState(() => _hidden.add(m.id)), restore: () => setState(() => _hidden.remove(m.id)));
      return;
    }
    if (await confirm(context, post ? 'Delete this post?' : 'Delete this comment?',
            post ? 'The post and all comments under it are deleted for everyone.' : 'The comment is deleted for everyone.',
            ok: 'Delete') &&
        mounted) {
      await runAction(context, () => Repo.deleteMessage(m.id), success: 'Deleted');
    }
  }

  Future<void> _pickFile() async {
    final r = await FilePicker.platform.pickFiles(withData: true);
    final f = r?.files.single;
    if (f == null) return;
    if ((f.size) > 20 * 1024 * 1024) return showSnack(context, 'Files up to 20 MB');
    setState(() => _file = f);
  }

  static bool _isImage(String name) => RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(name);

  /// A file as a tile: coloured type badge (PDF red, Word blue, Excel green, PowerPoint orange), name, open
  Widget _fileTile(Message m) {
    final t = Theme.of(context);
    final name = m.fileName ?? 'File';
    final ext = name.contains('.') ? name.split('.').last.toUpperCase() : 'FILE';
    final color = switch (ext) {
      'PDF' => Colors.red.shade700,
      'DOC' || 'DOCX' => Colors.blue.shade700,
      'XLS' || 'XLSX' || 'CSV' => Colors.green.shade700,
      'PPT' || 'PPTX' => Colors.orange.shade800,
      _ => Colors.blueGrey,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Material(
        color: t.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openFile(m),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Text(ext.length > 4 ? ext.substring(0, 4) : ext,
                    style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 6),
              Icon(Icons.open_in_new, size: 18, color: t.colorScheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _openFile(Message m) async {
    try {
      final url = await Repo.channelFileUrl(m.filePath!);
      await launchUrl(Uri.parse(url));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _showReads(Message m) async {
    final rows = await Repo.announcementReads(m.id);
    if (!mounted) return;
    final read = rows.where((r) => r['read_at'] != null).length;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Seen by $read of ${rows.length}'),
        content: SizedBox(
          width: 360,
          height: 360,
          child: ListView(children: [
            for (final r in rows)
              ListTile(
                dense: true,
                leading: Icon(r['read_at'] != null ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: r['read_at'] != null ? Colors.green : Colors.grey),
                title: Text((r['full_name'] ?? '') as String),
                subtitle: r['read_at'] == null ? null : Text(fmtDateTime(DateTime.parse(r['read_at'] as String).toLocal())),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  /// The text with tagged names highlighted
  Widget _body(Message m) => mentionText(context, m.body, m.mentions, widget.names);

  /// Emoji chips (tap to add/remove yours) and a button to add a reaction
  Widget _reactionBar(Message m, List<Reaction> all) => ReactionBar(
        reactions: [
          for (final r in all)
            if (r.messageId == m.id) (r.userId, r.emoji)
        ],
        meId: widget.me.id,
        names: widget.names,
        onToggle: (e, on) => Repo.react(m.id, e, on),
      );

  /// Author line, text, file, menu (edit/delete) and – for the Head of Education's own posts – "Seen by".
  Widget _content(Message m, List<Reaction> reactions, {bool showSeen = true, Widget? actions}) {
    final t = Theme.of(context);
    final mine = m.authorId == widget.me.id;
    final canDelete = mine || _officer;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        UserAvatar(id: m.authorId, name: widget.names[m.authorId] ?? '?', radius: m.parentId == null ? 16 : 12),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => showProfileCard(context, m.authorId, name: widget.names[m.authorId]),
                    child: Text(widget.names[m.authorId] ?? 'Someone',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
              TextSpan(
                  text: ' · ${fmtDateTime(m.createdAt)}'
                      '${m.isAnnouncement ? ' · announcement' : ''}${m.editedAt != null ? ' · edited' : ''}'),
            ]),
            style: t.textTheme.labelSmall,
          ),
        ),
        if (canDelete)
          SizedBox(
            height: 28,
            child: PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              iconSize: 18,
              tooltip: 'More',
              onSelected: (v) => v == 'edit' ? _edit(m) : _delete(m),
              itemBuilder: (_) => [
                if (mine) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ),
      ]),
      const SizedBox(height: 4),
      _body(m),
      if (m.filePath != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _isImage(m.fileName ?? m.filePath!) ? _ImageFile(path: m.filePath!) : _fileTile(m),
        ),
      Row(children: [
        Expanded(child: _reactionBar(m, reactions)),
        if (actions != null) actions,
        if (showSeen && _officer && (mine || m.isAnnouncement))
          TextButton.icon(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: () => _showReads(m),
              icon: const Icon(Icons.done_all, size: 16),
              label: const Text('Seen by')),
      ]),
    ]);
  }

  Widget _chat(List<Message> msgs, List<Reaction> reactions) {
    final t = Theme.of(context);
    if (msgs.isEmpty) return const EmptyState('No messages yet');
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(12),
      itemCount: msgs.length,
      itemBuilder: (context, i) {
        final m = msgs[msgs.length - 1 - i];
        final mine = m.authorId == widget.me.id;
        final bg = m.isAnnouncement
            ? softBg(context, Colors.amber)
            : (mine ? t.colorScheme.primaryContainer : t.colorScheme.surfaceContainerHighest);
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
              child: _content(m, reactions),
            ),
          ),
        );
      },
    );
  }

  Widget _commentBox(Message p) {
    final c = _comment.putIfAbsent(p.id, () => TextEditingController());
    return Row(children: [
      IconButton(
          tooltip: 'Tag people',
          icon: const Icon(Icons.alternate_email),
          onPressed: () => _tag(c, _commentTags.putIfAbsent(p.id, () => <String>{})),
        ),
      Expanded(
        child: TextField(
          controller: c,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Write a comment…'),
        ),
      ),
      IconButton(tooltip: 'Send comment', onPressed: () => _sendComment(p), icon: const Icon(Icons.send)),
    ]);
  }

  Widget _posts(List<Message> all, List<Reaction> reactions, {bool more = false}) {
    final t = Theme.of(context);
    final posts = all.where((m) => m.parentId == null).toList().reversed.toList(); // newest first
    final comments = <String, List<Message>>{};
    for (final m in all.where((m) => m.parentId != null)) {
      comments.putIfAbsent(m.parentId!, () => []).add(m);
    }
    // from a notification: that post first, highlighted, with its comments open
    final focus = all.where((m) => m.id == widget.focusId).toList();
    final focusPost = focus.isEmpty ? null : (focus.first.parentId ?? focus.first.id);
    if (focusPost != null) {
      final hit = posts.indexWhere((p) => p.id == focusPost);
      if (hit > 0) posts.insert(0, posts.removeAt(hit));
      if (!_focusApplied) {
        _focusApplied = true;
        _expanded.add(focusPost);
      }
    }
    final accent = channelColor(widget.channel);
    if (posts.isEmpty) {
      return EmptyState(
          _officer
              ? 'No posts yet. Write the first one in the box below – everyone in this channel gets a notification.'
              : 'No posts yet. When the Head of Education posts here, you get a notification.',
          icon: Icons.forum_outlined);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: posts.length + (more ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == posts.length) {
          return Center(
            child: TextButton.icon(
                onPressed: _loadOlder, icon: const Icon(Icons.history), label: const Text('Load older posts')),
          );
        }
        final p = posts[i];
        final list = comments[p.id] ?? const <Message>[];
        final open = _expanded.contains(p.id);
        final writing = _writing.contains(p.id);
        // folded: only the latest comment
        final shown = open || list.length <= 1 ? list : [list.last];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Card(
              color: p.isAnnouncement ? Color.alphaBlend(softBg(context, Colors.amber), t.cardColor) : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: p.id == focusPost
                    ? BorderSide(color: t.colorScheme.primary, width: 2)
                    : BorderSide(color: t.dividerColor.withValues(alpha: 0.4)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Container(
                decoration: BoxDecoration(border: Border(left: BorderSide(color: accent, width: 5))),
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (p.id == focusPost)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: StatusChip('From your notification', t.colorScheme.primary),
                    ),
                  _content(p, reactions,
                      actions: CommentActions(
                        count: list.length,
                        open: open,
                        onToggle: () => setState(() => open ? _expanded.remove(p.id) : _expanded.add(p.id)),
                        onComment: () => setState(() => writing ? _writing.remove(p.id) : _writing.add(p.id)),
                      )),
                  if (shown.isNotEmpty || writing) const Divider(height: 12),
                  if (!open && list.length > 1)
                    TextButton(
                      onPressed: () => setState(() => _expanded.add(p.id)),
                      child: Text('View all ${list.length} comments'),
                    ),
                  for (final m in shown)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
                      decoration: BoxDecoration(
                          color: t.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                          border: m.id == widget.focusId ? Border.all(color: t.colorScheme.primary, width: 2) : null),
                      child: _content(m, reactions, showSeen: false),
                    ),
                  if (open && list.length > 1)
                    TextButton(
                      onPressed: () => setState(() => _expanded.remove(p.id)),
                      child: const Text('Hide comments'),
                    ),
                  if (writing) _commentBox(p),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(
        child: StreamBuilder<List<Message>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!);
            if (!snap.hasData) return const SkeletonList();
            final msgs = snap.data!.where((m) => !_hidden.contains(m.id)).toList();
            final more = snap.data!.length >= _limit; // there may be older ones
            _markSeen(msgs.length);
            return StreamBuilder<List<Reaction>>(
              stream: _reactions,
              builder: (context, r) {
                final reactions = r.data ?? const <Reaction>[];
                return _feed
                    ? _posts(msgs, reactions, more: more)
                    : _chat(msgs.where((m) => m.parentId == null).toList(), reactions);
              },
            );
          },
        ),
      ),
      const Divider(height: 1),
      if (_canPost)
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(children: [
            if (_officer)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _announcement,
                onChanged: (v) => setState(() => _announcement = v ?? false),
                title: const Text('Announcement (highlighted)'),
              ),
            if (_officer)
              Padding(
                padding: const EdgeInsets.only(left: 96, right: 56, bottom: 4),
                child: TextField(
                  controller: _title,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  decoration: const InputDecoration(
                    isDense: true,
                    labelText: 'Title (optional) – shows big and bold',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            if (_file != null)
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  avatar: const Icon(Icons.attach_file, size: 16),
                  label: Text(_file!.name),
                  onDeleted: () => setState(() => _file = null),
                ),
              ),
            Row(children: [
              IconButton(tooltip: 'Attach file', onPressed: _pickFile, icon: const Icon(Icons.attach_file)),
              if (_officer)
                IconButton(
                    tooltip: 'Tag representatives',
                    onPressed: () => _tag(_text, _postTags),
                    icon: const Icon(Icons.alternate_email)),
              Expanded(
                child: FormattedField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 8,
                  decoration: InputDecoration(
                      hintText: _feed ? 'New post in ${widget.channel.name}…' : 'Write to ${widget.channel.name}…'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: _sending ? null : _send, icon: const Icon(Icons.send)),
            ]),
          ]),
        )
      else
        Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Only the Head of Education posts here – comment under her posts',
                style: Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}

class NotificationsPage extends StatefulWidget {
  final void Function(String link)? onOpen;
  const NotificationsPage({super.key, this.onOpen});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  final Stream<List<AppNotification>> _stream = Repo.notificationStream();

  @override
  void initState() {
    super.initState();
    // Opening the page counts as reading them: the bell's red counter goes away
    Repo.markAllNotificationsRead().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: StreamBuilder<List<AppNotification>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) return ErrorView(error: snap.error!);
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            if (list.isEmpty) return const EmptyState('Nothing yet');
            return ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) {
                final n = list[i];
                return ListTile(
                  leading: Icon(n.readAt == null ? Icons.circle : Icons.circle_outlined,
                      size: 12, color: Theme.of(context).colorScheme.primary),
                  title: Text(n.title, style: TextStyle(fontWeight: n.readAt == null ? FontWeight.bold : null)),
                  subtitle: Text('${plainText(n.body)}\n${fmtDateTime(n.createdAt)}'),
                  isThreeLine: true,
                  trailing: n.link != null && n.link!.startsWith('http') ? const Icon(Icons.open_in_new, size: 18) : null,
                  onTap: n.link == null
                      ? null
                      : () {
                          // a web link (e.g. the payslip in Fortnox) opens in the browser / app
                          if (n.link!.startsWith('http')) {
                            launchUrl(Uri.parse(n.link!), mode: LaunchMode.externalApplication);
                            return;
                          }
                          if (widget.onOpen == null) return;
                          Navigator.pop(context);
                          widget.onOpen!(n.link!);
                        },
                );
              },
            );
          },
        ),
      );
}

/// Bell icon with unread badge (live).
class NotificationBell extends StatefulWidget {
  final void Function(String link)? onOpen;
  const NotificationBell({super.key, this.onOpen});
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> with WidgetsBindingObserver {
  Stream<List<AppNotification>> _stream = Repo.notificationStream();
  int? _shownBadge;

  // The live connection can drop while the phone is locked or the app is in the background
  // (especially the iPhone web app). Read the list again when the app comes back and when a
  // push notification arrives while the app is open.
  void _refresh() {
    if (mounted) setState(() => _stream = Repo.notificationStream());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.instance.received.addListener(_refresh);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PushService.instance.received.removeListener(_refresh);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<AppNotification>>(
        stream: _stream,
        builder: (context, snap) {
          final unread = (snap.data ?? const <AppNotification>[]).where((n) => n.readAt == null).length;
          // Red number on the app icon (web version on iPhone; phones get it with each notification)
          if (snap.hasData && unread != _shownBadge) {
            _shownBadge = unread;
            setAppBadge(unread);
          }
          return IconButton(
            tooltip: 'Notifications',
            onPressed: () async {
              await Navigator.push(
                  context, MaterialPageRoute(builder: (_) => NotificationsPage(onOpen: widget.onOpen)));
              await Repo.markAllNotificationsRead().catchError((_) {});
              // read the list again so the counter is up to date
              _refresh();
            },
            icon: Badge(
              isLabelVisible: unread > 0,
              label: Text('$unread'),
              child: const Icon(Icons.notifications_outlined),
            ),
          );
        },
      );
}


/// A picture sent in a channel, shown in the post (tap to see it full size)
class _ImageFile extends StatefulWidget {
  final String path;
  const _ImageFile({required this.path});
  @override
  State<_ImageFile> createState() => _ImageFileState();
}

class _ImageFileState extends State<_ImageFile> {
  late final Future<String> _url = Repo.channelFileUrl(widget.path);
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
        future: _url,
        builder: (context, s) {
          if (!s.hasData) {
            return Container(
              height: 160,
              width: 260,
              decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
            );
          }
          return GestureDetector(
            onTap: () => showDialog(
              context: context,
              builder: (ctx) => GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: InteractiveViewer(child: Center(child: Image.network(s.data!))),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320, maxWidth: 520),
                child: Image.network(s.data!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ),
            ),
          );
        },
      );
}
