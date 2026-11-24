/**
 * The kiosk apps' message catalogs translated with Anthropic Claude: the
 * pipeline of scripts/translate-po.mjs, for the catalogs the apps' bundle loads
 * (src/entry/kiosk-app.tsx) rather than the website's compendium.
 *
 * Usage:
 *   node scripts/translate-kiosk.mjs [locale...] [--match <regex>] [--force] [--dry-run] [--config <file>]
 *
 * Examples:
 *   node scripts/translate-kiosk.mjs              # the empty messages, every locale
 *   node scripts/translate-kiosk.mjs ja --force   # every message again, Japanese
 *   node scripts/translate-kiosk.mjs --match '^Recordings$' --force
 *                                                 # one message again, every locale
 *   node scripts/translate-kiosk.mjs --dry-run    # what would be sent, nothing saved
 *
 * --config takes the catalogs of another Lingui config's entries instead (a
 * page's own targeted config, say: the same per-entry catalogs, the same
 * pipeline). --match limits the run to messages whose msgid matches the regex. A
 * translation that does not keep its source's placeholders ({0}, {name}) is
 * never kept: from Claude it is asked for again, in a catalog it counts as
 * untranslated.
 *
 * The kiosk's catalogs are one per entry of lingui.kiosk-app.config.ts
 * (src/locales/src/components/<dir>/<Entry>.re/<locale>.po) and overlap: an
 * entry's catalog holds every message it reaches. So each locale's messages are
 * translated once — a message already translated in any of the catalogs is
 * reused, the rest go to Claude with the catalogs' translated terms as the
 * established terminology — and every catalog holding a message gets it.
 * Extract first, compile after:
 *   npx lingui extract-experimental --config lingui.kiosk-app.config.ts
 *   node scripts/translate-kiosk.mjs
 *   npx lingui compile --config lingui.kiosk-app.config.ts
 *
 * Reads ANTHROPIC_API_KEY from .env.development (or existing env var).
 */

import { existsSync, readFileSync, writeFileSync } from 'fs'
import { createRequire } from 'module'
import path from 'path'
import { fileURLToPath } from 'url'

const require = createRequire(import.meta.url)
const PO = require('pofile')
const Anthropic = require('@anthropic-ai/sdk')

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const ROOT = path.join(__dirname, '..')

// Load ANTHROPIC_API_KEY from .env.development if not already set
if (!process.env.ANTHROPIC_API_KEY) {
  const envPath = path.join(ROOT, '.env.development')
  const envContent = readFileSync(envPath, 'utf8')
  const match = envContent.match(/^ANTHROPIC_API_KEY=(.+)$/m)
  if (match) process.env.ANTHROPIC_API_KEY = match[1].trim()
}

const LANGUAGE_NAMES = {
  ja: 'Japanese',
  ko: 'Korean',
  'zh-CN': 'Simplified Chinese',
  'zh-TW': 'Traditional Chinese',
  vi: 'Vietnamese',
  th: 'Thai',
}

const ALL_LOCALES = Object.keys(LANGUAGE_NAMES)

/**
 * The catalog directories of a Lingui config's entries (the kiosk's by
 * default): `<rootDir>/src/components/x/Y.re.mjs` -> src/locales/src/components/x/Y.re.
 */
function catalogDirs(configFile) {
  const config = readFileSync(path.resolve(ROOT, configFile), 'utf8')
  const entries = [...config.matchAll(/"<rootDir>\/src\/(components\/[^"]+)\.re\.mjs"/g)].map(m => m[1])
  if (entries.length === 0) throw new Error(`No entries found in ${configFile}`)
  return entries.map(entry => path.join(ROOT, 'src/locales/src', `${entry}.re`))
}

/** A message that is current (not obsolete) and has an id. */
const live = item => !item.obsolete && item.msgid

/** The placeholders of a message ({0}, {name}, ICU arguments), in order of appearance sorted. */
const placeholders = text => (text.match(/\{[^{}]*\}/g) || []).sort().join(' ')

/** Whether `text` translates `id` keeping all its placeholders. */
const fits = (id, text) => Boolean(text) && placeholders(id) === placeholders(text)

/** Whether a catalog's message still needs a translation (none, or one that lost a placeholder). */
const untranslated = item => !fits(item.msgid, item.msgstr[0])

/**
 * Every message translated in `catalogs` (msgid -> msgstr), the first catalog's
 * translation winning.
 */
function knownTranslations(catalogs) {
  const known = new Map()
  for (const { po } of catalogs) {
    for (const item of po.items.filter(live)) {
      if (!untranslated(item) && !known.has(item.msgid)) known.set(item.msgid, item.msgstr[0])
    }
  }
  return known
}

/**
 * The established terminology: the translated messages of a few words (a
 * button, a label, a feature's name), for the model to keep to.
 */
function terminology(known) {
  return [...known]
    .filter(([id]) => id.split(/\s+/).length <= 4 && !/[{}]/.test(id))
    .map(([id, text]) => `${JSON.stringify(id)} → ${JSON.stringify(text)}`)
    .join('\n')
}

const client = new Anthropic.default({ apiKey: process.env.ANTHROPIC_API_KEY })

// Structured output schema: forces the model to emit schema-valid JSON, so
// quotes/newlines inside translated strings are always escaped correctly.
const TRANSLATION_SCHEMA = {
  type: 'object',
  properties: {
    translations: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          index: { type: 'integer', description: '1-based index of the source string' },
          text: { type: 'string', description: 'the translated string' },
        },
        required: ['index', 'text'],
        additionalProperties: false,
      },
    },
  },
  required: ['translations'],
  additionalProperties: false,
}

/**
 * Send a batch of msgids to Claude and get back translations.
 * Returns an object mapping msgid -> translated string.
 */
async function translateBatch(msgids, targetLanguage, glossary) {
  const numbered = msgids.map((id, i) => `${i + 1}. ${JSON.stringify(id)}`).join('\n')

  const prompt = `You are a professional UI translator. Translate the following UI strings of Pickle Tails into ${targetLanguage}.

Pickle Tails is a phone app mounted beside a pickleball court. It films the court, clips each rally automatically (Auto-Rallies), replays a disputed bounce with every bounce marked (Challenge, Check call), flags kitchen (non-volley zone) faults, records video to process later, and exports or shares clips. Users read it at arm's length or from the court, often mid-game.

Rules:
- Preserve all placeholders exactly as-is (e.g. {0}, {1}, {name}, \\n)
- Preserve all ICU plural syntax (e.g. {count, plural, one {...} other {...}})
- Keep symbols and codes as they are: · — … ▸ × ? + %, units (px, fps, MB, GB, mph, km/h), court point codes (NK, FK, FAR L/R, NEAR L/R, +LENS, k1)
- Keep the names Pickle Tails, YouTube and FeliCa as they are
- Strings in capitals are compact on-screen status labels: keep them as short (in capitals where the script has them)
- Use the pickleball words players of that language use (rally, bounce, serve, dink, kitchen)
- Keep translations concise and natural for a phone app's UI
- Keep to the established terminology below wherever a term recurs
- A string that differs in English from an established term must differ in translation too (e.g. "Record", the action, and "Recordings", the list of what it recorded, sit side by side)
- Return one entry per source string, using the same 1-based index shown below

Established terminology (source → ${targetLanguage}):
${glossary || '(none yet)'}

Strings to translate:
${numbered}`

  // Streamed: Opus thinks by default, so a batch can run long enough to hit
  // the non-streaming HTTP timeout.
  const response = await client.messages
    .stream({
      model: 'claude-opus-5-5',
      max_tokens: 32000,
      output_config: {
        effort: 'medium',
        format: { type: 'json_schema', schema: TRANSLATION_SCHEMA },
      },
      messages: [{ role: 'user', content: prompt }],
    })
    .finalMessage()

  if (response.stop_reason === 'max_tokens') {
    throw new Error('Response truncated at max_tokens; retry with a smaller batch')
  }

  // Find the text content block (skip thinking blocks)
  const textBlock = response.content.find(block => block.type === 'text')
  if (!textBlock) {
    console.error('No text block found in response:', JSON.stringify(response.content, null, 2))
    throw new Error('Claude API response missing text content')
  }

  let parsed
  try {
    parsed = JSON.parse(textBlock.text)
  } catch (err) {
    throw new Error(`Claude returned unparseable JSON (${err.message}):\n${textBlock.text}`)
  }

  const byIndex = new Map(parsed.translations.map(t => [t.index, t.text]))
  const result = {}
  msgids.forEach((id, i) => {
    const translation = byIndex.get(i + 1)
    // One that lost (or invented) a placeholder counts as skipped: it is asked for again.
    if (fits(id, translation)) result[id] = translation
  })
  return result
}

const MAX_ATTEMPTS = 3

/**
 * translateBatch with retries, covering both failure modes seen in practice:
 * a whole batch erroring out (halve it and retry each half), and the model
 * silently skipping some entries (retry just the missing ones).
 */
async function translateBatchWithRetry(msgids, targetLanguage, glossary, locale, attempt = 1) {
  let result

  try {
    result = await translateBatch(msgids, targetLanguage, glossary)
  } catch (err) {
    if (attempt >= MAX_ATTEMPTS || msgids.length === 1) {
      console.error(`[${locale}] Giving up on ${msgids.length} string(s): ${err.message}`)
      return {}
    }
    console.warn(`[${locale}] Batch failed (${err.message}); retrying as two halves.`)
    const mid = Math.ceil(msgids.length / 2)
    const [a, b] = await Promise.all([
      translateBatchWithRetry(msgids.slice(0, mid), targetLanguage, glossary, locale, attempt + 1),
      translateBatchWithRetry(msgids.slice(mid), targetLanguage, glossary, locale, attempt + 1),
    ])
    return { ...a, ...b }
  }

  const missing = msgids.filter(id => !result[id])
  if (missing.length > 0 && attempt < MAX_ATTEMPTS) {
    console.warn(`[${locale}] ${missing.length} string(s) skipped by the model; retrying those.`)
    Object.assign(result, await translateBatchWithRetry(missing, targetLanguage, glossary, locale, attempt + 1))
  }
  return result
}

/**
 * Translate one locale's kiosk catalogs and save them. `force` re-translates
 * messages that already have a translation.
 */
async function translateLocale(locale, dirs, { force, match, dryRun }) {
  const languageName = LANGUAGE_NAMES[locale]
  const catalogs = dirs
    .map(dir => path.join(dir, `${locale}.po`))
    .filter(file => existsSync(file))
    .map(file => ({ file, po: PO.parse(readFileSync(file, 'utf8')) }))
  if (catalogs.length === 0) {
    console.log(`[${locale}] No catalogs (extract first), skipping.`)
    return
  }

  const save = () => catalogs.forEach(({ file, po }) => writeFileSync(file, po.toString()))
  const chosen = item => live(item) && (!match || match.test(item.msgid))
  const apply = translations => {
    for (const { po } of catalogs) {
      for (const item of po.items.filter(chosen)) {
        const text = translations.get(item.msgid)
        if (text && (force || untranslated(item))) item.msgstr = [text]
      }
    }
  }

  // What another catalog already says, first (nothing to ask for).
  const known = knownTranslations(catalogs)
  if (!force) apply(known)
  const pending = [
    ...new Set(
      catalogs.flatMap(({ po }) =>
        po.items.filter(item => chosen(item) && (force || untranslated(item))).map(item => item.msgid)
      )
    ),
  ]
  if (pending.length === 0) {
    if (!dryRun) save()
    console.log(`[${locale}] Nothing to translate.`)
    return
  }

  console.log(`[${locale}] ${pending.length} message(s) to translate across ${catalogs.length} catalogs.`)
  const glossary = terminology(known)
  if (dryRun) {
    console.log(`[${locale}] Dry run: ${known.size} known, ${glossary.split('\n').filter(Boolean).length} terms; first pending: ${pending.slice(0, 3).map(id => JSON.stringify(id)).join(', ')}`)
    return
  }

  // Batch in groups of 30 to stay within token limits
  const BATCH_SIZE = 30
  let translated = 0

  for (let i = 0; i < pending.length; i += BATCH_SIZE) {
    const batch = pending.slice(i, i + BATCH_SIZE)
    console.log(
      `[${locale}] Translating batch ${Math.floor(i / BATCH_SIZE) + 1}/${Math.ceil(pending.length / BATCH_SIZE)} (${batch.length} strings)...`
    )

    const translations = await translateBatchWithRetry(batch, languageName, glossary, locale)
    for (const id of batch) {
      if (!translations[id]) console.warn(`[${locale}] Warning: no translation returned for: ${id.slice(0, 60)}`)
    }
    translated += Object.keys(translations).length
    apply(new Map(Object.entries(translations)))

    // Save after each batch so a later failure doesn't discard finished work.
    save()
  }

  console.log(`[${locale}] Saved. Translated ${translated}/${pending.length} messages.`)
}

async function main() {
  const argv = process.argv.slice(2)
  const force = argv.includes('--force')
  const dryRun = argv.includes('--dry-run')
  // An option's value: the argument after it.
  const valueOf = flag => {
    const at = argv.indexOf(flag)
    if (at < 0) return null
    if (!argv[at + 1]) {
      console.error(`Error: ${flag} requires a value.`)
      process.exit(1)
    }
    return argv[at + 1]
  }
  const pattern = valueOf('--match')
  const match = pattern ? new RegExp(pattern) : null
  const configFile = valueOf('--config') || 'lingui.kiosk-app.config.ts'
  const values = ['--match', '--config'].map(flag => argv.indexOf(flag)).filter(at => at >= 0).map(at => at + 1)
  const requested = argv.filter((arg, i) => !arg.startsWith('--') && !values.includes(i))
  if (!dryRun && !process.env.ANTHROPIC_API_KEY) {
    console.error('Error: ANTHROPIC_API_KEY environment variable is not set.')
    process.exit(1)
  }
  const locales = requested.length > 0 ? requested : ALL_LOCALES

  const invalid = locales.filter(l => !LANGUAGE_NAMES[l])
  if (invalid.length > 0) {
    console.error(`Unknown locale(s): ${invalid.join(', ')}`)
    console.error(`Valid locales: ${ALL_LOCALES.join(', ')}`)
    process.exit(1)
  }

  const dirs = catalogDirs(configFile)
  console.log(`Catalogs (${configFile}): ${dirs.map(dir => path.relative(ROOT, dir)).join(', ')}`)
  console.log(`Translating locales: ${locales.join(', ')} (in parallel)`)
  if (match) console.log(`Limited to messages matching ${match}`)
  if (force) console.log('Re-translating messages that already have translations')

  await Promise.all(locales.map(locale => translateLocale(locale, dirs, { force, match, dryRun })))

  console.log('\nDone. Now: npx lingui compile --config lingui.kiosk-app.config.ts')
}

main().catch(err => {
  console.error(err)
  process.exit(1)
})
