#!/usr/bin/env node
// No commit and no release version in the built chunks or their names. Copy to scripts/names-stable.mjs.
//
//   node scripts/names-stable.mjs [--dir public/build/assets] [--value TEXT]... [--env NAME]... [--allow regex]...
//
// A chunk that carries the commit or the version changes its hashed name on every release, although its source did not change:
// every visitor downloads it again, and a tab opened before the deploy asks for a file that is gone. Such a value belongs in a
// file that is read at run time (a meta tag, a small JSON file), not in a chunk.
// Looked for: the commit of HEAD and of GITHUB_SHA, BITBUCKET_COMMIT, CI_COMMIT_SHA (in full and abbreviated to 7, 8 and 12),
// plus every --value and the value of every --env variable. --allow exempts files by their path inside the folder.
// Nothing to look for, a folder without chunks, or a file that cannot be read, fails.

import { execFileSync } from 'node:child_process';
import { readdirSync, readFileSync } from 'node:fs';
import path from 'node:path';
import process from 'node:process';

const USAGE = 'Usage: node names-stable.mjs [--dir public/build/assets] [--value TEXT]... [--env NAME]... [--allow regex]...';

class Failure extends Error {}

function options(argv) {
    const result = { dir: ['public/build/assets'], value: [], env: [], allow: [] };
    let folder;
    for (let index = 0; index < argv.length; index += 2) {
        const name = argv[index].replace(/^--/, '');
        const value = argv[index + 1];
        if (!argv[index].startsWith('--') || !(name in result) || value === undefined) {
            console.error(USAGE);
            process.exit(64);
        }
        if (name === 'dir') folder = value;
        else result[name].push(value);
    }
    return { ...result, dir: folder ?? result.dir[0] };
}

function values(config) {
    const found = new Map();
    const commits = [process.env.GITHUB_SHA, process.env.BITBUCKET_COMMIT, process.env.CI_COMMIT_SHA];
    try {
        commits.push(execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim());
    } catch {
        // No repository: the variables and the arguments are what is left, and none at all fails below.
    }
    for (const commit of commits) {
        if (commit && /^[0-9a-f]{40}$/.test(commit)) {
            for (const length of [40, 12, 8, 7]) found.set(commit.slice(0, length), `the commit ${commit.slice(0, 12)}`);
        }
    }
    const given = [...config.value.map((value) => [value, `the value "${value}"`])];
    for (const name of config.env) {
        const value = process.env[name];
        if (!value) throw new Failure(`--env ${name}: the variable is not set`);
        given.push([value, `the value of ${name}`]);
    }
    for (const [value, label] of given) {
        if (value.length < 5) throw new Failure(`${label} is shorter than 5 characters and would match by chance`);
        found.set(value, label);
    }
    if (found.size === 0) throw new Failure('no commit and no value to look for');
    return found;
}

function main(config) {
    const wanted = values(config);
    let entries;
    try {
        entries = readdirSync(config.dir, { recursive: true, withFileTypes: true });
    } catch {
        throw new Failure(`cannot read ${config.dir}: build first`);
    }
    const allowed = config.allow.map((pattern) => new RegExp(pattern));
    const files = entries
        .filter((entry) => entry.isFile())
        .map((entry) => path.relative(config.dir, path.join(entry.parentPath, entry.name)).split(path.sep).join('/'))
        .filter((file) => !allowed.some((pattern) => pattern.test(file)));
    const chunks = files.filter((file) => /\.([cm]?js|css)$/.test(file));
    if (chunks.length === 0) throw new Failure(`${config.dir} holds no .js or .css file`);

    const problems = [];
    for (const file of files) {
        const text = chunks.includes(file) ? readFileSync(path.join(config.dir, file), 'latin1') : '';
        const labels = new Set();
        for (const [value, label] of wanted) {
            if (file.includes(value)) labels.add(`${file}: ${label} is in the file name`);
            if (text.includes(Buffer.from(value, 'utf8').toString('latin1'))) labels.add(`${file}: ${label} is in the content`);
        }
        problems.push(...labels);
    }
    if (problems.length) {
        problems.forEach((problem) => console.error(`Stable names: ${problem}`));
        throw new Failure(`${problems.length} chunk(s) change on every release`);
    }
    console.log(`Stable names: ${chunks.length} chunk(s), none holds the commit or a release value.`);
}

const config = options(process.argv.slice(2));
try {
    main(config);
} catch (error) {
    console.error(`Stable names: ${error instanceof Failure ? error.message : error.stack}. FAILS`);
    process.exitCode = 1;
}
