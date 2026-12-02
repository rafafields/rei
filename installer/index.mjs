#!/usr/bin/env node
import * as p from '@clack/prompts';
import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { checkRequirements, isCheckout, onPath, powershell, profilePath } from './lib/system.mjs';
import { readCatalog, catalogIdsIn, mergeCatalogPanes } from './lib/catalog.mjs';
import { readConfig, buildConfig, writeConfig } from './lib/config.mjs';
import { uninstallBlock, hasBlock, installScript } from './lib/profile.mjs';
import { DEFAULT_PRIMARY, makeMapper, normaliseHex, panelColors, swatch } from './lib/palette.mjs';
import { FONTS, initialFontId, installedFonts, isInstalled, hasWinget, wingetInstall } from './lib/fonts.mjs';
import { fragmentFile, writeFragment, removeFragment } from './lib/theme.mjs';

const args = new Set(process.argv.slice(2));
const DRY = args.has('--dry-run');
const UNINSTALL = args.has('--uninstall');
const CLAUDE_ONLY = args.has('--claude');
// --customize (or --customise): the whole process again, with every customisation question and the
// current values as defaults.
const CUSTOMISE = args.has('--customize') || args.has('--customise');
const REPO_URL = 'https://github.com/rafafields/rei.git';
const here = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const inCheckout = isCheckout(here);   // false under npx: the package sits in npx's cache

// Esc (or Ctrl+C) inside a step goes back one step; at the first step it leaves the installer.
const BACK = Symbol('back');
const cancelled = (v) => { if (p.isCancel(v)) throw BACK; return v; };
// For prompts outside the steps (before them, or after everything was applied): cancelling quits.
const quit = (v) => { if (p.isCancel(v)) { p.cancel('Cancelled. Nothing else was changed.'); process.exit(1); } return v; };
const norm = (s) => s.trim().replace(/^"|"$/g, '').replace(/\\/g, '/');

const COLOURS = [
  { value: DEFAULT_PRIMARY, label: 'Crimson (Rei default)' },
  { value: 'f08a24', label: 'Orange' },
  { value: 'e6b422', label: 'Gold' },
  { value: '3ecf8e', label: 'Mint' },
  { value: '2fb8d6', label: 'Cyan' },
  { value: '4f8cff', label: 'Blue' },
  { value: '9b6bff', label: 'Violet' },
  { value: 'ec5fa6', label: 'Pink' },
  { value: 'custom', label: 'Another colour (hex code)' },
];

async function askColour(message, initial) {
  const known = COLOURS.some((c) => c.value === initial);
  const pick = cancelled(await p.select({ message, initialValue: known ? initial : 'custom', options: COLOURS.map((c) => (c.value === 'custom' ? c : { ...c, hint: `#${c.value}` })) }));
  if (pick !== 'custom') return pick;
  return normaliseHex(cancelled(await p.text({
    message: 'Hex code', placeholder: '#e0364a', initialValue: known || !initial ? '' : `#${initial}`,
    validate: (v) => (normaliseHex(v) ? undefined : 'Use a hex code like #e0364a'),
  })));
}

async function askFont(prev) {
  const families = installedFonts();
  const hint = (f) => (f.family === null ? undefined : isInstalled(families, f.family, f.aliases) ? 'installed' : f.winget ? 'not installed, can be installed with winget' : 'not installed');
  const prevId = initialFontId(prev);
  const id = cancelled(await p.select({ message: 'Terminal font', initialValue: prevId, options: FONTS.map((f) => ({ value: f.id, label: f.label, hint: hint(f) })) }));
  let font = FONTS.find((f) => f.id === id);
  if (id === 'other') {
    const family = cancelled(await p.text({ message: 'Font family name', placeholder: 'Fira Code', initialValue: prevId === 'other' ? prev.family : '', validate: (v) => (v.trim() ? undefined : 'Required') })).trim();
    font = { id, label: family, family };
  }
  let install = null;
  if (font.family && !isInstalled(families, font.family, font.aliases)) {
    if (font.winget && hasWinget()) {
      if (cancelled(await p.confirm({ message: `${font.family} is not installed. Install it with winget (${font.winget})?`, initialValue: true }))) install = font;
    } else {
      p.log.warn(`${font.family} is not installed${font.manual ? `: get it from ${font.manual}` : ''}. Windows Terminal will use its default font until it is.`);
    }
  }
  const size = String(cancelled(await p.text({
    message: 'Font size, e.g. 12 (leave empty to keep the current one)', initialValue: prev?.size ? String(prev.size) : '',
    validate: (v) => (!v?.trim() || (Number(v) >= 6 && Number(v) <= 40) ? undefined : 'A number between 6 and 40'),
  })) ?? '').trim();
  return { family: font.family, size: size ? Number(size) : null, install };
}

async function main() {
  p.intro(`Rei (零) installer${DRY ? ' — dry run' : ''}${UNINSTALL ? ' — uninstall' : ''}${CUSTOMISE ? ' — customise' : ''}`);
  if (process.platform !== 'win32') { p.cancel('Rei only works on Windows.'); process.exit(1); }

  const repo = await locateRepo();
  if (UNINSTALL) return uninstall(repo);
  if (CLAUDE_ONLY) {
    if (DRY) { p.outro('Dry run: would open Claude Code in the repo with docs/customise-with-claude.md.'); return; }
    launchClaude(repo);
    p.outro('Done.');
    return;
  }

  const existing = readConfig(repo);
  const prevTheme = existing?.theme ?? {};
  // Every answer lives in `st`, so going back shows the previous answer as the default.
  const st = {
    projects: null, primary: null, secondary: null, font: null, bar: null, column: null,
    opts: { ratio: existing?.layout?.claudeRatio ?? 0.75, system: existing?.panel?.system !== false, statusLine: existing?.statusLine !== false },
  };

  const steps = [
    // 1. requirements
    async () => {
      const reqs = checkRequirements();
      p.note(reqs.map((r) => `${r.ok ? '✔' : '✘'} ${r.name}${r.ok ? '' : `  →  ${r.help}`}`).join('\n'), 'Requirements');
      if (reqs.some((r) => !r.ok)) {
        if (!cancelled(await p.confirm({ message: 'Something is missing. Continue anyway?', initialValue: false }))) {
          p.cancel('Install what is missing and run this again.');
          process.exit(1);
        }
      }
    },
    // 2. projects
    async () => {
      let projects = (st.projects ?? existing?.projects ?? []).map((x) => ({ ...x }));
      if (projects.length) {
        p.log.info(`Found ${projects.length} project(s): ${projects.map((x) => x.name).join(', ')}`);
        if (!cancelled(await p.confirm({ message: 'Keep them?', initialValue: true }))) projects = [];
      }
      // One question per round: "add one?" only when there are projects already, "add another?" after each.
      let more = projects.length === 0 || cancelled(await p.confirm({ message: 'Add a project?', initialValue: false }));
      while (more) {
        const dir = norm(cancelled(await p.text({
          message: 'Project folder',
          placeholder: 'C:/code/my-project',
          validate: (v) => (fs.existsSync(v.trim().replace(/^"|"$/g, '')) ? undefined : 'That folder does not exist'),
        })));
        const name = cancelled(await p.text({
          message: 'Name for the command', initialValue: path.basename(dir).toLowerCase(),
          validate: (v) => (!v.trim() ? 'Required' : /\s/.test(v) ? 'No spaces' : projects.some((x) => x.name === v.trim()) ? 'Already used' : undefined),
        }));
        const check = cancelled(await p.text({ message: 'Check command (optional, key "c" in the panel)', placeholder: 'npm test', defaultValue: '' }));
        projects.push({ name: name.trim(), path: dir, ...(check.trim() ? { check: check.trim() } : {}) });
        more = cancelled(await p.confirm({ message: 'Add another project?', initialValue: false }));
      }
      if (!projects.length) { p.cancel('At least one project is needed.'); process.exit(1); }
      st.projects = projects;
    },
    // 3. colours
    async () => {
      const primary = await askColour('Main colour', st.primary ?? prevTheme.primary ?? DEFAULT_PRIMARY);
      let secondary = null;
      const wantSecondary = cancelled(await p.confirm({ message: 'Choose secondary colours too? (otherwise they are derived from the main one)', initialValue: !!(st.secondary ?? prevTheme.secondary) }));
      if (wantSecondary) secondary = await askColour('Secondary colour (git branch, "ok" marks, pink and cyan of the terminal)', st.secondary ?? prevTheme.secondary ?? 'd4577a');
      st.primary = primary; st.secondary = secondary;
      st.mapper = makeMapper({ primary, secondary });
      p.log.step(`Main ${swatch(st.mapper.primary)} #${st.mapper.primary}${secondary ? `   Secondary ${swatch(secondary)} #${secondary}` : ''}`);
      if (st.mapper.adjusted) p.log.warn(`#${primary} is too dark to read on a near-black background; using #${st.mapper.primary} instead.`);
    },
    // 4. font
    async () => { st.font = await askFont(st.font ?? prevTheme.font); },
    // 5. options and modules
    async () => {
      const custom = CUSTOMISE || cancelled(await p.confirm({ message: 'Customise layout and panel? (defaults are fine)', initialValue: false }));
      if (!custom) return;
      const r = cancelled(await p.select({ message: 'Share of the screen for Claude Code', initialValue: st.opts.ratio, options: [
        { value: 0.6, label: '60 %' }, { value: 0.7, label: '70 %' }, { value: 0.75, label: '75 % (3/4)' }, { value: 0.8, label: '80 %' }] }));
      const feats = cancelled(await p.multiselect({ message: 'Show', required: false,
        initialValues: ['system', 'statusLine'].filter((k) => st.opts[k]),
        options: [{ value: 'system', label: 'Memory and disk in the panel' }, { value: 'statusLine', label: 'Rei status line in Claude Code' }] }));
      st.opts = { ratio: r, system: feats.includes('system'), statusLine: feats.includes('statusLine') };
    },
    // 6. the column: programs from the catalog (none by default; Rei installs nothing on its own)
    async () => {
      const catalog = readCatalog(repo);
      if (!catalog.length) return;
      const installed = (c) => !!onPath(c.command[0]);
      const selected = cancelled(await p.multiselect({
        message: 'Column next to Claude Code: add programs from the catalog? (none selected = the Rei panel alone)',
        required: false,
        initialValues: st.column?.selected ?? catalogIdsIn(existing?.layout?.panes),
        options: catalog.map((c) => ({ value: c.id, label: `${c.name} (${c.category})`, hint: installed(c) ? 'installed' : c.description })),
      }));
      const missing = catalog.filter((c) => selected.includes(c.id) && !installed(c));
      let install = [];
      if (missing.length) {
        const names = missing.map((c) => c.name).join(', ');
        if (hasWinget()) {
          if (cancelled(await p.confirm({ message: `Not installed: ${names}. Install with winget?`, initialValue: true }))) install = missing;
        } else {
          const urls = missing.map((c) => `  ${c.url}`).join('\n');
          p.log.warn(`Not installed: ${names}. Until you install ${missing.length > 1 ? 'them' : 'it'}, rei leaves ${missing.length > 1 ? 'those panes' : 'that pane'} out.\n${urls}`);
        }
      }
      st.column = { selected, install, panes: mergeCatalogPanes(existing?.layout?.panes, selected, catalog) };
    },
    // 7. progress bar
    async () => {
      st.bar = cancelled(await p.select({ message: 'Progress bar style (panel and status line)', initialValue: st.bar ?? (['/', '|'].includes(existing?.bar) ? existing.bar : 'block'), options: [
        { value: 'block', label: '██████░░░░ 60%  (blocks)' }, { value: '|', label: '||||||.... 60%' }, { value: '/', label: '//////.... 60%' }] }));
    },
    // 8. summary
    async () => {
      const col = st.column;
      const plan = [
        `Write ${path.join(repo, 'config', 'projects.json')} (${st.projects.length} project(s))`,
        `Write the Windows Terminal profiles and colour scheme "Rei" to ${fragmentFile()}${st.font.family || st.font.size ? ' (with your font)' : ''}`,
        ...(st.font.install ? [`Install the font ${st.font.install.family} with winget`] : []),
        ...(col && col.panes !== undefined ? [`Column next to Claude Code: ${col.panes === null ? 'the Rei panel alone' : col.panes.map((e) => (typeof e === 'string' ? e : e.command)).join(', ')}`] : []),
        ...(col?.install ?? []).map((c) => `Install ${c.name} with winget (${c.winget})`),
        `${hasBlock(profilePath() || '') ? 'Update' : 'Add'} the rei function in your PowerShell profile`,
      ];
      p.note(plan.map((l) => `• ${l}`).join('\n'), DRY ? 'Would do (dry run)' : 'About to do');
      if (DRY) { p.outro('Dry run: nothing was changed.'); process.exit(0); }
      if (!cancelled(await p.confirm({ message: 'Go ahead?', initialValue: true }))) { p.cancel('Nothing was changed.'); process.exit(0); }
    },
  ];

  p.log.message('Esc goes back to the previous step.');
  for (let i = 0; i < steps.length;) {
    try { await steps[i](); i++; } catch (e) {
      if (e !== BACK) throw e;
      if (i === 0) { p.cancel('Cancelled. Nothing was changed.'); process.exit(1); }
      i--;
    }
  }

  // 9. apply
  const { projects, mapper, font, opts, bar, secondary, column } = st;
  if (font.install) {
    p.log.step(`Installing ${font.install.family} with winget`);
    if (!wingetInstall(font.install.winget)) p.log.warn('winget could not install the font. The profile still uses it; install it by hand and restart Windows Terminal.');
  }
  for (const c of column?.install ?? []) {
    p.log.step(`Installing ${c.name} with winget`);
    if (!wingetInstall(c.winget)) p.log.warn(`winget could not install ${c.name}. rei leaves its pane out until it is installed: winget install --id ${c.winget} --exact`);
  }
  const s = p.spinner();
  s.start('Applying');
  const customTheme = mapper.primary !== DEFAULT_PRIMARY || !!secondary || !!font.family || !!font.size;
  const theme = customTheme ? { primary: mapper.primary, ...(secondary ? { secondary } : {}), ...(font.family || font.size ? { font: { ...(font.family ? { family: font.family } : {}), ...(font.size ? { size: font.size } : {}) } } : {}) } : null;
  writeConfig(repo, buildConfig(existing, { projects, ...opts, bar, colors: customTheme ? panelColors(mapper) : null, theme, panes: column?.panes }));
  writeFragment(repo, mapper, { family: font.family, size: font.size });
  const ps = powershell(['-File', installScript(repo)]);
  s.stop(ps.status === 0 ? 'Done' : 'Finished with a profile error');
  if (ps.status !== 0) p.log.error((ps.stderr || ps.stdout).trim());
  p.log.info('If Windows Terminal is open, close it completely and open it again so it loads the Rei profile.');

  // 10. Claude Code
  p.log.success('Open a new PowerShell window and run: rei');
  const open = await p.confirm({ message: 'Open Claude Code to set up the panel for you? It asks what you want to see and builds it (checked and reversible).', initialValue: true });
  if (open === true) launchClaude(repo);
  p.outro('Rei is ready. To change anything later, run: rei -Customize');
}

// The prompt is one line with no inner quotes so it survives cmd.exe; the real brief is in the repo.
function launchClaude(repo) {
  if (!checkRequirements().find((r) => r.name === 'Claude Code')?.ok) {
    p.log.warn('Claude Code is not installed: npm install -g @anthropic-ai/claude-code');
    return;
  }
  p.log.info('Opening Claude Code. It will ask what you want in the panel; leave it with /exit when done.');
  spawnSync('claude', ['"Follow docs/customise-with-claude.md to customise Rei for me."'], { cwd: repo, stdio: 'inherit', shell: true });
}

async function locateRepo() {
  if (inCheckout) {
    p.log.info(`Using the checkout at ${here}`);
    return here;
  }
  const dir = path.resolve(quit(await p.text({ message: 'Where should Rei be installed?', initialValue: 'C:/code/rei' })));
  if (fs.existsSync(path.join(dir, 'scripts', 'rei.ps1'))) return installDeps(dir);
  if (fs.existsSync(dir) && fs.readdirSync(dir).length) { p.cancel(`${dir} exists and is not a Rei checkout.`); process.exit(1); }
  if (DRY) { p.log.info(`Would clone ${REPO_URL} into ${dir} and install its dependencies`); return dir; }
  const r = spawnSync('git', ['clone', REPO_URL, dir], { stdio: 'inherit' });
  if (r.status !== 0) { p.cancel('git clone failed.'); process.exit(1); }
  return installDeps(dir);
}

// Under npx this installer runs from npx's cache, which has its dependencies; the checkout it installs
// into may not. rei -Customize and rei -Uninstall run the checkout's installer, so it needs them too.
function installDeps(dir) {
  if (DRY || fs.existsSync(path.join(dir, 'node_modules', '@clack', 'prompts'))) return dir;
  p.log.info(`Installing the installer's dependencies in ${dir}`);
  const r = spawnSync('npm', ['ci', '--omit=dev', '--no-audit', '--no-fund'], { cwd: dir, stdio: 'inherit', shell: true });
  if (r.status !== 0) p.log.warn(`npm ci failed in ${dir}: rei -Customize and rei -Uninstall will install them when run.`);
  return dir;
}

async function uninstall(repo) {
  const prof = profilePath();
  const plan = [
    `Remove the Rei profile and colour scheme (${fragmentFile()})`,
    `Remove the rei block from ${prof}`,
    `Keep ${repo} and config/projects.json (your data)`,
  ];
  p.note(plan.map((l) => `• ${l}`).join('\n'), DRY ? 'Would do (dry run)' : 'About to do');
  if (DRY) { p.outro('Dry run: nothing was changed.'); return; }
  if (!quit(await p.confirm({ message: 'Uninstall Rei?', initialValue: false }))) { p.cancel('Nothing was changed.'); return; }
  removeFragment();
  if (prof) uninstallBlock(prof);
  p.outro(`Uninstalled. Delete ${repo} yourself if you want it gone, and open a new PowerShell window.`);
}

main().catch((e) => { p.cancel(e === BACK ? 'Cancelled.' : String(e?.stack || e)); process.exit(1); });
