// Мост редактора писем (HugeRTE) с приложением.
//
// Настройки — в <script type="application/json" id="ogn-config"> (не
// исполняется). Приложение → редактор: window.OgnEditor.set/insert/get/focus
// через evaluateJavascript (строки передаются как JSON — без ручного
// экранирования). Редактор → приложение: обработчики flutter_inappwebview
// ready / change / pickImage / failed.
(function () {
  'use strict';
  var cfg = {};
  try {
    cfg = JSON.parse(document.getElementById('ogn-config').textContent || '{}');
  } catch (e) {}

  var queue = [];
  var bridgeReady = false;
  function flush() {
    if (!window.flutter_inappwebview || !window.flutter_inappwebview.callHandler) return;
    bridgeReady = true;
    while (queue.length) {
      var m = queue.shift();
      try { window.flutter_inappwebview.callHandler(m[0], m[1]); } catch (e) {}
    }
  }
  function send(name, arg) {
    queue.push([name, arg === undefined ? null : arg]);
    if (bridgeReady || window.flutter_inappwebview) flush();
  }
  window.addEventListener('flutterInAppWebViewPlatformReady', flush);

  var ed = null;
  var timer = null;
  var lastSent = null;
  function changed() {
    if (timer) clearTimeout(timer);
    timer = setTimeout(function () {
      timer = null;
      if (!ed) return;
      var html = ed.getContent();
      if (html === lastSent) return;
      lastSent = html;
      send('change', html);
    }, 350);
  }

  // Высота текста письма (2.6.8, замечание владельца 22.11.2026: при ответе
  // свёрнутое «Исходное письмо» стояло почти внизу экрана, под пустым полем):
  // приложение ставит окну редактора высоту по тексту — до своего предела,
  // дальше текст прокручивается внутри, как раньше.
  // @-упоминание (2.7.5, просьба владельца «доделать @ФИО»): «@» и начало
  // имени перед курсором — приложению ('mention', '@запрос'), оно
  // показывает подходящих людей; ушли с упоминания — ('mention', '').
  var lastMention = '';
  function mentionQuery() {
    try {
      var rng = ed.selection.getRng();
      if (!rng || !rng.collapsed) return null;
      var node = rng.startContainer;
      if (!node || node.nodeType !== 3) return null;
      if (ed.dom.getParent(node, 'a')) return null;
      var text = node.data.substring(0, rng.startOffset);
      var m = /(^|[\s\u00a0(\[«"'])@([^\s\u00a0@<>]{0,30}(?:[\s\u00a0][^\s\u00a0@<>]{1,30})?)$/.exec(text);
      return m ? m[2] : null;
    } catch (e) { return null; }
  }
  function mentionCheck() {
    if (!ed) return;
    var q = mentionQuery();
    var v = q === null ? '' : '@' + q.replace(/\u00a0/g, ' ');
    if (v === lastMention) return;
    lastMention = v;
    send('mention', v);
  }
  function esc(s) {
    return String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  // Последнее место курсора в тексте (диктовка, 27.12.2026): клавиатуру на
  // время диктовки прячем, а с ней уходит и выделение документа. Range живой —
  // правки текста его сдвигают сами.
  var lastRng = null;
  function keepRng() {
    try {
      if (!ed || !ed.hasFocus()) return;
      var s = ed.getWin().getSelection();
      if (!s || !s.rangeCount) return;
      var r = s.getRangeAt(0);
      if (ed.getBody().contains(r.startContainer)) lastRng = r.cloneRange();
    } catch (e) {}
  }
  // Выделение, снятое [blur] (фокус ушёл в тему, адресаты или шторку):
  // кнопка панели применяется к тому, что было выбрано, а не к началу письма
  // (01.01.2027). Возвращается один раз и только пока этот текст на месте.
  var kept = null;
  function keepForToolbar(s) {
    if (!s || !s.rangeCount) return;
    var r = s.getRangeAt(0);
    if (ed.getBody().contains(r.startContainer) && ed.getBody().contains(r.endContainer)) {
      kept = { rng: r.cloneRange(), text: r.toString() };
    }
  }
  function restoreKept() {
    var k = kept;
    kept = null;
    try {
      if (!k || !ed) return;
      var body = ed.getBody();
      if (!body.contains(k.rng.startContainer) || !body.contains(k.rng.endContainer) || k.rng.toString() !== k.text) return;
      ed.focus();
      ed.selection.setRng(k.rng);
      ed.nodeChanged();
    } catch (e) {}
  }
  // Выбран текст с разными шрифтами или размерами — на панели «—», а не
  // шрифт начала выделения (01.01.2027). Смотрим порциями по 300 кусков
  // текста, чтобы не задерживать набор; пока проверено не всё, на панели тоже
  // «—»: до ревью 01.01.2027 отличие дальше 300-го куска не замечалось.
  var mixedTimer = null;
  var mixedRun = 0;
  var MIXED = { fontfamily: 'fontFamily', fontsize: 'fontSize' };
  function mixedLabel(name) {
    return document.querySelector('[data-mce-name="' + name + '"] .tox-tbtn__select-label');
  }
  function mixedLabels() {
    if (mixedTimer) clearTimeout(mixedTimer);
    var run = ++mixedRun;
    mixedTimer = setTimeout(function () {
      mixedTimer = null;
      try {
        if (!ed || ed.selection.isCollapsed()) return;
        var r = ed.selection.getRng();
        var win = ed.getWin();
        var root = r.commonAncestorContainer;
        if (root.nodeType === 3) return;
        var walk = ed.getDoc().createTreeWalker(root, 4);
        // Начать с начала выделения, а не с начала письма.
        var first = r.startContainer.nodeType === 3 ? r.startContainer : r.startContainer.childNodes[r.startOffset];
        if (first && first !== root && root.contains(first)) walk.currentNode = first;
        var n = first && first.nodeType === 3 && root.contains(first) ? first : walk.nextNode();
        var seen = {};
        var mixed = {};
        var shown = {};
        var part = function () {
          // Выделение сменилось — прежняя проверка не нужна.
          if (run !== mixedRun || !ed) return;
          try {
            for (var i = 0; n && i < 300; n = walk.nextNode(), i++) {
              if (!r.intersectsNode(n)) {
                if (r.comparePoint(n, 0) > 0) n = null;
                if (!n) break;
                continue;
              }
              if (!plain(n.data)) continue;
              if (n === r.startContainer && r.startOffset >= n.length) continue;
              if (n === r.endContainer && r.endOffset === 0) continue;
              var cs = win.getComputedStyle(n.parentNode);
              for (var k in MIXED) {
                var v = cs[MIXED[k]];
                if (seen[k] === undefined) seen[k] = v;
                else if (seen[k] !== v) mixed[k] = true;
              }
              if (mixed.fontfamily && mixed.fontsize) n = null;
              if (!n) break;
            }
            for (var name in MIXED) {
              var label = mixedLabel(name);
              if (!label) continue;
              if (n || mixed[name]) {
                if (shown[name] === undefined) shown[name] = label.textContent;
                label.textContent = '\u2014';
              } else if (shown[name] !== undefined) {
                label.textContent = shown[name];
              }
            }
            if (n) setTimeout(part, 0);
          } catch (e) {}
        };
        part();
      } catch (e) {}
    }, 0);
  }
  function textRng() {
    var body = ed.getBody();
    if (lastRng && body.contains(lastRng.startContainer)) return lastRng;
    // Текста ещё не касались — на строку под приветствием, как focusText.
    var g = body.querySelector('#ogn-greeting');
    var first = g ? g.nextElementSibling : body.firstElementChild;
    var next = first && first.nextElementSibling;
    var line = next && next.id !== 'ogn-signature' && !(first.textContent || '').trim() ? next : first;
    var r = ed.getDoc().createRange();
    if (!line || line.id === 'ogn-signature') {
      var div = ed.getDoc().createElement('div');
      body.insertBefore(div, line || (g ? g.nextSibling : body.firstChild));
      line = div;
    }
    r.selectNodeContents(line);
    r.collapse(!(line.textContent || '').trim());
    lastRng = r;
    return r;
  }

  // Место для шаблона (28.12.2026, замечание владельца: в нетронутом письме
  // курсор стоит в начале, и шаблон вставал перед приветствием). Курсор в
  // приветствии или подписи — на строку под приветствием, а если текст уже
  // есть — на новую строку после него.
  function ownRng() {
    var body = ed.getBody();
    var r = textRng();
    var g = body.querySelector('#ogn-greeting');
    var s = body.querySelector('#ogn-signature');
    function at(node, off, after, before) {
      if (after && (after.contains(node) || (node === body && after.parentNode === body && off <= childIndex(after)))) return true;
      return !!(before && (before.contains(node) || (node === body && before.parentNode === body && off > childIndex(before))));
    }
    if (!at(r.startContainer, r.startOffset, g, s)) {
      // Выделено вместе с подписью — она остаётся.
      if (!r.collapsed && at(r.endContainer, r.endOffset, g, s)) r.collapse(true);
      return r;
    }
    var last = s ? s.previousElementSibling : body.lastElementChild;
    // Цитата, перенесённая в редактор («Изменить цитату»), — не свой текст.
    var quote = body.querySelector('#divRplyFwdMsg');
    while (quote && quote.parentNode !== body) quote = quote.parentNode;
    if (quote && !(s && childIndex(s) < childIndex(quote))) last = quote.previousElementSibling;
    while (last && last !== g && !plain(last.textContent)) last = last.previousElementSibling;
    lastRng = null;
    if (last && last !== g) {
      var div = ed.getDoc().createElement('div');
      div.appendChild(ed.getDoc().createElement('br'));
      last.parentNode.insertBefore(div, last.nextSibling);
      lastRng = ed.getDoc().createRange();
      lastRng.setStart(div, 0);
      lastRng.collapse(true);
    }
    r = textRng();
    if (ed.hasFocus()) ed.selection.setRng(r.cloneRange());
    return r;
  }

  // Текст куска письма: перенос строки — «\n», неразрывный пробел — пробел.
  function rangeText(part) {
    var box = ed.getDoc().createElement('div');
    box.appendChild(part.nodeType === 1 ? part.cloneNode(true) : part);
    var br = box.querySelectorAll('br');
    for (var i = 0; i < br.length; i++) br[i].parentNode.replaceChild(ed.getDoc().createTextNode('\n'), br[i]);
    return (box.textContent || '').replace(/\u00a0/g, ' ').replace(/[\ufeff\u200b]/g, '');
  }
  // Где начинается [cut], стоящий прямо перед курсором: [узел, место]; null —
  // перед курсором другой текст.
  function before(r, cut) {
    var node = r.startContainer;
    var off = r.startOffset;
    var i = cut.length;
    while (i > 0) {
      if (node.nodeType === 3) {
        while (off > 0 && i > 0) {
          var c = node.data.charAt(off - 1);
          if (c === '\ufeff' || c === '\u200b') { off--; continue; }
          if ((c === '\u00a0' ? ' ' : c) !== cut.charAt(i - 1)) return null;
          off--;
          i--;
        }
        if (i === 0) break;
      } else if (off > 0) {
        var ch = node.childNodes[off - 1];
        if (ch.nodeName === 'BR') {
          if (cut.charAt(i - 1) !== '\n') return null;
          off--;
          i--;
        } else if (ch.nodeType === 3) {
          node = ch;
          off = ch.length;
        } else if (ch.nodeType === 1 && !ed.dom.isBlock(ch)) {
          node = ch;
          off = ch.childNodes.length;
        } else {
          return null;
        }
        continue;
      }
      if (node === ed.getBody() || ed.dom.isBlock(node)) return null;
      off = childIndex(node);
      node = node.parentNode;
    }
    return [node, off];
  }

  // Шрифт приветствия (28.12.2026, отзыв пользователя: в письме выбран свой
  // шрифт, а приветствие осталось в «Стиле текста» ящика — письмо в двух
  // шрифтах). Приветствие идёт за шрифтом и размером начала письма. Цвет и
  // начертание — только там, где выбраны.
  var greetProps = { fontname: 'font-family', fontsize: 'font-size' };
  function plain(s) { return String(s || '').replace(/[\s\u00a0\ufeff\u200b]/g, ''); }
  // Текст от начала [a] до начала [b]; [a], [b] — [узел, место].
  function between(a, b) {
    var r = ed.getDoc().createRange();
    r.setStart(a[0], a[1]);
    r.setEnd(b[0], b[1]);
    return plain(r.toString());
  }
  function childIndex(n) { return Array.prototype.indexOf.call(n.parentNode.childNodes, n); }
  // Шрифт выбран для приветствия целиком: курсор в нём или выделено всё; для
  // начала письма: до курсора своего текста нет или выделен весь свой текст.
  // Слово посреди письма на приветствие не влияет.
  function greetingFollows(g) {
    var body = ed.getBody();
    var rng = ed.selection.getRng();
    var from = [rng.startContainer, rng.startOffset];
    var to = [rng.endContainer, rng.endOffset];
    if (g.contains(rng.startContainer)) {
      if (rng.collapsed) return true;
      if (between([g, 0], from)) return false;
      return !g.contains(rng.endContainer) || !between(to, [g, g.childNodes.length]);
    }
    var sig = body.querySelector('#ogn-signature');
    if (sig && sig.contains(rng.startContainer)) return false;
    var start = [body, childIndex(g) + 1];
    var end = sig && sig.parentNode === body ? [body, childIndex(sig)] : [body, body.childNodes.length];
    if (between(start, from)) return false;
    return rng.collapsed || !between(to, end);
  }
  function fontPicked(e) {
    try {
      var prop = greetProps[String(e.command || '').toLowerCase()];
      var g = prop && e.value && ed.getBody().querySelector('#ogn-greeting');
      if (g && g.parentNode === ed.getBody() && greetingFollows(g)) ed.dom.setStyle(g, prop, e.value);
    } catch (err) {}
  }
  // Приветствие добавили в уже начатое письмо — шрифтом его первой строки.
  function startFont(g) {
    try {
      var w = ed.getDoc().createTreeWalker(ed.getBody(), 4);
      var n;
      while ((n = w.nextNode())) {
        if (g.contains(n) || !plain(n.data)) continue;
        if (ed.dom.getParent(n, '#ogn-signature')) return;
        for (var k in greetProps) {
          for (var p = n.parentNode; p && p !== ed.getBody(); p = p.parentNode) {
            var v = ed.dom.getStyle(p, greetProps[k]);
            if (v) { ed.dom.setStyle(g, greetProps[k], v); break; }
          }
        }
        return;
      }
    } catch (e) {}
  }

  var hTimer = null;
  var lastH = 0;
  function measure() {
    if (hTimer) clearTimeout(hTimer);
    hTimer = setTimeout(function () {
      hTimer = null;
      try {
        if (!ed || !ed.getBody()) return;
        var body = ed.getBody();
        var win = ed.getWin();
        var cs = win.getComputedStyle(body);
        var last = body.lastElementChild;
        var bottom = last ? last.getBoundingClientRect().bottom + (win.scrollY || win.pageYOffset || 0) : 0;
        var h = bottom + (parseFloat(cs.paddingBottom) || 0) + (parseFloat(cs.marginBottom) || 0);
        var head = document.querySelector('.tox-editor-header');
        if (head && head.offsetParent !== null) h += head.offsetHeight;
        h = Math.ceil(h);
        if (Math.abs(h - lastH) < 4) return;
        lastH = h;
        send('height', h);
      } catch (e) {}
    }, 150);
  }

  window.OgnEditor = {
    set: function (html) {
      if (!ed) return;
      ed.setContent(html || '');
      ed.undoManager.clear();
      ed.undoManager.add();
      lastSent = ed.getContent();
    },
    // Замена текста с возможностью отменить (перевод своего письма, 1.9.x):
    // в отличие от set, история отмены не сбрасывается — «Отменить» в
    // редакторе возвращает исходный текст.
    setUndoable: function (html) {
      if (!ed) return;
      ed.undoManager.transact(function () { ed.setContent(html || ''); });
      changed();
    },
    insert: function (html) {
      if (!ed) return;
      ed.insertContent(html || '');
      changed();
    },
    append: function (html) {
      if (!ed) return;
      ed.setContent(ed.getContent() + (html || ''));
      changed();
    },
    // Команда оформления из меню выделения (жирный, курсив, подчёркнутый,
    // без оформления, отмена). Повторное применение снимает оформление.
    exec: function (cmd) {
      if (!ed) return;
      var allowed = { Bold: 1, Italic: 1, Underline: 1, RemoveFormat: 1, Undo: 1, Redo: 1 };
      if (!allowed[cmd]) return;
      ed.focus();
      ed.execCommand(cmd);
      changed();
    },
    get: function () { return ed ? ed.getContent() : ''; },
    // Упоминание вместо «@запроса» перед курсором — как у Outlook:
    // <a href="mailto:…" id="OWAAM…">@Имя</a> (Outlook и OWA узнают в
    // нём упоминание).
    insertMention: function (name, email) {
      if (!ed) return;
      try {
        var rng = ed.selection.getRng();
        var node = rng.startContainer, off = rng.startOffset;
        if (node && node.nodeType === 3) {
          var at = node.data.substring(0, off).lastIndexOf('@');
          if (at >= 0) {
            var r = ed.dom.createRng();
            r.setStart(node, at);
            r.setEnd(node, off);
            ed.selection.setRng(r);
          }
        }
        var id = 'OWAAM' + Date.now().toString(16) + Math.random().toString(16).slice(2, 10);
        ed.selection.setContent('<a href="mailto:' + esc(email) + '" id="' + id + '">@' + esc(name) + '</a>&nbsp;');
      } catch (e) {}
      lastMention = '';
      send('mention', '');
      changed();
    },
    // Диктовка (27.12.2026): что вокруг курсора — по этому приложение решает,
    // нужны ли пробел, заглавная буква и точка в конце, пустое ли ещё письмо и
    // что уже сказано в приветствии и подписи. [own] — для шаблона: курсор
    // сначала уходит из приветствия и подписи в свой текст.
    dictatePlace: function (own_) {
      try {
        if (!ed) return '';
        var body = ed.getBody();
        var r = own_ ? ownRng() : textRng();
        var top = ed.dom.getParent(r.startContainer, function (e) { return e.nodeType === 1 && ed.dom.isBlock(e); }) || body;
        var left = ed.getDoc().createRange();
        left.selectNodeContents(top);
        left.setEnd(r.startContainer, r.startOffset);
        var right = ed.getDoc().createRange();
        right.selectNodeContents(top);
        right.setStart(r.endContainer, r.endOffset);
        var own = body.cloneNode(true);
        var parts = ['ogn-greeting', 'ogn-signature'].map(function (id) {
          var e = own.querySelector('#' + id);
          var t = e ? rangeText(e) : '';
          if (e) e.parentNode.removeChild(e);
          return t;
        });
        return JSON.stringify({
          before: rangeText(left.cloneContents()).split('\n').pop(),
          after: rangeText(right.cloneContents()).split('\n')[0],
          greeting: parts[0],
          signature: parts[1],
          empty: !plain(own.textContent) && !own.querySelector('img,table')
        });
      } catch (e) { return ''; }
    },
    // Организация запретила копировать письма (block_copy), а цитату перенесли
    // в редактор («Изменить цитату»): выделение, задевшее её, не копируется и
    // не перетаскивается. Своё копируется как обычно.
    guardQuote: function () {
      if (!ed || ed.ognGuard) return;
      ed.ognGuard = true;
      ed.on('copy cut dragstart', function (e) {
        var quote = ed.getBody().querySelector('#divRplyFwdMsg');
        var r = ed.selection.getRng();
        if (!quote || r.collapsed || r.comparePoint(quote, 0) > 0) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        send('copyDenied');
      }, true);
    },
    // Вставить продиктованное на место курсора; «\n» — новая строка. Перед
    // курсором сначала убирается [cut] — конец прежнего текста диктовки,
    // который изменился (знак, запятая, замена слова). Там другое — текст
    // правили руками: ничего не меняется, ответ false. Без ed.focus(): фокус
    // открыл бы клавиатуру посреди диктовки.
    // [live] — фразу ещё говорят: шаг «Отменить» добавит законченная.
    dictate: function (text, cut, live) {
      if (!ed || !(text || cut)) return true;
      var done = true;
      try {
        var start = null;
        if (cut) {
          var at = textRng();
          start = at.collapsed ? before(at, cut) : null;
          if (!start) return false;
        }
        ed.undoManager[live ? 'ignore' : 'transact'](function () {
          var doc = ed.getDoc();
          var r = textRng();
          if (start) r.setStart(start[0], start[1]);
          if (!r.collapsed) r.deleteContents();
          // Не внутрь ссылки или упоминания, а после них.
          var link = ed.dom.getParent(r.startContainer, 'a');
          if (link) { r.setStartAfter(link); r.collapse(true); }
          if (r.startContainer === ed.getBody()) {
            var div = doc.createElement('div');
            r.insertNode(div);
            r.selectNodeContents(div);
            r.collapse(true);
          }
          var parts = String(text).split('\n');
          for (var i = 0; i < parts.length; i++) {
            var node = i > 0 ? doc.createElement('br') : null;
            if (node) { r.insertNode(node); r.setStartAfter(node); r.collapse(true); }
            if (parts[i]) {
              node = doc.createTextNode(parts[i]);
              r.insertNode(node);
              r.setStart(node, node.length);
              r.collapse(true);
            }
          }
          lastRng = r;
          var el = r.startContainer.nodeType === 1 ? r.startContainer : r.startContainer.parentNode;
          if (el && el.scrollIntoView) el.scrollIntoView({ block: 'nearest' });
          if (ed.hasFocus()) ed.selection.setRng(r.cloneRange());
        });
      } catch (e) { done = false; }
      ed.nodeChanged();
      changed();
      measure();
      return done;
    },
    focus: function () { if (ed) ed.focus(); },
    // Фокус ушёл в поле приложения (тема, адресаты): убрать курсор и
    // выделение из окна редактора — иначе курсоров видно два.
    blur: function () {
      try {
        // Текст редактора — во внутреннем фрейме: выделение и фокус — его.
        var w = ed && ed.getWin ? ed.getWin() : null;
        var inner = w && w.getSelection ? w.getSelection() : null;
        if (inner) { keepForToolbar(inner); inner.removeAllRanges(); }
        if (ed && ed.getBody()) ed.getBody().blur();
        if (w && w.blur) w.blur();
        var sel = window.getSelection && window.getSelection();
        if (sel) sel.removeAllRanges();
        if (document.activeElement && document.activeElement.blur) document.activeElement.blur();
      } catch (e) {}
    },
    // Окно редактора сдвинулось на экране (лист прокрутили, над редактором
    // появилась или исчезла строка), а «капля» Android под курсором осталась
    // на прежнем месте: печатаешь в одной строке, а капля — в другой
    // (замечание 27.10.2026). Выделение переустанавливается — капля прячется,
    // курсор остаётся там, где идёт ввод; следующее касание покажет её верно.
    refreshSelection: function () {
      try {
        if (!ed || !ed.hasFocus()) return;
        var w = ed.getWin();
        var s = w && w.getSelection ? w.getSelection() : null;
        if (!s || !s.rangeCount) return;
        var r = s.getRangeAt(0).cloneRange();
        s.removeAllRanges();
        (w.requestAnimationFrame || setTimeout)(function () {
          try { s.addRange(r); } catch (e) {}
        });
      } catch (e) {}
    },
    // Приветствие (абзац #ogn-greeting) меняется вслед за получателями, но
    // только пока пользователь его не правил: текст должен совпадать с
    // прежним автоматическим. previous == null — вариант выбран кнопкой
    // «Приветствие»: строка заменяется в любом случае, а если её нет
    // (выбирали «Без приветствия» или стёрли) — вставляется первой.
    // Пустой text — блок убирается.
    setGreeting: function (text, previous) {
      if (!ed) return;
      var body = ed.getBody();
      var el = body.querySelector('#ogn-greeting');
      // Сравнение — без учёта пробелов и переносов: в приветствии могут быть
      // строки (21.11.2026), а textContent переносы <br> теряет.
      var norm = function (s) { return String(s).replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim(); };
      if (el && previous != null) {
        var cur = norm(el.innerText != null ? el.innerText : (el.textContent || ''));
        if (cur !== norm(previous) && norm(el.textContent || '') !== norm(String(previous).replace(/\n/g, ''))) return;
      }
      if (!text) {
        if (el && el.parentNode) el.parentNode.removeChild(el);
        changed();
        return;
      }
      if (!el) {
        if (previous != null && String(previous).trim() !== '') return;
        body.insertAdjacentHTML('afterbegin', '<div id="ogn-greeting"></div>');
        el = body.querySelector('#ogn-greeting');
        if (!el) return;
        startFont(el);
      }
      // Переносы строк приветствия — <br> (замечание владельца 21.11.2026:
      // «Доброе утро» и дата сливались в одну строку).
      el.textContent = '';
      var lines = String(text).split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (i > 0) el.appendChild(el.ownerDocument.createElement('br'));
        el.appendChild(el.ownerDocument.createTextNode(lines[i]));
      }
      changed();
    },
    // Подпись (блок #ogn-signature) — замена при смене ящика «От».
    setSignature: function (html) {
      if (!ed) return;
      var el = ed.getBody().querySelector('#ogn-signature');
      if (!el) {
        if (!html) return;
        ed.getBody().insertAdjacentHTML('beforeend', '<div><br></div><div id="ogn-signature">' + html + '</div>');
      } else if (!html) {
        el.parentNode.removeChild(el);
      } else {
        el.innerHTML = html;
      }
      changed();
    },
    // Панель форматирования: на телефоне по умолчанию скрыта (шрифт задан
    // стилем аккаунта), открывается кнопкой «Aa» на экране письма.
    toolbar: function (show) {
      document.documentElement.classList.toggle('ogn-notoolbar', !show);
      // Панель, скрытая при запуске, пересчитывает ширину кнопок (иначе часть
      // кнопок пряталась в «…» по размеру, измеренному скрытой).
      if (show) window.dispatchEvent(new Event('resize'));
    },
    // Свой шрифт пользователя (27.12.2026): файл — в стили текста и панели
    // (название в списке шрифтов — его же начертанием). В письмо не попадает.
    addFont: function (name, uri) {
      if (!ed || !/^data:font\/ttf;base64,[A-Za-z0-9+\/=]+$/.test(uri)) return;
      var css = '@font-face{font-family:"' + String(name).replace(/["\\<>]/g, '') + '";src:url(' + uri + ');}';
      try { ed.dom.addStyle(css); } catch (e) {}
      var st = document.createElement('style');
      st.textContent = css;
      document.head.appendChild(st);
    },
    // Стиль текста аккаунта (шрифт, размер) — при смене ящика «От».
    setBodyStyle: function (css) {
      if (!ed) return;
      ed.getBody().setAttribute('style', css || '');
    },
    // Курсор — на среднюю из трёх пустых строк после приветствия.
    focusText: function () {
      if (!ed) return;
      ed.focus();
      var g = ed.getBody().querySelector('#ogn-greeting');
      var first = g ? g.nextElementSibling : ed.getBody().firstChild;
      var target = first && first.nextElementSibling && first.nextElementSibling.id !== 'ogn-signature'
        ? first.nextElementSibling : first;
      if (target) {
        try {
          // Быстрый ответ уже вставлен — курсор в конец его текста.
          if (target.textContent && target.textContent.trim()) {
            ed.selection.select(target, true);
            ed.selection.collapse(false);
          } else {
            ed.selection.setCursorLocation(target, 0);
          }
        } catch (e) {}
      }
    },
  };

  var dark = !!cfg.dark;
  var plugins = 'lists advlist link autolink table charmap searchreplace';
  // Самое нужное — первым: остальное уходит в «…» (sliding).
  var toolbar = 'bold italic underline forecolor | fontfamily | fontsize | bullist numlist | link ognimage | ' +
    'removeformat undo redo | backcolor blocks | alignleft aligncenter alignright | ' +
    'outdent indent table | charmap searchreplace';

  try {
    hugerte.init({
      selector: '#ogn-editor',
      language: cfg.lang && cfg.lang !== 'en' ? cfg.lang : undefined,
      skin: false,
      content_css: false,
      content_style: (cfg.contentCss || '') + (cfg.extraCss || ''),
      height: '100%',
      resize: false,
      menubar: false,
      statusbar: false,
      promotion: false,
      branding: false,
      plugins: plugins,
      toolbar: toolbar,
      toolbar_mode: 'sliding',
      toolbar_sticky: true,
      contextmenu: false,
      browser_spellcheck: true,
      placeholder: cfg.placeholder || '',
      // Ссылки и адреса — как есть, без «относительных» путей от about:blank.
      convert_urls: false,
      relative_urls: false,
      remove_script_host: false,
      link_assume_external_targets: 'https',
      link_target_list: false,
      link_title: false,
      // Безопасность: очистка DOMPurify, внедрённые объекты — в безопасный вид,
      // фреймы — в песочнице. Скрипты из текста письма не выполняются.
      xss_sanitization: true,
      convert_unsafe_embeds: true,
      sandbox_iframes: true,
      allow_script_urls: false,
      // Вставка: картинки из буфера — встроенными (data:), без загрузки.
      paste_data_images: true,
      automatic_uploads: false,
      images_file_types: 'jpeg,jpg,png,gif,webp,bmp',
      table_default_styles: { 'border-collapse': 'collapse', width: '100%' },
      table_default_attributes: { border: '1', cellpadding: '4' },
      // Строки — блоками div, как в Gmail и Outlook: у получателя нет лишних
      // отступов абзацев, и письмо выглядит так же, как при наборе.
      forced_root_block: 'div',
      font_family_formats: cfg.fonts || undefined,
      font_size_formats: '8pt 9pt 10pt 11pt 12pt 14pt 16pt 18pt 24pt 36pt',
      setup: function (editor) {
        ed = editor;
        editor.ui.registry.addButton('ognimage', {
          icon: 'image',
          tooltip: cfg.imageTooltip || 'Image',
          onAction: function () { send('pickImage'); },
        });
        // Сочетания клавиш компьютера и клавиатуры планшета (1.8.13):
        // Ctrl+Enter (⌘+Enter на Mac) — отправить, Ctrl+S — сохранить
        // черновик. Клавиши во встроенном браузере до приложения не доходят.
        editor.addShortcut('meta+13', '', function () { send('key', 'send'); });
        editor.addShortcut('meta+83', '', function () { send('key', 'save'); });
        editor.on('init', function () {
          if (cfg.bodyStyle) editor.getBody().setAttribute('style', cfg.bodyStyle);
          lastSent = editor.getContent();
          send('ready');
          measure();
          // Картинка догрузилась — текст стал выше.
          try { editor.getBody().addEventListener('load', measure, true); } catch (e) {}
          try { editor.getWin().addEventListener('resize', measure); } catch (e) {}
        });
        // Размер на панели — выбранный, а не увеличенный для показа
        // (02.01.2027): окно масштабирует текст само, и размер из браузера
        // получается «12 pt» вместо 11. Во сколько раз — по пробной строке.
        editor.on('init', function () {
          editor.editorCommands.addQueryValueHandler('FontSize', function () {
            var body = editor.getBody();
            var at = editor.selection.getStart(true) || body;
            for (var n = at; n && n.style; n = n.parentNode) {
              if (n.style.fontSize) return n.style.fontSize;
              if (n === body) break;
            }
            var win = editor.getWin();
            var probe = editor.getDoc().createElement('span');
            probe.style.cssText = 'position:absolute;visibility:hidden;font-size:100px';
            editor.getDoc().documentElement.appendChild(probe);
            var k = parseFloat(win.getComputedStyle(probe).fontSize) / 100 || 1;
            probe.remove();
            return Math.round(parseFloat(win.getComputedStyle(at).fontSize) / k * 100) / 100 + 'px';
          });
        });
        editor.on('ExecCommand', fontPicked);
        editor.on('NodeChange', mixedLabels);
        // Курсор поставили в текст заново — прежнее выделение не нужно.
        editor.on('touchstart mousedown keydown', function () { kept = null; });
        editor.on('init', function () {
          var head = document.querySelector('.tox-editor-header');
          if (!head) return;
          ['pointerdown', 'touchstart', 'mousedown', 'keydown'].forEach(function (n) {
            head.addEventListener(n, restoreKept, true);
          });
        });
        editor.on('input change undo redo keyup paste ExecCommand SetContent', changed);
        editor.on('input change undo redo keyup paste ExecCommand SetContent NodeChange', measure);
        // Курсор ушёл в текст письма — приложение завершает ввод в шапке
        // (адрес становится плашкой, курсор поля гаснет), 1.6.2.
        editor.on('focus', function () { send('focus'); });
        editor.on('input keyup NodeChange', mentionCheck);
        editor.on('input keyup mouseup touchend NodeChange SelectionChange', keepRng);
        // Касание текста, когда документ редактора и так в фокусе (курсор
        // успели перенести в тему): событие focus не приходит, и курсоров
        // было два — в теме и в тексте (27.10.2026). Касание сообщает о
        // фокусе само, не чаще раза в полсекунды.
        var lastTouch = 0;
        editor.on('touchstart mousedown', function () {
          var now = Date.now();
          if (now - lastTouch < 500) return;
          lastTouch = now;
          send('focus');
        });
      },
    }).catch(function (e) { send('failed', String(e)); });
  } catch (e) {
    send('failed', String(e));
  }
  if (dark) document.documentElement.classList.add('ogn-dark');
  if (cfg.toolbarHidden) document.documentElement.classList.add('ogn-notoolbar');
})();
