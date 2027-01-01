// Панель и выделение редактора письма в настоящем браузере (01.01.2027).
// Страницы — tool/editor/page_test.dart.
const path = require('path');
const { chromium } = require('playwright');

const dir = path.resolve(__dirname, '../../build/editor');
let bad = 0;
function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) bad++;
  console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : '\n  получено: ' + JSON.stringify(got) + '\n  ожидалось: ' + JSON.stringify(want)));
}

async function open(browser, page, width, touch) {
  const ctx = await browser.newContext({ viewport: { width, height: 600 }, hasTouch: touch, isMobile: touch });
  // Редактору сеть не нужна.
  await ctx.route(/^https?:/, (r) => r.abort());
  const p = await ctx.newPage();
  await p.goto('file://' + path.join(dir, page));
  await p.waitForSelector('.tox-tbtn');
  return p;
}

// Центры кнопок строки — на одной высоте; пальцем — не ниже 40 точек.
async function rows(browser, page, width, touch) {
  const p = await open(browser, page, width, touch);
  const more = p.locator('[data-mce-name="overflow-button"]');
  if (await more.count()) {
    await more.click();
    await p.waitForTimeout(400);
  }
  const r = await p.evaluate(() => {
    const rows = {};
    document.querySelectorAll('.tox-toolbar__primary .tox-tbtn,.tox-toolbar__overflow .tox-tbtn').forEach((e) => {
      const o = e.getBoundingClientRect();
      const i = e.querySelector('svg,.tox-tbtn__select-label').getBoundingClientRect();
      const row = rows[Math.round(o.top / 10)] ||= { at: [], h: [] };
      row.at.push(o.top + o.height / 2, i.top + i.height / 2);
      row.h.push(o.height);
    });
    const all = Object.values(rows);
    return {
      shift: Math.max(...all.map((x) => Math.max(...x.at) - Math.min(...x.at))),
      height: Math.min(...all.flatMap((x) => x.h)),
    };
  });
  check(`${page} ${width}${touch ? ' пальцем' : ''}: одна высота`, [r.shift < 0.5, r.height], [true, touch ? 40 : 32]);
  await p.context().close();
}

async function selection(browser, touch) {
  const p = await open(browser, 'light.html', 900, touch);
  const who = touch ? 'палец' : 'мышь';
  const html = async () => (await p.evaluate(() => hugerte.activeEditor.getContent())).replace(/\n/g, '');
  const sel = () => p.evaluate(() => hugerte.activeEditor.selection.getContent({ format: 'text' }));
  const tap = (l) => (touch ? l.tap() : l.click());
  const button = (n) => p.locator(`[data-mce-name="${n}"]`);
  const choose = async (n, text) => {
    await tap(button(n));
    await p.waitForSelector('.tox-collection__item');
    await tap(p.locator('.tox-collection__item', { hasText: text }).first());
  };
  const plain = '<div class="t">один два три</div><div class="s">подпись</div>';
  // Выбрано «два».
  const word = () => p.evaluate((h) => {
    const e = hugerte.activeEditor;
    e.setContent(h);
    e.undoManager.clear();
    e.undoManager.add();
    e.focus();
    const n = e.getBody().querySelector('.t').firstChild;
    const r = e.getDoc().createRange();
    r.setStart(n, 5);
    r.setEnd(n, 8);
    e.selection.setRng(r);
    e.nodeChanged();
  }, plain);
  const app = () => p.evaluate(() => window.OgnEditor.blur());
  const labels = async (wait = 60) => {
    await p.waitForTimeout(wait);
    return p.evaluate(() => ['fontfamily', 'fontsize'].map(
      (n) => document.querySelector(`[data-mce-name="${n}"] .tox-tbtn__select-label`).textContent));
  };
  const bold = plain.replace('два', '<strong>два</strong>');
  const size = plain.replace('два', '<span style="font-size: 14pt;">два</span>');

  for (const [name, act, want] of [
    ['жирный', () => tap(button('bold')), bold],
    ['размер', () => choose('fontsize', '14pt'), size],
  ]) {
    await word();
    await act();
    check(`${who}: ${name} — только выбранное слово`, [await html(), await sel()], [want, 'два']);
    await tap(button('undo'));
    check(`${who}: ${name}, отмена`, [await html(), await sel()], [plain, 'два']);
    await tap(button('redo'));
    check(`${who}: ${name}, возврат`, [await html(), await sel()], [want, 'два']);
    await word();
    await app();
    await act();
    check(`${who}: ${name} после поля приложения`, await html(), want);
  }

  await word();
  await app();
  await p.evaluate(() => window.OgnEditor.setGreeting('Добрый день!', null));
  await tap(button('bold'));
  check(`${who}: приветствие сменилось — слово то же`, await html(), '<div id="ogn-greeting">Добрый день!</div>' + bold);

  await word();
  await app();
  await p.evaluate(() => window.OgnEditor.set('<div>другое письмо</div>'));
  await tap(button('bold'));
  check(`${who}: другое письмо не тронуто`, await html(), '<div>другое письмо</div>');

  await word();
  await app();
  const box = await p.frameLocator('iframe').locator('.s').boundingBox();
  if (touch) await p.touchscreen.tap(box.x + 2, box.y + 8);
  else await p.mouse.click(box.x + 2, box.y + 8);
  await p.waitForTimeout(100);
  await tap(button('bold'));
  check(`${who}: курсор поставили заново — прежнее слово не тронуто`, await html(), plain);

  await p.evaluate(() => {
    const e = hugerte.activeEditor;
    e.setContent('<div>аа <span style="font-size:14pt;font-family:Georgia">бб</span> вв</div>');
    e.focus();
    e.selection.select(e.getBody().firstChild, true);
    e.nodeChanged();
  });
  check(`${who}: разные шрифты — «—»`, await labels(), ['—', '—']);
  await p.evaluate(() => {
    const e = hugerte.activeEditor;
    e.selection.setCursorLocation(e.getBody().querySelector('span').firstChild, 1);
    e.nodeChanged();
  });
  check(`${who}: курсор в слове — его шрифт`, await labels(), ['Georgia', '14pt']);
  await p.evaluate(() => window.OgnEditor.set('<div>следующее</div>'));
  check(`${who}: следующее письмо — шрифт письма`, await labels(), ['Arial', '11pt']);

  // Длинное выделение (ревью 01.01.2027, UI-01): отличие замечается в любом
  // месте, одинаковое — показывает свой шрифт.
  const long = (n, at, style) => p.evaluate(([n, at, style]) => {
    const e = hugerte.activeEditor;
    let h = '';
    for (let i = 1; i <= n; i++) h += i === at ? `<div><span style="${style}">кусок</span></div>` : '<div>кусок</div>';
    e.setContent(h);
    e.focus();
    e.selection.select(e.getBody(), true);
    e.nodeChanged();
  }, [n, at, style]);
  const both = 'font-size:14pt;font-family:Georgia';
  for (const at of [299, 300, 301, 302, 1200]) {
    await long(1200, at, both);
    check(`${who}: отличие в куске ${at} из 1200`, await labels(200), ['—', '—']);
  }
  await long(1200, 900, 'font-size:14pt');
  check(`${who}: другой только размер`, await labels(200), ['Arial', '—']);
  await long(1200, 900, 'font-family:Georgia');
  check(`${who}: другой только шрифт`, await labels(200), ['—', '11pt']);
  await long(1200, 0, '');
  await p.evaluate(() => hugerte.activeEditor.nodeChanged());
  check(`${who}: длинное одинаковое — его шрифт`, await labels(200), ['Arial', '11pt']);
  // Выделение сменилось, пока шла проверка прежнего.
  await long(5000, 5000, both);
  await p.evaluate(() => new Promise((done) => setTimeout(() => {
    const e = hugerte.activeEditor;
    e.selection.setCursorLocation(e.getBody().firstChild.firstChild, 1);
    e.nodeChanged();
    done();
  }, 1)));
  check(`${who}: курсор во время проверки — шрифт под курсором`, await labels(300), ['Arial', '11pt']);
  await p.context().close();
}

// Диктовка: слова встают, пока говорят; «Отменить» убирает фразу целиком, а
// не по одному слову.
async function dictation(browser) {
  const p = await open(browser, 'light.html', 412, true);
  const text = () => p.evaluate(() => hugerte.activeEditor.getBody().innerText.trim());
  const say = (t, cut, live) => p.evaluate(([t, cut, live]) => window.OgnEditor.dictate(t, cut, live), [t, cut, live]);
  await p.evaluate(() => {
    window.OgnEditor.set('<div>Добрый день!</div><div><br></div>');
    const e = hugerte.activeEditor;
    e.focus();
    e.selection.setCursorLocation(e.getBody().lastChild, 0);
    e.nodeChanged();
    e.undoManager.clear();
    e.undoManager.add();
  });
  const undos = () => p.evaluate(() => { let n = 0; const e = hugerte.activeEditor; while (e.undoManager.hasUndo() && n < 20) { e.undoManager.undo(); n++; } return n; });
  await say('Акт', '', true);
  await say(' готов', '', true);
  await say('ь', '', true);
  check('диктовка: слова на ходу', await text(), 'Добрый день!\nАкт готовь');
  await say(' к отправке.', 'ь', false);
  check('диктовка: законченная фраза', await text(), 'Добрый день!\nАкт готов к отправке.');
  check('диктовка: чужой текст перед курсором не трогается', await say('х', 'нет такого', true), false);
  check('диктовка: «Отменить» — одним шагом', await undos(), 1);
  check('диктовка: после «Отменить»', await text(), 'Добрый день!');
  await p.context().close();
}

// Запрет копирования писем (MDM block_copy): цитата, открытая для правки, не
// копируется, своё — как обычно.
async function quoteGuard(browser) {
  const p = await open(browser, 'light.html', 412, true);
  const copy = (from, to) => p.evaluate(([from, to]) => {
    const ed = hugerte.activeEditor;
    const d = ed.getDoc();
    const r = d.createRange();
    r.setStart(d.getElementById(from).firstChild, 0);
    const b = d.getElementById(to).firstChild;
    r.setEnd(b, b.length);
    ed.selection.setRng(r);
    const data = new DataTransfer();
    ed.getBody().dispatchEvent(new ClipboardEvent('copy', { clipboardData: data, bubbles: true, cancelable: true }));
    return data.getData('text/plain');
  }, [from, to]);
  await p.evaluate(() => hugerte.activeEditor.setContent(
    '<div id="own">Моё</div><div id="divRplyFwdMsg"><div id="head">От: Анна</div></div><div id="quote">Цитата</div>'));
  check('копирование: без запрета', await copy('quote', 'quote'), 'Цитата');
  await p.evaluate(() => window.OgnEditor.guardQuote());
  check('копирование: своё при запрете', await copy('own', 'own'), 'Моё');
  check('копирование: цитата при запрете', await copy('quote', 'quote'), '');
  check('копирование: всё письмо при запрете', await copy('own', 'quote'), '');
  await p.context().close();
}

(async () => {
  const browser = await chromium.launch();
  await Promise.all([
    ...[['light.html', 320, true], ['light.html', 360, true], ['dark.html', 412, true], ['light.html', 900, true], ['dark.html', 900, false]]
      .map((a) => rows(browser, ...a)),
    selection(browser, false),
    selection(browser, true),
    dictation(browser),
    quoteGuard(browser),
  ]);
  await browser.close();
  console.log(bad ? `не прошло: ${bad}` : 'всё в порядке');
  process.exit(bad ? 1 : 0);
})();
