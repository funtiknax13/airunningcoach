// Run from the repository root or mobile/: node mobile/scripts/sync_pwa_assets.mjs
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const check = process.argv.includes('--check');
const mismatches = [];
function sync(relative, bytes) {
  const target = path.join(root, 'mobile', relative);
  const same = fs.existsSync(target) && fs.readFileSync(target).equals(bytes);
  if (!same && check) mismatches.push(relative);
  if (!same && !check) {
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, bytes);
  }
}
for (const language of ['ru', 'en']) {
  const source = fs.readFileSync(path.join(root, 'frontend-v2/src/i18n', language + '.ts'), 'utf8').replace('export default', '');
  const values = vm.runInNewContext('(' + source + ')', {}, { timeout: 1000 });
  sync('assets/i18n/' + language + '.json', Buffer.from(JSON.stringify(values)));
}
sync('assets/images/logo.png', fs.readFileSync(path.join(root, 'frontend-v2/public/logo.png')));
const badges = path.join(root, 'frontend-v2/public/images/badges');
for (const name of fs.readdirSync(badges).filter(name => name.endsWith('.png'))) {
  sync('assets/images/badges/' + name, fs.readFileSync(path.join(badges, name)));
}
if (mismatches.length) {
  console.error('PWA assets differ. Run node mobile/scripts/sync_pwa_assets.mjs:\n' + mismatches.join('\n'));
  process.exitCode = 1;
} else {
  console.log(check ? 'PWA assets match.' : 'PWA assets synchronized.');
}
