import { execFileSync } from 'node:child_process';
import { lstatSync, readFileSync, writeFileSync } from 'node:fs';
import { parseArgs } from 'node:util';

const paths = ['index.html', 'sw.js', 'manifest.webmanifest', ':(glob)db/*.sql', ':(exclude,glob)db/*_test.sql'];

// These exact rewrites were reviewed in the Twofess screens where they appeared.
const rewrites = new Map([
  ['Чамд зориулж урт захидал бичих', 'Чамд яагаад хайртайгаа мессежээр бичих'],
  ['Унтахын өмнө дулаахан мессеж бичих', 'Унтахын өмнө «Сайхан амраарай» гэж мессеж бичих'],
  ['Ширээний ард хажууд чинь наалдаж суух', 'Хоол идэхдээ хажууд чинь ойрхон суух'],
  ['Чиний хайрын хэлний профайл', 'Чиний сонголтын дүн'],
  ['Хоёулангийн дүнг харьцуулаад хар.', 'Та хоёрын тестийн дүн гарлаа.'],
  ['Та хоёр нэг болзооны санааг хоёулаа сонголоо.', 'Та хоёр ижил болзооны санаа сонгожээ.'],
]);

const rules = [
  [/\{n\}(?:\s*[-–—]\s*)?\p{Script=Cyrillic}/u,
    'Хайртын нэрийн ард нөхцөл залгахгүй. Жишээ нь «{n} юу хийхэд чи баярладаг вэ?»'],
  [/(?:Twofess|Kittera|Meowfess)\s*[-–—]\s*\p{Script=Cyrillic}/iu,
    'Брэндийн нэрийн ард нөхцөл залгахгүй. «Twofess аппад» гэж өгүүлбэрээ найруул.'],
  [/(?<![\p{L}\p{N}_])м[еэ]ссэж/iu, '«Мессеж» гэж бич.'],
  [/[–—]/u, 'Өгүүлбэр эсвэл үгийн холбоог урт зураасгүйгээр найруул.'],
];

const { values } = parseArgs({ options: {
  base: { type: 'string', default: 'HEAD' },
  fix: { type: 'boolean' },
} });

const cwd = execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
function git(...args) {
  return execFileSync('git', args, { cwd, encoding: 'utf8' });
}

function addedLines() {
  const base = git('rev-parse', '--verify', '--end-of-options', values.base + '^{commit}').trim();
  const changes = git('diff', '--name-only', '--diff-filter=AM', '--no-renames', '-z', base, '--', ...paths);
  const added = [];
  for (const file of changes.split('\0').filter(Boolean)) {
    if (!lstatSync(cwd + '/' + file).isFile()) continue;
    const diff = git('diff', '--no-color', '--no-ext-diff', '--no-textconv', '--no-renames',
      '--unified=0', base, '--', ':(literal)' + file);
    let number = 0;
    for (const line of diff.split('\n')) {
      const hunk = line.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/);
      if (hunk) number = Number(hunk[1]);
      if (number && line.startsWith('+')) added.push({ file, number: number++, text: line.slice(1) });
    }
  }
  const untracked = git('ls-files', '--others', '--exclude-standard', '-z', '--', ...paths);
  for (const file of untracked.split('\0').filter(Boolean)) {
    if (!lstatSync(cwd + '/' + file).isFile()) continue;
    readFileSync(cwd + '/' + file, 'utf8').split('\n')
      .forEach((text, i) => added.push({ file, number: i + 1, text }));
  }
  return added.filter(({ text }) => /\p{Script=Cyrillic}/u.test(text)
    && !/^\s*(?:\/\/|--|\/\*|\*|<!--)/.test(text));
}

function applyRewrites(lines) {
  const files = new Map();
  for (const { file, number, text } of lines) {
    let edited = text;
    for (const [before, after] of rewrites) edited = edited.replaceAll(before, after);
    if (edited === text) continue;
    if (!files.has(file)) files.set(file, readFileSync(cwd + '/' + file, 'utf8').split('\n'));
    const fileLines = files.get(file);
    if (fileLines[number - 1] !== text) throw new Error(file + ' өөрчлөгдсөн. Шалгалтаа дахин ажиллуул.');
    fileLines[number - 1] = edited;
    console.log(file + ':' + number + ' · Танил хэллэгийг заслаа.');
  }
  for (const [file, lines] of files) writeFileSync(cwd + '/' + file, lines.join('\n'));
}

if (values.fix) applyRewrites(addedLines());
for (const { file, number, text } of addedLines()) {
  const suggestions = rules.filter(([pattern]) => pattern.test(text)).map(([, message]) => message);
  for (const [before, after] of rewrites) {
    if (text.includes(before)) suggestions.push('«' + before + '» → «' + after + '»');
  }
  for (const suggestion of suggestions) {
    console.error(file + ':' + number + ' · ' + suggestion);
    process.exitCode = 1;
  }
}
if (!process.exitCode) console.log('Монгол бичвэрийн автомат шалгалт амжилттай.');
