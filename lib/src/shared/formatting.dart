import 'package:flutter/material.dart';

import 'interactions.dart';
import 'rich_paste_stub.dart' if (dart.library.js_interop) 'rich_paste_web.dart';

/// Simple formatting in posts and messages, written as marks in the text:
///   **bold**   *italic*   # Title   - list item   [text](https://link)
/// The text field shows the marks; the post shows the formatting.

/// The text without the marks – for previews and notifications
String plainText(String s) => s
    .replaceAllMapped(RegExp(r'\[([^\]\n]+)\]\(([^)\s]+)\)'), (m) => m.group(1)!)
    .replaceAll('**', '')
    .replaceAllMapped(RegExp(r'(^|\n)#{1,3}\s+'), (m) => m.group(1)!)
    .replaceAllMapped(RegExp(r'(^|\n)\s*[-*]\s+'), (m) => '${m.group(1)!}• ')
    .replaceAllMapped(RegExp(r'(^|[^\w*])\*([^\s*][^*\n]*?)\*(?![\w*])'), (m) => '${m.group(1)!}${m.group(2)!}');

/// A post's title is kept as its first line, written "# Title"
String withTitle(String title, String body) {
  final t = title.replaceAll('\n', ' ').trim();
  final b = body.trim();
  if (t.isEmpty) return b;
  return b.isEmpty ? '# $t' : '# $t\n$b';
}

/// Splits "# Title\nrest" into (Title, rest); no title → ('', body)
(String, String) splitTitle(String body) {
  final m = RegExp(r'^(?:\*\*)?#{1,3}\s+([^\n]*?)(?:\*\*)?(?:\n|$)').firstMatch(body);
  if (m == null) return ('', body);
  return (m.group(1)!.trim(), body.substring(m.end));
}

/// Puts [text] where the cursor is (replacing a selection)
void insertAtCursor(TextEditingController c, String text) {
  final v = c.value;
  final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
  c.value = TextEditingValue(
    text: v.text.replaceRange(sel.start, sel.end, text),
    selection: TextSelection.collapsed(offset: sel.start + text.length),
  );
}

/// The field that has the cursor gets formatted pastes (web)
class _Paste {
  static TextEditingController? controller;
  static FocusNode? focus;
  static bool _on = false;

  static void ensure() {
    if (_on) return;
    _on = true;
    enableRichPaste((text) {
      final c = controller, f = focus;
      if (c == null || f == null || !f.hasFocus) return false;
      insertAtCursor(c, text);
      return true;
    });
  }
}

/// A text field with a small formatting bar (B, I, title, list, link) and a preview
class FormattedField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration? decoration;
  final int minLines;
  final int maxLines;
  final bool autofocus;
  final bool enabled;
  const FormattedField({
    super.key,
    required this.controller,
    this.decoration,
    this.minLines = 3,
    this.maxLines = 10,
    this.autofocus = false,
    this.enabled = true,
  });
  @override
  State<FormattedField> createState() => _FormattedFieldState();
}

class _FormattedFieldState extends State<FormattedField> {
  final _focus = FocusNode();
  bool _preview = false;

  TextEditingController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _Paste.ensure();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _Paste.controller = _c;
        _Paste.focus = _focus;
      }
    });
  }

  @override
  void dispose() {
    if (_Paste.focus == _focus) {
      _Paste.controller = null;
      _Paste.focus = null;
    }
    _focus.dispose();
    super.dispose();
  }

  TextSelection get _sel {
    final s = _c.selection;
    return s.isValid ? s : TextSelection.collapsed(offset: _c.text.length);
  }

  /// Bold / italic around the selection. Several lines: each line on its own (marks work within one line).
  /// Pressing it again on marked text takes the marks away.
  void _wrap(String mark) {
    final sel = _sel;
    final text = _c.text;
    final inner = text.substring(sel.start, sel.end);
    String one(String line) {
      final m = RegExp(r'^(\s*)(.*?)(\s*)$').firstMatch(line)!;
      final core = m.group(2)!;
      if (core.isEmpty) return line;
      // already marked → unmark
      if (core.length > 2 * mark.length && core.startsWith(mark) && core.endsWith(mark)) {
        return '${m.group(1)}${core.substring(mark.length, core.length - mark.length)}${m.group(3)}';
      }
      // keep "# " and "- " at the start of the line outside the marks
      final lead = RegExp(r'^(#{1,3}\s+|[-•]\s+|\d+[.)]\s+)').firstMatch(core)?.group(0) ?? '';
      final rest = core.substring(lead.length);
      if (rest.isEmpty) return line;
      return '${m.group(1)}$lead$mark$rest$mark${m.group(3)}';
    }

    final String changed;
    if (inner.isEmpty) {
      changed = '$mark$mark';
    } else {
      changed = inner.split('\n').map(one).join('\n');
    }
    _c.value = TextEditingValue(
      text: text.replaceRange(sel.start, sel.end, changed),
      selection: inner.isEmpty
          ? TextSelection.collapsed(offset: sel.start + mark.length)
          : TextSelection(baseOffset: sel.start, extentOffset: sel.start + changed.length),
    );
    _focus.requestFocus();
  }

  /// Adds (or removes) a mark at the start of every selected line
  void _linePrefix(String prefix) {
    final sel = _sel;
    final text = _c.text;
    final start = sel.start <= 0 ? 0 : text.lastIndexOf('\n', sel.start - 1) + 1;
    var end = text.indexOf('\n', sel.end);
    if (end < 0) end = text.length;
    final lines = text.substring(start, end).split('\n');
    final all = lines.every((l) => l.startsWith(prefix));
    final changed =
        lines.map((l) => all ? l.substring(prefix.length) : (l.startsWith(prefix) ? l : '$prefix$l')).join('\n');
    _c.value = TextEditingValue(
      text: text.replaceRange(start, end, changed),
      selection: TextSelection.collapsed(offset: start + changed.length),
    );
    _focus.requestFocus();
  }

  Future<void> _link() async {
    final sel = _sel;
    final label = TextEditingController(text: _c.text.substring(sel.start, sel.end));
    final url = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a link'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: label,
                decoration: const InputDecoration(labelText: 'Text to show', hintText: 'Help the library')),
            const SizedBox(height: 10),
            TextField(
              controller: url,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Link', hintText: 'https://…'),
              onSubmitted: (_) => Navigator.pop(ctx, true),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    var link = url.text.trim();
    final name = label.text.trim().replaceAll(RegExp(r'[\[\]]'), '');
    label.dispose();
    url.dispose();
    if (ok != true || link.isEmpty || !mounted) return;
    if (!RegExp(r'^(https?://|mailto:)', caseSensitive: false).hasMatch(link)) {
      link = link.contains('@') && !link.contains('/') ? 'mailto:$link' : 'https://$link';
    }
    _c.value = TextEditingValue(
      text: _c.text.replaceRange(sel.start, sel.end, name.isEmpty ? link : '[$name]($link)'),
      selection: TextSelection.collapsed(
          offset: sel.start + (name.isEmpty ? link.length : name.length + link.length + 4)),
    );
    _focus.requestFocus();
  }

  Widget _btn(IconData icon, String tip, VoidCallback onTap) => IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        iconSize: 20,
        onPressed: widget.enabled ? onTap : null,
        icon: Icon(icon),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        _btn(Icons.format_bold, 'Bold (select text first)', () => _wrap('**')),
        _btn(Icons.format_italic, 'Italic', () => _wrap('*')),
        _btn(Icons.title, 'Title line', () => _linePrefix('# ')),
        _btn(Icons.format_list_bulleted, 'List', () => _linePrefix('- ')),
        _btn(Icons.link, 'Link with text', _link),
        const SizedBox(width: 4),
        FilterChip(
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.visibility_outlined, size: 16),
          label: const Text('Preview'),
          selected: _preview,
          onSelected: (v) => setState(() => _preview = v),
        ),
      ]),
      TextField(
        controller: _c,
        focusNode: _focus,
        autofocus: widget.autofocus,
        enabled: widget.enabled,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        keyboardType: TextInputType.multiline,
        decoration: widget.decoration,
      ),
      if (_preview)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: t.colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => _c.text.trim().isEmpty
                ? Text('The post shows here as people will see it', style: t.textTheme.bodySmall)
                : Text.rich(mentionSpan(context, _c.text, const [], const {}, style: t.textTheme.bodyLarge)),
          ),
        ),
    ]);
  }
}
