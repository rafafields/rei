import fs from 'node:fs';
import path from 'node:path';

/** catalog/panes.json: external programs for the column. [] when missing or broken. */
export function readCatalog(repo) {
  try { return JSON.parse(fs.readFileSync(path.join(repo, 'catalog', 'panes.json'), 'utf8')).panes ?? []; } catch { return []; }
}

const catalogId = (entry) => {
  const cmd = typeof entry === 'string' ? entry : Array.isArray(entry?.command) ? entry.command[0] : entry?.command;
  return typeof cmd === 'string' && cmd.startsWith('catalog:') ? cmd.slice(8) : null;
};

/** The catalog ids already in layout.panes, in order. */
export function catalogIdsIn(panes) {
  return (panes ?? []).map(catalogId).filter(Boolean);
}

/**
 * Pure: the new layout.panes after choosing `selected` catalog ids.
 * - Entries that are not from the catalog (the panel, your own programs) are kept where they are.
 * - Catalog entries still selected keep their place and their own size; unselected ones go.
 * - Newly selected ones go on top of the column, in catalog order.
 * - Without layout.panes, the column was the panel alone: it stays below the new ones.
 * Returns undefined when nothing changes, null when layout.panes can be dropped (back to the default).
 */
export function mergeCatalogPanes(panes, selected, catalog) {
  const had = Array.isArray(panes);
  const current = had ? panes : ['builtin:panel'];
  const before = catalogIdsIn(current);
  const kept = current.filter((e) => { const id = catalogId(e); return !id || selected.includes(id); });
  const added = catalog.map((c) => c.id).filter((id) => selected.includes(id) && !before.includes(id));
  const out = [...added.map((id) => `catalog:${id}`), ...kept];
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  if (same(out, current)) return undefined;
  return same(out, ['builtin:panel']) ? null : out;
}
