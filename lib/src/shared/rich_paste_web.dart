import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: when text with formatting is pasted (from Teams, Outlook, Word, a web page), it is turned
/// into simple marks – **bold**, *italic*, # title, - list, [text](link) – so links and bold text survive.
/// [onPaste] returns true when it put the text into a field; otherwise the normal paste happens.
bool _installed = false;

void enableRichPaste(bool Function(String text) onPaste) {
  try {
    globalContext['mdsuOnRichPaste'] = ((JSString text) => onPaste(text.toDart).toJS).toJS;
    if (_installed) return;
    _installed = true;
    final doc = globalContext['document'] as JSObject;
    final script = doc.callMethod<JSObject>('createElement'.toJS, 'script'.toJS);
    script['text'] = _script.toJS;
    (doc['head'] as JSObject).callMethod<JSAny?>('appendChild'.toJS, script);
  } catch (_) {
    // the normal paste still works
  }
}

const _script = r'''
(function (w) {
  var SKIP = { STYLE: 1, SCRIPT: 1, HEAD: 1, META: 1, TITLE: 1, LINK: 1, XML: 1 };
  var BLOCK = { P: 1, DIV: 1, LI: 1, UL: 1, OL: 1, TR: 1, TABLE: 1, BLOCKQUOTE: 1, H1: 1, H2: 1, H3: 1, H4: 1, H5: 1, H6: 1, SECTION: 1, ARTICLE: 1 };
  function isBold(el) {
    if (el.nodeName === 'B' || el.nodeName === 'STRONG') return true;
    var fw = (el.style && el.style.fontWeight) || '';
    return fw === 'bold' || fw === 'bolder' || parseInt(fw, 10) >= 600;
  }
  function isItalic(el) {
    if (el.nodeName === 'I' || el.nodeName === 'EM') return true;
    return !!(el.style && el.style.fontStyle === 'italic');
  }
  function wrapOne(s, mark) {
    var m = /^(\s*)([\s\S]*?)(\s*)$/.exec(s);
    if (!m[2] || /^(# |- |\d+\. )/.test(m[2])) return s; // titles are bold already
    return m[1] + mark + m[2] + mark + m[3];
  }
  // bold/italic around several lines or blocks: mark each line on its own
  function wrap(s, mark) {
    return s.split(/([\u0001\u0003\n])/).map(function (x) {
      return /^[\u0001\u0003\n]$/.test(x) ? x : wrapOne(x, mark);
    }).join('');
  }
  function conv(node, ctx) {
    if (node.nodeType === 3) return node.nodeValue.replace(/[\s ]+/g, ' ');
    if (node.nodeType !== 1) return '';
    var name = node.nodeName.toUpperCase();
    if (SKIP[name]) return '';
    if (name === 'BR') return '\n';
    if (name === 'IMG') return '';
    var heading = /^H[1-3]$/.test(name);
    var bold = !ctx.bold && !heading && isBold(node);
    var italic = !ctx.italic && isItalic(node);
    var inner = { bold: ctx.bold || bold || heading, italic: ctx.italic || italic, list: ctx.list };
    if (name === 'UL' || name === 'OL') inner.list = { ordered: name === 'OL', n: 0 };
    var s = '';
    for (var i = 0; i < node.childNodes.length; i++) s += conv(node.childNodes[i], inner);
    if (name === 'A') {
      var href = (node.getAttribute('href') || '').trim();
      var text = s.replace(/\s+/g, ' ').trim();
      if (/^mailto:/i.test(href)) {
        var mail = href.replace(/^mailto:/i, '').split('?')[0];
        s = (!text || text === mail) ? mail : '[' + text + '](' + href + ')';
      } else if (/^https?:\/\//i.test(href)) {
        s = (!text || text === href || text.replace(/\/$/, '') === href.replace(/\/$/, '')) ? href : '[' + text.replace(/[\[\]]/g, '') + '](' + href.replace(/\)/g, '%29') + ')';
      }
    }
    if (bold) s = wrap(s, '**');
    if (italic) s = wrap(s, '*');
    if (heading) s = '\u0001# ' + s.replace(/\s+/g, ' ').trim() + '\u0001';
    else if (name === 'LI') {
      var l = ctx.list || { ordered: false, n: 0 };
      l.n++;
      s = '\u0001' + (l.ordered ? l.n + '. ' : '- ') + s.trim() + '\u0001';
    } else if (BLOCK[name]) {
      // an empty paragraph is a blank line
      s = (/^[\s\u0001]*$/.test(s) && name !== 'UL' && name !== 'OL' && name !== 'TABLE' && name !== 'TR')
        ? '\u0001\u0003\u0001' : '\u0001' + s + '\u0001';
    }
    return s;
  }
  w.mdsuHtmlToMd = function (html) {
    var doc = new w.DOMParser().parseFromString(html, 'text/html');
    var out = conv(doc.body, { bold: false, italic: false, list: null });
    out = out.replace(/[ \u0001]*\u0001[ \u0001]*/g, '\n').replace(/\u0003/g, '');
    out = out.split('\n').map(function (x) { return x.replace(/^ +| +$/g, ''); }).join('\n');
    out = out.replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '');
    // nothing to keep? then let the normal paste happen
    if (!/\*\*|\]\(|(^|\n)(# |- |\d+\. )|\*[^\s*]/.test(out)) return null;
    return out;
  };
  w.document.addEventListener('paste', function (e) {
    try {
      if (!w.mdsuOnRichPaste || !e.clipboardData) return;
      var html = e.clipboardData.getData('text/html');
      if (!html) return;
      var md = w.mdsuHtmlToMd(html);
      if (md && w.mdsuOnRichPaste(md) === true) {
        e.preventDefault();
        e.stopImmediatePropagation();
      }
    } catch (err) { /* fall back to the normal paste */ }
  }, true);
})(window);
''';
