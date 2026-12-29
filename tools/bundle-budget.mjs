#!/usr/bin/env node
// Gzip budgets for the JavaScript a page loads first, read from the Vite manifest. Copy to scripts/bundle-budget.mjs.
//
//   node scripts/bundle-budget.mjs [scripts/bundle-budgets.json]
//
// The budgets file (tools/bundle-budgets.json of the kit is the example):
//   build      the build folder; "manifest" is the manifest inside it (default manifest.json, or .vite/manifest.json)
//   pages      {"folder": "...", "match": "regex", "ignore": "regex"}: the page components on disk. Every one must be a chunk of
//              the manifest and be in "budgets" or in "exempt"
//   shared     manifest keys that every page loads (the app entry); they count in every page's size
//   budgets    {"<manifest key>": <bytes, gzip>}: the page, its static imports and the shared entries, each file once
//   exempt     {"<manifest key>": "<reason>"}
//   deferred   manifest keys that must exist and must never be part of what a page or a shared entry loads first
//   forbidden  [{"chunk": "regex", "entries": "regex", "reason": "..."}]: no chunk whose key or file matches "chunk" in the first
//              load of an entry whose key matches "entries". A "chunk" that matches nothing in the manifest fails: it is a
//              renamed chunk, not a clean build
// A budget or exemption for a page that is gone fails, and so does a run that finds no page or cannot read a file.

import { existsSync, readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import { gzipSync } from 'node:zlib';

class Failure extends Error {}

function readJson(file, what) {
    let text;
    try {
        text = readFileSync(file, 'utf8');
    } catch {
        throw new Failure(`cannot read the ${what} ${file}`);
    }
    try {
        return JSON.parse(text);
    } catch (error) {
        throw new Failure(`the ${what} ${file} is not JSON (${error.message})`);
    }
}

const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);

function settings(file) {
    const config = readJson(file, 'budgets file');
    const known = ['build', 'manifest', 'pages', 'shared', 'budgets', 'exempt', 'deferred', 'forbidden'];
    if (!isObject(config)) throw new Failure(`${file} is not an object`);
    const unknown = Object.keys(config).filter((key) => !known.includes(key));
    if (unknown.length) throw new Failure(`${file} has keys this script does not read: ${unknown.join(', ')}`);
    if (typeof config.build !== 'string') throw new Failure(`${file} needs "build", the build folder`);
    if (!isObject(config.pages) || typeof config.pages.folder !== 'string' || typeof config.pages.match !== 'string') {
        throw new Failure(`${file} needs "pages" with "folder" and "match"`);
    }
    if (!isObject(config.budgets)) throw new Failure(`${file} needs "budgets"`);
    return { shared: [], exempt: {}, deferred: [], forbidden: [], ...config };
}

function pageFiles({ folder, match, ignore }) {
    let entries;
    try {
        entries = readdirSync(folder, { recursive: true, withFileTypes: true });
    } catch {
        throw new Failure(`cannot read the pages folder ${folder}`);
    }
    const wanted = new RegExp(match);
    const skipped = ignore ? new RegExp(ignore) : null;
    return entries
        .filter((entry) => entry.isFile())
        .map((entry) => path.join(entry.parentPath, entry.name).split(path.sep).join('/'))
        .filter((file) => wanted.test(file) && !(skipped && skipped.test(file)))
        .sort();
}

function main(configFile) {
    const config = settings(configFile);
    const manifestFile = config.manifest
        ? path.join(config.build, config.manifest)
        : ['manifest.json', '.vite/manifest.json'].map((name) => path.join(config.build, name)).find((file) => existsSync(file));
    if (!manifestFile) throw new Failure(`no manifest in ${config.build}: build first`);
    const manifest = readJson(manifestFile, 'manifest');
    if (!isObject(manifest) || Object.keys(manifest).length === 0) throw new Failure(`the manifest ${manifestFile} is empty`);

    // The keys of one first load: the entry and everything it imports statically.
    const closure = (keys) => {
        const seen = new Set();
        const visit = (key) => {
            if (seen.has(key)) return;
            const chunk = manifest[key];
            if (!chunk || typeof chunk.file !== 'string') throw new Failure(`the manifest has no chunk "${key}"`);
            seen.add(key);
            (chunk.imports ?? []).forEach(visit);
        };
        keys.forEach(visit);
        return [...seen];
    };
    const sizes = new Map();
    const gzipBytes = (file) => {
        if (!sizes.has(file)) {
            try {
                sizes.set(file, gzipSync(readFileSync(path.join(config.build, file))).length);
            } catch {
                throw new Failure(`cannot read ${path.join(config.build, file)}, which the manifest names`);
            }
        }
        return sizes.get(file);
    };

    const problems = [];
    const pages = pageFiles(config.pages);
    if (pages.length === 0) throw new Failure(`no page in ${config.pages.folder} matches ${config.pages.match}`);

    for (const page of pages) {
        if (!manifest[page]) {
            problems.push(`${page} is no chunk of the manifest, so its size cannot be read (load pages lazily, or name the file in pages.ignore)`);
        } else if (!(page in config.budgets) && !(page in config.exempt)) {
            problems.push(`${page} has no budget and no exemption`);
        }
    }
    for (const [list, name] of [
        [config.budgets, 'budgets'],
        [config.exempt, 'exempt'],
    ]) {
        for (const key of Object.keys(list)) {
            if (!pages.includes(key)) problems.push(`${name} names ${key}, which is no page of ${config.pages.folder}`);
        }
    }
    for (const [key, reason] of Object.entries(config.exempt)) {
        if (typeof reason !== 'string' || reason.trim() === '') problems.push(`the exemption of ${key} has no reason`);
        if (key in config.budgets) problems.push(`${key} has a budget and an exemption: keep one`);
    }

    const rows = [];
    for (const page of pages.filter((candidate) => manifest[candidate])) {
        const loaded = closure([...config.shared, page]);
        const files = new Set(loaded.map((key) => manifest[key].file).filter((file) => /\.[cm]?js$/.test(file)));
        const bytes = [...files].reduce((total, file) => total + gzipBytes(file), 0);
        const budget = config.budgets[page];
        if (budget !== undefined) {
            if (!Number.isInteger(budget) || budget < 1) problems.push(`the budget of ${page} is not a whole number of bytes`);
            else if (bytes > budget) problems.push(`${page} loads ${bytes} bytes gzip, over its budget of ${budget}`);
            rows.push(`${String(bytes).padStart(9)} of ${String(budget).padStart(9)}  ${page}`);
        }
        for (const key of config.deferred) {
            const chunk = manifest[key];
            if (chunk && files.has(chunk.file)) problems.push(`${key} is deferred and ${page} loads it at first`);
        }
    }
    for (const key of config.deferred) {
        if (!manifest[key]) problems.push(`deferred names ${key}, which the manifest does not have`);
    }

    for (const rule of config.forbidden) {
        if (!rule || typeof rule.chunk !== 'string' || typeof rule.entries !== 'string') {
            throw new Failure('every "forbidden" rule needs "chunk" and "entries"');
        }
        const chunk = new RegExp(rule.chunk);
        const entries = new RegExp(rule.entries);
        const banned = (key) => chunk.test(key) || chunk.test(manifest[key].file);
        if (!Object.keys(manifest).some(banned)) problems.push(`forbidden chunk ${rule.chunk} matches nothing in the manifest: renamed?`);
        const targets = Object.keys(manifest).filter((key) => entries.test(key));
        if (targets.length === 0) problems.push(`forbidden entries ${rule.entries} matches nothing in the manifest`);
        for (const target of targets) {
            const hit = closure([target]).find(banned);
            if (hit) problems.push(`${target} loads ${hit} at first${rule.reason ? ` (${rule.reason})` : ''}`);
        }
    }

    if (rows.length) console.log(rows.join('\n'));
    if (problems.length) {
        problems.forEach((problem) => console.error(`Bundle budget: ${problem}`));
        throw new Failure(`${problems.length} problem(s)`);
    }
    console.log(`Bundle budget: ${pages.length} page(s), ${rows.length} within budget, ${pages.length - rows.length} exempt.`);
}

if (process.argv.length > 3 || process.argv[2]?.startsWith('-')) {
    console.error('Usage: node bundle-budget.mjs [scripts/bundle-budgets.json]');
    process.exit(64);
}
try {
    main(process.argv[2] ?? 'scripts/bundle-budgets.json');
} catch (error) {
    console.error(`Bundle budget: ${error instanceof Failure ? error.message : error.stack}. FAILS`);
    process.exitCode = 1;
}
