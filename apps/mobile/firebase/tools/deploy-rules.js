// Publishes ../firestore.rules to the project.
//
//   node deploy-rules.js            # shows what is live now, writes nothing
//   node deploy-rules.js --apply    # releases the new rules
//
// Run this only AFTER migrate.js --apply and after members have the new app:
// the old app (password check in the phone) stops working once these rules
// are live.
const fs = require('fs');
const path = require('path');
const { getSecurityRules } = require('firebase-admin/security-rules');
const { APPLY, banner } = require('./common');

async function main() {
  banner('Firestore security rules');
  const source = fs.readFileSync(path.join(__dirname, '..', 'firestore.rules'), 'utf8');
  const rules = getSecurityRules();

  try {
    const live = await rules.getFirestoreRuleset();
    const text = live.source.map((f) => f.content).join('\n');
    console.log(`Live ruleset: ${live.name} (created ${live.createTime})`);
    console.log(text.trim() === source.trim() ? 'Live rules already match firestore.rules.' : 'Live rules differ from firestore.rules.');
    if (/allow\s+read\s*,\s*write\s*:\s*if\s+true/.test(text)) {
      console.log('WARNING: the live rules allow anyone to read and write everything.');
    }
  } catch (e) {
    console.log(`Could not read the live rules: ${e.message}`);
  }

  if (!APPLY) {
    console.log('\nDry run only. Run `node deploy-rules.js --apply` to publish firestore.rules.');
    return;
  }
  const released = await rules.releaseFirestoreRulesetFromSource(source);
  console.log(`\nPublished ruleset ${released.name}.`);
}

main().catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
