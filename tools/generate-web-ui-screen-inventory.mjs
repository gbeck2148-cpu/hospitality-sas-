#!/usr/bin/env node

import { readdir, readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const appPath = path.join(root, 'ui/src/App.tsx');
const sidebarPath = path.join(root, 'ui/src/components/layout/Sidebar.tsx');
const outputPath = path.join(root, 'docs/web-ui-screen-inventory.md');
const appSource = await readFile(appPath, 'utf8');
const sidebarSource = await readFile(sidebarPath, 'utf8');

async function findTsxFiles(directory) {
  const entries = await readdir(directory, { withFileTypes: true });
  const files = await Promise.all(entries.map(async entry => {
    const fullPath = path.join(directory, entry.name);
    if (entry.isDirectory()) return findTsxFiles(fullPath);
    return entry.isFile() && entry.name.endsWith('.tsx') ? [fullPath] : [];
  }));
  return files.flat().sort();
}

function sourcePath(file) {
  return path.relative(root, file).split(path.sep).join('/');
}

function lineAt(source, index) {
  return source.slice(0, index).split('\n').length;
}

function routeComponentMap(source) {
  const components = new Map();
  const lazyImport = /const\s+(\w+)\s*=\s*lazy\(\(\)\s*=>\s*import\('([^']+)'\)(?:\.then\(module\s*=>\s*\(\{\s*default:\s*module\.(\w+)\s*\}\)\))?\);/g;
  for (const match of source.matchAll(lazyImport)) {
    const [, localName, importPath, namedExport] = match;
    const pagePath = path.resolve(path.dirname(appPath), `${importPath}.tsx`);
    components.set(localName, {
      file: pagePath,
      exportName: namedExport ?? 'default',
    });
  }
  return components;
}

function routeInventory(source, components) {
  const routes = [];
  const parentPaths = [];
  for (const line of source.split('\n')) {
    if (/<\/Route>/.test(line)) {
      parentPaths.pop();
      continue;
    }

    if (!/<Route\b/.test(line)) continue;
    const pathMatch = line.match(/\bpath="([^"]+)"/);
    const indexRoute = /\bindex\b/.test(line);
    const routePart = indexRoute ? '' : pathMatch?.[1];
    const parentPath = parentPaths.at(-1) ?? '';
    const fullPath = routePart === undefined
      ? parentPath || '/'
      : routePart.startsWith('/')
        ? routePart
        : `${parentPath.replace(/\/$/, '')}/${routePart}` || '/';
    const pageComponent = [...line.matchAll(/<([A-Z]\w*)\b/g)]
      .map(match => match[1])
      .find(name => components.has(name));

    if (pageComponent) {
      routes.push({
        path: fullPath === '/admin/' ? '/admin' : (fullPath || '/'),
        component: pageComponent,
        module: line.match(/moduleKey="([^"]+)"/)?.[1] ?? '',
        permission: line.match(/controllers="([^"]+)"/)?.[1]
          ?? line.match(/controllers=\{\[([^\]]+)\]\}/)?.[1].replace(/['"]/g, '').split(',').map(value => value.trim()).join(', ')
          ?? (/\bactions=/.test(line) ? 'action-level permission' : ''),
      });
    }

    if (pathMatch && !line.trimEnd().endsWith('/>')) {
      parentPaths.push(fullPath);
    }
  }
  return routes;
}

function navigationLabels(source) {
  const labels = new Map();
  const item = /\bto:\s*'([^']+)'\s*,\s*label:\s*'([^']+)'/g;
  for (const match of source.matchAll(item)) {
    const [, target, label] = match;
    const pathname = target.split('?')[0];
    labels.set(pathname, [...(labels.get(pathname) ?? []), label]);
  }
  return labels;
}

function navigationGroups(source) {
  const groupPattern = /\{\s*label:\s*'([^']+)'\s*,\s*items:\s*\[/g;
  const matches = [...source.matchAll(groupPattern)];
  return matches.map((match, index) => {
    const start = match.index;
    const end = matches[index + 1]?.index ?? source.length;
    const groupSource = source.slice(start, end);
    const itemPattern = /\bto:\s*'([^']+)'\s*,\s*label:\s*'([^']+)'/g;
    const items = [...groupSource.matchAll(itemPattern)].map(item => ({
      path: item[1],
      label: item[2],
    }));
    return { label: match[1], items };
  });
}

function tagEnd(source, start) {
  let quote = '';
  let braces = 0;
  for (let index = start; index < source.length; index += 1) {
    const char = source[index];
    if (quote) {
      if (char === quote && source[index - 1] !== '\\') quote = '';
      continue;
    }
    if ((char === '"' || char === "'" || char === '`') && braces > 0) {
      quote = char;
      continue;
    }
    if (char === '{') braces += 1;
    else if (char === '}') braces -= 1;
    else if (char === '>' && braces === 0) return index;
  }
  return -1;
}

function attributes(source) {
  const result = {};
  const attribute = /\b(aria-label|aria-labelledby|title|placeholder|name|type|role|to|href|value|id|onClose)\s*=\s*(?:"([^"]*)"|'([^']*)'|\{([^{}]*)\})/g;
  for (const match of source.matchAll(attribute)) {
    result[match[1]] = match[2] ?? match[3] ?? `{${match[4]}}`;
  }
  return result;
}

function staticText(source) {
  return source
    .replace(/\{(?:[^{}]|\{[^{}]*\})*\}/g, ' ')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/\s+/g, ' ')
    .trim();
}

function exportedComponentSource(source, exportName) {
  if (!exportName || exportName === 'default') return source;
  const startPattern = new RegExp(`^export\\s+(?:default\\s+)?(?:async\\s+)?(?:function|const)\\s+${exportName}\\b`, 'm');
  const startMatch = startPattern.exec(source);
  if (!startMatch) return source;
  const start = startMatch.index;
  const nextExport = /^export\s/mg;
  nextExport.lastIndex = start + startMatch[0].length;
  const end = nextExport.exec(source)?.index ?? source.length;
  return `${'\n'.repeat(lineAt(source, start) - 1)}${source.slice(start, end)}`;
}

function collectTags(source, tagNames) {
  const found = [];
  const opening = new RegExp(`<(${tagNames.join('|')})\\b`, 'g');
  for (const match of source.matchAll(opening)) {
    const name = match[1];
    const start = match.index;
    const end = tagEnd(source, start);
    if (end < 0) continue;
    const attrs = attributes(source.slice(start + name.length + 1, end));
    const selfClosing = source.slice(start, end).trimEnd().endsWith('/');
    const closeToken = `</${name}>`;
    const close = selfClosing ? -1 : source.indexOf(closeToken, end + 1);
    const body = close < 0 ? '' : source.slice(end + 1, close);
    found.push({
      name,
      attrs,
      text: staticText(body),
      line: lineAt(source, start),
      body,
    });
  }
  return found;
}

function headingInventory(source) {
  return collectTags(source, ['h1', 'h2', 'h3'])
    .map(tag => tag.text)
    .filter(Boolean);
}

function buttonInventory(source) {
  return collectTags(source, ['button', 'Button']).map(button => {
    const label = button.attrs['aria-label']
      ?? button.attrs.title
      ?? (button.text || button.attrs.name || 'unlabeled / dynamic');
    return `${label} (L${button.line})`;
  });
}

function fieldInventory(source) {
  return collectTags(source, ['input', 'select', 'textarea']).map(field => {
    const descriptor = [
      field.attrs['aria-label'],
      field.attrs.placeholder,
      field.attrs.name,
      field.attrs.type && field.name === 'input' ? `type=${field.attrs.type}` : '',
    ].filter(Boolean).join(' / ') || 'label association needs visual/runtime review';
    return `${field.name}: ${descriptor} (L${field.line})`;
  });
}

function tabInventory(source) {
  const tabs = collectTags(source, ['button', 'Button', 'Tab'])
    .filter(tab => tab.attrs.role === 'tab' || tab.name === 'Tab')
    .map(tab => tab.text || tab.attrs['aria-label'] || tab.attrs.title || 'dynamic tab label');
  const collectionPattern = /\b(?:const|let)\s+([\w]*(?:tabs|Tabs|tabItems|visibleTabs|TabItems))\b/g;
  for (const match of source.matchAll(collectionPattern)) {
    const assignment = source.indexOf('=', match.index + match[0].length);
    if (assignment < 0) continue;
    const semicolon = source.indexOf(';', assignment);
    const block = source.slice(assignment, semicolon < 0 ? source.length : semicolon);
    const labels = /\blabel\s*:\s*(['"`])([^'"`]+)\1/g;
    for (const label of block.matchAll(labels)) tabs.push(label[2]);
  }
  for (const match of source.matchAll(/\(\s*\[([^\]]+)\]\s+as\s+const\s*\)/g)) {
    const labels = /\blabel\s*:\s*(['"`])([^'"`]+)\1/g;
    const choices = [...match[1].matchAll(labels)].map(label => label[2]);
    if (choices.length) {
      tabs.push(...choices);
    } else {
      const values = /['"]([^'"]+)['"]/g;
      for (const value of match[1].matchAll(values)) tabs.push(value[1].replaceAll('-', ' '));
    }
  }
  const specificTabs = [...new Set(tabs.filter(tab => tab !== 'dynamic tab label'))];
  if (!specificTabs.length && /\b(?:activeTab|setActiveTab)\b/.test(source)) specificTabs.push('Tab state detected; verify tab labels in the embedded panel.');
  return specificTabs.length ? specificTabs : [...new Set(tabs)];
}

function popupInventory(source) {
  const entries = [];
  const idLabels = new Map();
  for (const match of source.matchAll(/\bid=["']([^"']+)["']/g)) {
    const openingStart = source.lastIndexOf('<', match.index);
    if (openingStart < 0) continue;
    const openingEnd = tagEnd(source, openingStart);
    if (openingEnd < 0) continue;
    const tagName = source.slice(openingStart + 1).match(/^[\w.-]+/)?.[0];
    if (!tagName) continue;
    const closing = source.indexOf(`</${tagName}>`, openingEnd + 1);
    idLabels.set(match[1], staticText(source.slice(openingEnd + 1, closing < 0 ? openingEnd + 1 : closing)));
  }
  const modalTags = collectTags(source, ['Modal', 'OneTimeSecretModal']);
  for (const modal of modalTags) {
    const title = modal.attrs.title ?? modal.attrs['aria-label'] ?? modal.attrs['aria-labelledby'] ?? 'dynamic title';
    const trigger = modal.attrs.onClose?.match(/\bset[A-Z]\w*/)?.[0];
    entries.push(`<${modal.name}> “${title}”${trigger ? ` · state ${trigger}` : ''} (L${modal.line})`);
  }
  for (const tag of collectTags(source, ['dialog'])) {
    entries.push(`<dialog>${tag.attrs['aria-label'] ? ` “${tag.attrs['aria-label']}”` : ''} (L${tag.line})`);
  }
  for (const match of source.matchAll(/role=["']dialog["']/g)) {
    const openingStart = source.lastIndexOf('<', match.index);
    const openingEnd = openingStart < 0 ? -1 : tagEnd(source, openingStart);
    const attrs = openingEnd < 0 ? {} : attributes(source.slice(openingStart, openingEnd));
    const labelled = attrs['aria-labelledby'] && idLabels.get(attrs['aria-labelledby']);
    const label = attrs['aria-label'] ?? labelled ?? attrs['aria-labelledby'] ?? 'dialog';
    entries.push(`role="dialog" “${label}” (L${lineAt(source, match.index)})`);
  }
  for (const match of source.matchAll(/<([A-Z]\w*(?:Modal|Dialog|Popover|Sheet))\b/g)) {
    if (['Modal', 'OneTimeSecretModal'].includes(match[1])) continue;
    entries.push(`<${match[1]}> (L${lineAt(source, match.index)})`);
  }
  for (const match of source.matchAll(/\b(?:set\w*(?:Modal|Dialog|Open)|open\w*(?:Modal|Dialog))\s*\(/g)) {
    entries.push(`${match[0].trim()} (L${lineAt(source, match.index)})`);
  }
  return [...new Set(entries)];
}

function linkInventory(source) {
  return collectTags(source, ['Link', 'NavLink', 'a']).map(link => {
    const label = link.text || link.attrs['aria-label'] || 'icon / dynamic';
    const target = link.attrs.to ?? link.attrs.href ?? 'dynamic destination';
    return `${label} → ${target} (L${link.line})`;
  });
}

function serviceImports(source) {
  const imports = [];
  const serviceImport = /import\s*\{([^}]+)\}\s*from\s*['"][^'"]*\/lib\/services['"]/g;
  for (const match of source.matchAll(serviceImport)) {
    imports.push(...match[1].split(',').map(name => name.trim()).filter(Boolean));
  }
  return [...new Set(imports)];
}

function serviceApiNames(source) {
  return [...new Set([...source.matchAll(/\b([A-Za-z]\w*Api)\./g)].map(match => match[1]))];
}

function exportedComponents(source) {
  return [...new Set([...source.matchAll(/^export\s+(?:default\s+)?(?:async\s+)?(?:function|const)\s+([A-Z]\w*)/gm)]
    .map(match => match[1]))];
}

function md(value) {
  return String(value ?? '').replaceAll('|', '\\|').replace(/\s+/g, ' ').trim();
}

const components = routeComponentMap(appSource);
const routes = routeInventory(appSource, components);
const labels = navigationLabels(sidebarSource);
const navGroups = navigationGroups(sidebarSource);
const uniqueComponents = new Map(routes.map(route => [route.component, route]));
const allPageFiles = await findTsxFiles(path.join(root, 'ui/src/pages'));
const allUiFiles = (await findTsxFiles(path.join(root, 'ui/src'))).filter(file => !file.endsWith('.test.tsx'));
const serviceSource = await readFile(path.join(root, 'ui/src/lib/services.ts'), 'utf8');
const serviceClients = [...serviceSource.matchAll(/^export const (\w+Api)\s*=/gm)].map(match => match[1]);
const screenData = await Promise.all(routes.map(async route => {
  const component = components.get(route.component);
  const fileSource = await readFile(component.file, 'utf8');
  const source = exportedComponentSource(fileSource, component.exportName);
  return {
    ...route,
    file: sourcePath(component.file),
    exportName: component.exportName,
    headings: headingInventory(source),
    buttons: buttonInventory(source),
    fields: fieldInventory(source),
    tabs: (() => {
      const componentTabs = tabInventory(source).filter(tab => tab !== 'dynamic tab label' && !tab.startsWith('Tab state detected'));
      return componentTabs.length ? componentTabs : tabInventory(fileSource);
    })(),
    popups: popupInventory(source),
    links: linkInventory(source),
    services: [...new Set([
      ...serviceImports(source).filter(name => !name.startsWith('type ')).map(name => name.replace(/^type\s+/, '').split(/\s+as\s+/).at(-1)),
      ...serviceApiNames(source),
    ])],
  };
}));

const pageFilesNotRouted = allPageFiles
  .filter(file => !file.endsWith('.test.tsx'))
  .filter(file => ![...uniqueComponents.keys()].some(component => path.resolve(file) === path.resolve(components.get(component)?.file ?? '')))
  .map(sourcePath);
const lines = [
  '# System-wide web UI screen and interaction inventory',
  '',
  `Generated from all non-test TSX sources under \`ui/src\`, the route tree, sidebar navigation, and API client declarations by \`node tools/generate-web-ui-screen-inventory.mjs\`.`,
  '',
  `- ${routes.length} routed page entries (${uniqueComponents.size} distinct page components).`,
  `- ${pageFilesNotRouted.length} additional non-routed page files/components plus ${allUiFiles.length} non-test frontend TSX files scanned.`,
  `- ${serviceClients.length} API client groups are declared in \`ui/src/lib/services.ts\`.`,
  '- Scope: the complete web frontend (tenant workspace, platform administration, auth, partner/portal flows, and shared UI), not backend-only API endpoints or mobile-only screens.',
  '- Source inventory: it lists statically declared routes, controls, tab labels, dialogs, and service clients. Data, permissions, and viewport conditions can add runtime variations.',
  '',
  '## App shells and shared experiences',
  '',
  '- **Tenant workspace:** authenticated `/` shell; responsive navigation drawer, header, notification bell, global search, theme toggle, and role/permission/module-filtered navigation.',
  '- **Authentication:** `/login`, `/register`, `/forgot-password`, `/reset-password`, OAuth callbacks (`/auth/callback/google`, `/auth/callback/apple`, `/auth/link-callback/google`).',
  '- **Meal portal:** `/meal-portal` and `/meal-portal/admin` are standalone portal experiences; `/meal-booking/*` is the tenant-side management workflow.',
  '- **Delivery rider:** `/rider` is a standalone rider workflow.',
  '- **Platform administration:** `/admin/login` plus nested `/admin/*` administration workspace.',
  '- **Cross-cutting states:** session restoration, lazy-load progress, access denied/module unavailable, entitlement/permission retry banners, empty/loading/error states, and mobile navigation open/close.',
  '',
  '## Sidebar navigation groups',
  '',
  'These are the web workspace navigation groups; visibility is filtered at runtime by role, permission, and subscription entitlement.',
  '',
  '| Navigation group | Items / routes |',
  '|---|---|',
];
for (const group of navGroups) {
  lines.push(`| ${md(group.label)} | ${group.items.map(item => `${md(item.label)} (\`${md(item.path)}\`)`).join('; ')} |`);
}

lines.push(
  '',
  '## Routed screen index',
  '',
  '| Route | Screen / menu label | Page component | Module gate | Permission gate | Source |',
  '|---|---|---|---|---|---|',
);

for (const route of routes) {
  const menu = labels.get(route.path)?.join(', ') ?? '';
  const routeTitle = menu || route.component.replace(/Page$/, '').replace(/([a-z])([A-Z])/g, '$1 $2');
  lines.push(`| \`${md(route.path)}\` | ${md(routeTitle)} | \`${route.component}\` | ${md(route.module || '—')} | ${md(route.permission || '—')} | [${md(path.basename(components.get(route.component).file))}](../${md(sourcePath(components.get(route.component).file))}) |`);
}

const modules = new Map();
for (const route of routes.filter(item => item.module)) {
  modules.set(route.module, [...(modules.get(route.module) ?? []), route]);
}
lines.push('', '## Entitled modules and mapped screens', '');
lines.push('Module keys below are the web app entitlement gates, not a complete product/service taxonomy. Routes without a gate are still listed in the routed screen index.', '');
lines.push('| Module key | Screens | Routes |', '|---|---|---|');
for (const [module, moduleRoutes] of modules) {
  lines.push(`| \`${module}\` | ${[...new Set(moduleRoutes.map(route => route.component))].map(name => `\`${name}\``).join(', ')} | ${moduleRoutes.map(route => `\`${route.path}\``).join(', ')} |`);
}

const apiConsumers = new Map(serviceClients.map(name => [name, new Set()]));
for (const screen of screenData) {
  for (const api of screen.services) {
    if (apiConsumers.has(api)) apiConsumers.get(api).add(screen.path);
  }
}
lines.push('', '## Frontend service/API client catalog', '');
lines.push('All named service client groups declared in [services.ts](../ui/src/lib/services.ts); these represent UI-to-API domains, not individual backend endpoints.', '');
lines.push('| Service client | Routed screen consumers detected |', '|---|---|');
for (const api of serviceClients) {
  const consumers = [...apiConsumers.get(api)];
  lines.push(`| \`${api}\` | ${consumers.length ? consumers.map(route => `\`${route}\``).join(', ') : 'Not found in route component imports; may be used by child/shared UI or not currently mounted.'} |`);
}

lines.push('', '## Per-screen controls and state surfaces', '');
lines.push('Buttons below are source-declared click targets, including icon-only controls when an accessible label is present. Tab candidates include segmented controls such as appearance options. Verify visual grouping, validation, and conditional content in the running app.', '');
for (const screen of screenData) {
  const menu = labels.get(screen.path)?.join(', ');
  const title = menu || screen.component.replace(/Page$/, '').replace(/([a-z])([A-Z])/g, '$1 $2');
  lines.push(`### ${screen.path} — ${title}`, '');
  lines.push(`Page source: [${screen.file.split('/').at(-1)}](../${screen.file}) · Component: \`${screen.component}\` · Module: \`${screen.module || 'none'}\` · Permission: \`${screen.permission || 'not declared on route'}\``, '');
  if (screen.headings.length) lines.push(`**Headings:** ${screen.headings.map(md).join('; ')}`, '');
  lines.push(`**Buttons / actions (${screen.buttons.length}):** ${screen.buttons.length ? screen.buttons.map(md).join('; ') : 'None statically detected.'}`, '');
  lines.push(`**Fields (${screen.fields.length}):** ${screen.fields.length ? screen.fields.map(md).join('; ') : 'None statically detected.'}`, '');
  lines.push(`**Tab candidates (${screen.tabs.length}):** ${screen.tabs.length ? screen.tabs.map(md).join('; ') : 'None statically detected.'}`, '');
  lines.push(`**Dialogs / popup candidates (${screen.popups.length}):** ${screen.popups.length ? screen.popups.map(md).join('; ') : 'None statically detected.'}`, '');
  lines.push(`**Links (${screen.links.length}):** ${screen.links.length ? screen.links.map(md).join('; ') : 'None statically detected.'}`, '');
  lines.push(`**Service APIs referenced:** ${screen.services.length ? screen.services.map(name => `\`${md(name)}\``).join(', ') : 'No direct \`lib/services\` API import detected.'}`, '');
}

lines.push('## Screens and embedded page files without direct routes', '');
lines.push('These files may render as tabs, panels, modals, or tests within a routed screen. They are intentionally listed for design review; tests are not screens.', '');
for (const file of pageFilesNotRouted) lines.push(`- [${path.basename(file)}](../${file})`);

lines.push('', '## Complete frontend TSX component/control index', '');
lines.push('This file-level pass includes routed files, embedded panels, shared components, and shell/provider sources. Routed-page details above are more screen-specific; this section ensures controls in co-located and shared code are not omitted.', '');
lines.push('| Source file | Exported components | Buttons / actions | Fields | Tabs | Popups | Service clients |', '|---|---|---|---|---|---|---|');
for (const file of allUiFiles) {
  const source = await readFile(file, 'utf8');
  const buttons = buttonInventory(source);
  const fields = fieldInventory(source);
  const tabs = tabInventory(source);
  const popups = popupInventory(source);
  const names = exportedComponents(source);
  const services = [...new Set([
    ...serviceImports(source).filter(name => !name.startsWith('type ')).map(name => name.replace(/^type\s+/, '').split(/\s+as\s+/).at(-1)),
    ...serviceApiNames(source),
  ])];
  const link = `[${path.basename(file)}](../${sourcePath(file)})`;
  lines.push(`| ${link} | ${names.length ? names.map(md).join(', ') : '—'} | ${buttons.length ? buttons.map(md).join('; ') : '—'} | ${fields.length ? fields.map(md).join('; ') : '—'} | ${tabs.length ? tabs.map(md).join('; ') : '—'} | ${popups.length ? popups.map(md).join('; ') : '—'} | ${services.length ? services.map(md).join(', ') : '—'} |`);
}

lines.push('', '## Mobile design capture checklist', '');
lines.push('- Capture each routed page at the target phone width in: initial/loading, populated, empty, validation/error, and permission/module-restricted states where applicable.');
lines.push('- For each listed action, open its resulting editor, confirmation, menu, or detail view; record dismissal, back behavior, save/cancel behavior, and destructive confirmation.');
lines.push('- Follow every in-page tab candidate and record the selected state, content, and any tab-specific actions.');
lines.push('- Exercise the tenant navigation drawer, search, notification panel, profile/theme actions, and platform-admin navigation as separate shell states.');
lines.push('- Include representative long lists, forms, keyboard-visible layouts, and scroll positions; source inventory cannot infer API-dependent content or every runtime branch.');
lines.push('', '## Inventory limitations', '');
lines.push('- Generated from route declarations and source-level JSX. Dynamically assembled labels, controls rendered by data, CSS-only interactions, canvas/maps, and controls implemented in shared children may not be attributed to the parent screen.');
lines.push('- The per-screen section covers routed page components. Follow links to shared components and inspect [shared UI](../ui/src/components/) and the applicable child pages when they own further interaction states.');
lines.push('- Re-run after UI changes with `node tools/generate-web-ui-screen-inventory.mjs`; update the checklist with screenshots separately when visual evidence is required.');

await writeFile(outputPath, `${lines.join('\n')}\n`);
console.log(`Wrote ${sourcePath(outputPath)}: ${routes.length} route entries, ${uniqueComponents.size} distinct page components.`);
