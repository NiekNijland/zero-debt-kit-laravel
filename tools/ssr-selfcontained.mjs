#!/usr/bin/env node
// Boots the server-side rendering bundle from a folder that has no node_modules above it and asks it for its health.
// Copy to scripts/ssr-selfcontained.mjs.
//
//   node scripts/ssr-selfcontained.mjs [--dir bootstrap/ssr] [--entry ssr.js] [--port 13714] [--health /health]
//                                      [--copy package.json]... [--render page.json]... [--timeout 30]
//
// A release that ships no node_modules needs a bundle that carries its dependencies. When it does not, the render server dies
// after the deploy and every page silently drops to client rendering. Parsing the bundle for bare imports is unreliable for
// generated code, so this starts the real thing in the condition of the host.
//   --port     the port the bundle listens on (it is compiled into the bundle)
//   --copy     a file placed beside the bundle's folder, as on the host; package.json when the release ships it
//   --render   a JSON page object posted to /render; a dependency that only a page imports lazily is found this way
// A missing bundle, a port that is already taken, a server that exits, never answers or answers badly, fails.

import { spawn } from 'node:child_process';
import { existsSync } from 'node:fs';
import { cp, mkdtemp, readdir, readFile, rm } from 'node:fs/promises';
import { connect } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import process from 'node:process';
import { setTimeout as delay } from 'node:timers/promises';

const USAGE =
    'Usage: node ssr-selfcontained.mjs [--dir bootstrap/ssr] [--entry ssr.js] [--port 13714] [--health /health] [--copy file]... [--render page.json]... [--timeout seconds]';

class Failure extends Error {}

function options(argv) {
    const result = { dir: 'bootstrap/ssr', entry: 'ssr.js', port: '13714', health: '/health', timeout: '30', copy: [], render: [] };
    for (let index = 0; index < argv.length; index += 2) {
        const name = argv[index].replace(/^--/, '');
        const value = argv[index + 1];
        if (!argv[index].startsWith('--') || !(name in result) || value === undefined) {
            console.error(USAGE);
            process.exit(64);
        }
        if (Array.isArray(result[name])) result[name].push(value);
        else result[name] = value;
    }
    for (const name of ['port', 'timeout']) {
        result[name] = Number(result[name]);
        if (!Number.isInteger(result[name]) || result[name] < 1) {
            console.error(USAGE);
            process.exit(64);
        }
    }
    return result;
}

function listening(port) {
    return new Promise((resolve) => {
        const socket = connect({ port, host: '127.0.0.1' });
        socket.once('connect', () => {
            socket.destroy();
            resolve(true);
        });
        socket.once('error', () => resolve(false));
    });
}

async function filesOf(directory) {
    const entries = await readdir(directory, { recursive: true, withFileTypes: true });
    return entries.filter((entry) => entry.isFile()).map((entry) => path.join(entry.parentPath, entry.name));
}

async function main(config) {
    const source = path.resolve(config.dir);
    if (!existsSync(path.join(source, config.entry))) {
        throw new Failure(`${path.join(config.dir, config.entry)} is missing: build the SSR bundle before this check`);
    }
    // An absolute path into the project's node_modules resolves from anywhere on this machine and nowhere on the host.
    const installed = path.join(process.cwd(), 'node_modules') + path.sep;
    for (const file of await filesOf(source)) {
        if (/\.[cm]?js$/.test(file) && (await readFile(file, 'utf8')).includes(installed)) {
            throw new Failure(`${path.relative(source, file)} names ${installed}, a path the host does not have`);
        }
    }
    if (await listening(config.port)) {
        throw new Failure(`port ${config.port} is already in use, so it cannot be told which process would answer: stop it first`);
    }

    const workspace = await mkdtemp(path.join(tmpdir(), 'ssr-selfcontained-'));
    let child;
    try {
        for (let parent = workspace; parent !== path.dirname(parent); parent = path.dirname(parent)) {
            if (existsSync(path.join(parent, 'node_modules'))) {
                throw new Failure(`${parent} holds node_modules, so the bundle would borrow from it: set TMPDIR to another folder`);
            }
        }
        await cp(source, path.join(workspace, 'ssr'), { recursive: true });
        for (const file of config.copy) {
            if (!existsSync(file)) throw new Failure(`--copy ${file}: no such file`);
            await cp(file, path.join(workspace, path.basename(file)));
        }

        let output = '';
        child = spawn(process.execPath, [path.join('ssr', config.entry)], {
            cwd: workspace,
            // HOME and NODE_PATH are the two other places Node looks for packages.
            env: { PATH: process.env.PATH, HOME: workspace, NODE_ENV: 'production' },
            stdio: ['ignore', 'pipe', 'pipe'],
        });
        const collect = (data) => {
            output = (output + data).slice(-4000);
        };
        child.stdout.on('data', collect);
        child.stderr.on('data', collect);

        const exited = () => child.exitCode !== null || child.signalCode !== null;
        const request = (route, init = {}) =>
            fetch(`http://127.0.0.1:${config.port}${route}`, { ...init, signal: AbortSignal.timeout(config.timeout * 1000) });
        const dead = () => new Failure(`the bundle stopped (exit ${child.exitCode ?? child.signalCode}) without node_modules:\n${output}`);

        const deadline = Date.now() + config.timeout * 1000;
        let healthy = false;
        while (!healthy) {
            if (exited()) throw dead();
            if (Date.now() > deadline) {
                throw new Failure(`no healthy answer from ${config.health} on port ${config.port} within ${config.timeout} s:\n${output}`);
            }
            try {
                healthy = (await request(config.health)).ok;
            } catch {
                // Not listening yet: the deadline above ends the wait.
            }
            if (!healthy) await delay(200);
        }

        for (const fixture of config.render) {
            const page = await readFile(fixture, 'utf8');
            JSON.parse(page);
            let response;
            try {
                response = await request('/render', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: page });
            } catch (error) {
                await delay(200);
                if (exited()) throw dead();
                throw new Failure(`--render ${fixture}: no answer (${error.message}):\n${output}`);
            }
            const text = await response.text();
            let body;
            try {
                body = JSON.parse(text).body;
            } catch {
                body = undefined;
            }
            if (!response.ok || typeof body !== 'string' || body === '') {
                throw new Failure(`--render ${fixture}: status ${response.status}, no rendered body:\n${text.slice(0, 500)}\n${output}`);
            }
        }
        // A server that answered and died right after is not healthy.
        await delay(200);
        if (exited()) throw dead();
        console.log(`SSR boots without node_modules: ${config.health} answered${config.render.length ? `, ${config.render.length} page(s) rendered` : ''}.`);
    } finally {
        if (child && child.exitCode === null && child.signalCode === null) child.kill('SIGKILL');
        await rm(workspace, { recursive: true, force: true });
    }
}

main(options(process.argv.slice(2))).catch((error) => {
    console.error(`SSR self-contained: ${error instanceof Failure ? error.message : error.stack}. FAILS`);
    process.exitCode = 1;
});
