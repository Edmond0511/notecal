#!/usr/bin/env node
// Keeps rules-log.json and the SwiftLint custom rules in step.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const log = JSON.parse(fs.readFileSync(path.join(root, 'rules-log.json'), 'utf8'));
const config = fs.readFileSync(path.join(root, 'ios-native/.swiftlint.yml'), 'utf8');
const customRules = [...config.split(/^custom_rules:$/m)[1].matchAll(/^ {2}(\w+):$/gm)].map((m) => m[1]);

const ids = log.map((entry) => entry.id);
const swiftIds = log.filter((entry) => entry.check === 'swiftlint').map((entry) => entry.id);
const problems = [
  ...ids.filter((id, i) => ids.indexOf(id) !== i).map((id) => `${id} is logged twice`),
  ...log
    .filter((e) => !e.id || !e.added || !e.rule || !e.why || !e.from?.length || !['swiftlint', 'eslint', 'deno', 'review'].includes(e.check))
    .map((e) => `${e.id ?? 'an entry'} needs id, added, rule, why, from and a valid check`),
  ...swiftIds.filter((id) => !customRules.includes(id)).map((id) => `${id} is logged but missing from .swiftlint.yml`),
  ...customRules.filter((id) => !swiftIds.includes(id)).map((id) => `${id} is in .swiftlint.yml but not logged`),
];

if (problems.length) {
  console.error(problems.join('\n'));
  process.exit(1);
}
console.log(`${log.length} rules logged, ${swiftIds.length} enforced by SwiftLint.`);
