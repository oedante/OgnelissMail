// Одинаковый ли размер текста у писем разных программ и помещаются ли они в
// экран (02.01.2027). Страницы — tool/mail_fit/page_test.dart.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const dir = path.resolve(__dirname, '../../build/mail_fit');
const shots = process.argv[2];
let bad = 0;
function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) bad++;
  console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : ': получено ' + JSON.stringify(got) + ', ожидалось ' + JSON.stringify(want)));
}

(async () => {
  const browser = await chromium.launch();
  for (const name of fs.readdirSync(dir).filter((f) => f.endsWith('.txt')).map((f) => f.slice(0, -4))) {
    const declared = fs.readFileSync(path.join(dir, name + '.txt'), 'utf8');
    for (const width of [328, 380, 860]) {
      const p = await browser.newPage({ viewport: { width, height: 700 }, deviceScaleFactor: shots ? 2 : 1 });
      await p.goto('file://' + path.join(dir, `${name}-${width}.html`));
      const r = await p.evaluate(() => {
        const size = (sel) => [...new Set([...document.querySelectorAll(sel)].map((e) => parseFloat(getComputedStyle(e).fontSize)))];
        const box = document.querySelector('.og-hs');
        return {
          text: size('.t'),
          note: size('.note').every((s) => s >= 13 && s <= 16),
          // Письмо не шире экрана; таблица с данными листается в своей рамке.
          wide: document.documentElement.scrollWidth - document.documentElement.clientWidth,
          table: box ? box.scrollWidth - box.clientWidth : 0,
          // Строки не слиплись.
          lines: [...document.querySelectorAll('.t,.note,.h')].every((e) => {
            const s = getComputedStyle(e);
            return s.lineHeight === 'normal' || parseFloat(s.lineHeight) >= parseFloat(s.fontSize) * 1.1;
          }),
        };
      });
      check(`${name} ${width}`, [r.text, r.note, r.wide, r.lines], [[16], true, 0, true]);
      if (r.table > 0) console.log(`     таблица листается на ${r.table}, ширина по разметке ${declared}`);
      if (shots) await p.screenshot({ path: path.join(shots, `${name}-${width}.png`) });
      await p.close();
    }
  }
  await browser.close();
  process.exit(bad ? 1 : 0);
})();
