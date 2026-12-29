# Scenarios for the checks of the built assets: ssr-selfcontained.mjs (SC), bundle-budget.mjs (BB) and names-stable.mjs (NS).
# Sourced by ../proof.sh with its helpers in scope (check, KIT, ROOT, SHELL_BIN). They need node only. The manifest is the output of
# Vite 8.3.8 for an Inertia app with two pages, a shared component and a lazy dialog (fixtures/real/); the SSR bundles are small
# servers on plain node, one of them importing a package that only the project's node_modules has.

BL="$ROOT/bl"
mkdir -p "$BL"
BL=$(cd "$BL" && pwd -P)

# ---------------------------------------------------------------- ssr-selfcontained.mjs
SC="$BL/ssr"
mkdir -p "$SC/node_modules/proof-dep" "$SC/good" "$SC/external" "$SC/lazy" "$SC/absolute" "$SC/quits"
printf '{"type":"module"}\n' > "$SC/package.json"
printf '{"name":"proof-dep","type":"module","exports":"./index.js"}\n' > "$SC/node_modules/proof-dep/package.json"
echo 'export default 1;' > "$SC/node_modules/proof-dep/index.js"
SC_PORT=$((20000 + $$ % 20000))
cat > "$SC/good/ssr.js" <<EOF
import { createServer } from 'node:http';
createServer((request, response) => {
    let body = '';
    request.on('data', (data) => (body += data));
    request.on('end', async () => {
        if (request.url === '/health') return response.end('{"status":"OK"}');
        const page = JSON.parse(body);
        if (page.component === 'broken') {
            response.statusCode = 500;
            return response.end('{"error":"cannot render"}');
        }
        response.end(JSON.stringify({ head: [], body: '<div>' + page.component + '</div>' }));
    });
}).listen($SC_PORT);
EOF
{ echo "import dependency from 'proof-dep';"; cat "$SC/good/ssr.js"; } > "$SC/external/ssr.js"
sed "s/const page = JSON.parse(body);/const page = JSON.parse(body); if (page.component === 'lazy') await import('proof-dep').catch((error) => { response.statusCode = 500; response.end(error.code); });/" "$SC/good/ssr.js" > "$SC/lazy/ssr.js"
{ echo "// $SC/node_modules/proof-dep/index.js"; cat "$SC/good/ssr.js"; } > "$SC/absolute/ssr.js"
echo 'process.exit(0);' > "$SC/quits/ssr.js"
echo '{"component":"home"}' > "$SC/home.json"
echo '{"component":"broken"}' > "$SC/broken.json"
echo '{"component":"lazy"}' > "$SC/lazy.json"
sc() { (cd "$SC" && node "$KIT/tools/ssr-selfcontained.mjs" --port "$SC_PORT" --copy package.json "$@"); }

check SC01 "ssr: a self-contained bundle boots, answers /health and renders the page" 0 'answered, 1 page\(s\) rendered' sc --dir good --render home.json
check SC02 "ssr: a bundle that imports a package of node_modules dies without it" fail "stopped \(exit 1\) without node_modules" sc --dir external
check SC03 "ssr: the output of the dead bundle is shown" fail "Cannot find package 'proof-dep'" sc --dir external
check SC04 "ssr: a package that only a page imports lazily is found by --render" fail 'status 500, no rendered body' sc --dir lazy --render lazy.json
check SC05 "ssr: a page that fails to render fails the check" fail 'status 500' sc --dir good --render broken.json
check SC06 "ssr: a path into the project's node_modules inside the bundle fails" fail 'a path the host does not have' sc --dir absolute
check SC07 "ssr: a bundle that exits at once is not healthy" fail 'stopped \(exit 0\)' sc --dir quits
check SC08 "ssr: a missing bundle fails" fail 'nowhere/ssr\.js is missing' sc --dir nowhere
check SC09 "ssr: a wrong port is no healthy answer within the time" fail 'no healthy answer' sc --dir good --port "$((SC_PORT + 1))" --timeout 3
check SC10 "ssr: a port that another process holds fails: its answer would be taken for the bundle's" fail 'already in use' "$SHELL_BIN" -c "cd '$SC' && node -e \"require('net').createServer().listen($SC_PORT, '127.0.0.1', async () => { const { spawnSync } = require('child_process'); const run = spawnSync(process.execPath, ['$KIT/tools/ssr-selfcontained.mjs', '--port', '$SC_PORT', '--dir', 'good'], { encoding: 'utf8' }); console.log(run.stdout + run.stderr); process.exit(run.status); })\""
check SC11 "ssr: an unknown option is a usage error" fail '^Usage: ' sc --port-number 1

# ---------------------------------------------------------------- bundle-budget.mjs
BB="$BL/budget"
mkdir -p "$BB/public/build/assets" "$BB/resources/js/pages"
cp "$KIT/tools/proof/fixtures/real/vite-8.3.8-manifest.json" "$BB/public/build/manifest.json"
node -e '
const fs = require("fs");
const manifest = JSON.parse(fs.readFileSync(process.argv[1] + "/public/build/manifest.json"));
for (const chunk of Object.values(manifest)) fs.writeFileSync(process.argv[1] + "/public/build/" + chunk.file, "const chunk = \"" + chunk.file + "\";\n".repeat(20));
' "$BB"
touch "$BB/resources/js/pages/home.jsx" "$BB/resources/js/pages/about.jsx" "$BB/resources/js/pages/home.test.jsx"
# bb <json merged over the example budgets file>
bb() {
    node -e '
const config = JSON.parse(require("fs").readFileSync(process.argv[1]));
config.shared = ["resources/js/app.jsx"];
config.pages.match = "\\.jsx$";
Object.assign(config, JSON.parse(process.argv[2]));
require("fs").writeFileSync(process.argv[3], JSON.stringify(config));
' "$KIT/tools/bundle-budgets.json" "$1" "$BB/budgets.json"
    (cd "$BB" && node "$KIT/tools/bundle-budget.mjs" budgets.json)
}
BB_HOME='"resources/js/pages/home.jsx"'
BB_ABOUT='"resources/js/pages/about.jsx"'
BB_BOTH="\"budgets\":{$BB_HOME:5000,$BB_ABOUT:5000}"

check BB01 "budget: every page within its budget passes; a test file is no page" 0 '2 page\(s\), 2 within budget, 0 exempt' bb "{$BB_BOTH}"
check BB02 "budget: an exempt page with a reason passes" 0 '1 within budget, 1 exempt' bb "{\"budgets\":{$BB_HOME:5000},\"exempt\":{$BB_ABOUT:\"admin only\"}}"
check BB03 "budget: a page over its budget fails" fail 'home\.jsx loads [0-9]+ bytes gzip, over its budget of 10' bb "{\"budgets\":{$BB_HOME:10,$BB_ABOUT:5000}}"
check BB04 "budget: a page without budget or exemption fails" fail 'about\.jsx has no budget and no exemption' bb "{\"budgets\":{$BB_HOME:5000}}"
check BB05 "budget: an exemption without a reason fails" fail 'has no reason' bb "{\"budgets\":{$BB_HOME:5000},\"exempt\":{$BB_ABOUT:\" \"}}"
check BB06 "budget: a budget for a page that is gone fails" fail 'budgets names resources/js/pages/gone\.jsx' bb "{\"budgets\":{$BB_HOME:5000,$BB_ABOUT:5000,\"resources/js/pages/gone.jsx\":1}}"
check BB07 "budget: the shared entries and static imports count, each file once (three files for a page)" 0 '^yes$' "$SHELL_BIN" -c "cd '$BB' && node -e '
const fs = require(\"fs\"), zlib = require(\"zlib\");
const size = (name) => zlib.gzipSync(fs.readFileSync(\"public/build/assets/\" + name)).length;
const [app, card, home] = [\"app-BHMzZHJK.js\", \"card-CdvTrXqZ.js\", \"home-yN28WgHx.js\"].map(size);
fs.writeFileSync(\"exact.json\", JSON.stringify({ build: \"public/build\", pages: { folder: \"resources/js/pages\", match: \"home\\\\.jsx$\" }, shared: [\"resources/js/app.jsx\"], budgets: { \"resources/js/pages/home.jsx\": app + card + home } }));
' && node '$KIT/tools/bundle-budget.mjs' exact.json > /dev/null && echo yes"
check BB08 "budget: a deferred entry that stays lazy passes" 0 'within budget' bb "{$BB_BOTH,\"deferred\":[\"resources/js/components/dialog.jsx\"]}"
check BB09 "budget: a deferred entry that a page loads at first fails" fail 'is deferred and .*home\.jsx loads it' bb "{$BB_BOTH,\"deferred\":[\"_card-CdvTrXqZ.js\"]}"
check BB10 "budget: a deferred entry the manifest does not have fails" fail 'deferred names resources/js/gone\.jsx' bb "{$BB_BOTH,\"deferred\":[\"resources/js/gone.jsx\"]}"
check BB11 "budget: a forbidden chunk in a page's first load fails" fail 'home\.jsx loads _card-CdvTrXqZ\.js at first \(search only\)' bb "{$BB_BOTH,\"forbidden\":[{\"chunk\":\"card\",\"entries\":\"pages/home\",\"reason\":\"search only\"}]}"
check BB12 "budget: a forbidden chunk that matches nothing fails: it was renamed" fail 'matches nothing in the manifest: renamed' bb "{$BB_BOTH,\"forbidden\":[{\"chunk\":\"moment\",\"entries\":\"pages/\"}]}"
check BB13 "budget: a forbidden rule whose entries match nothing fails" fail 'forbidden entries nowhere/ matches nothing' bb "{$BB_BOTH,\"forbidden\":[{\"chunk\":\"card\",\"entries\":\"nowhere/\"}]}"
check BB14 "budget: a key the script does not read fails: a typo is no switch" fail 'keys this script does not read: budget' bb "{$BB_BOTH,\"budget\":{}}"
check BB15 "budget: no page found fails" fail 'no page in resources/js/pages matches' bb "{\"pages\":{\"folder\":\"resources/js/pages\",\"match\":\"vue$\"},\"budgets\":{}}"
touch "$BB/resources/js/pages/inline.jsx"
check BB16 "budget: a page on disk that is no chunk of the manifest fails" fail 'inline\.jsx is no chunk of the manifest' bb "{$BB_BOTH}"
command rm "$BB/resources/js/pages/inline.jsx"
command rm "$BB/public/build/assets/card-CdvTrXqZ.js"
check BB17 "budget: a chunk the manifest names that is not on disk fails" fail 'cannot read public/build/assets/card' bb "{$BB_BOTH}"
check BB18 "budget: without a manifest it fails" fail 'no manifest in elsewhere' bb "{$BB_BOTH,\"build\":\"elsewhere\"}"
check BB19 "budget: the example budgets file of the kit is one the script reads: it gets as far as its app entry" fail 'the manifest has no chunk "resources/js/app\.tsx"' "$SHELL_BIN" -c "cd '$BB' && node '$KIT/tools/bundle-budget.mjs' '$KIT/tools/bundle-budgets.json'"

# ---------------------------------------------------------------- names-stable.mjs
NS="$BL/names"
git init -q -b main "$NS"
(cd "$NS" && git commit -q --allow-empty -m base) > /dev/null 2>&1
NS_SHA=$(git -C "$NS" rev-parse HEAD)
mkdir -p "$NS/clean" "$NS/content" "$NS/name" "$NS/release" "$NS/nothing"
echo 'export default 1;' > "$NS/clean/app-1a2b.js"
echo "const release = '$NS_SHA';" > "$NS/content/app-1a2b.js"
echo 'export default 1;' > "$NS/name/app-${NS_SHA:0:8}.js"
echo "const release = '2026.4.1';" > "$NS/release/app-1a2b.js"
echo 'text' > "$NS/nothing/readme.txt"
ns() { (cd "$NS" && env -u GITHUB_SHA -u BITBUCKET_COMMIT -u CI_COMMIT_SHA node "$KIT/tools/names-stable.mjs" "$@"); }

check NS01 "names: chunks without the commit pass" 0 '1 chunk\(s\), none holds' ns --dir clean
check NS02 "names: the commit of HEAD in a chunk fails" fail 'app-1a2b\.js: the commit [0-9a-f]{12} is in the content' ns --dir content
check NS03 "names: the abbreviated commit in a file name fails" fail 'is in the file name' ns --dir name
check NS04 "names: a --value in a chunk fails" fail 'the value "2026\.4\.1" is in the content' ns --dir release --value 2026.4.1
check NS05 "names: the value of --env fails" fail 'the value of PROOF_RELEASE is in the content' "$SHELL_BIN" -c "cd '$NS' && PROOF_RELEASE=2026.4.1 node '$KIT/tools/names-stable.mjs' --dir release --env PROOF_RELEASE"
check NS06 "names: a --env variable that is not set fails" fail 'PROOF_MISSING: the variable is not set' ns --dir clean --env PROOF_MISSING
check NS07 "names: a value too short to tell from chance fails" fail 'shorter than 5' ns --dir clean --value 1.0
check NS08 "names: an allowed file is not read" 0 'none holds' "$SHELL_BIN" -c "cp '$NS/clean/app-1a2b.js' '$NS/content/other.js' && cd '$NS' && node '$KIT/tools/names-stable.mjs' --dir content --allow '^app-'"
check NS09 "names: a folder without chunks fails" fail 'holds no \.js or \.css file' ns --dir nothing
check NS10 "names: a missing folder fails" fail 'cannot read gone: build first' ns --dir gone
check NS11 "names: with nothing to look for it fails" fail 'no commit and no value to look for' "$SHELL_BIN" -c "cd '$BL' && env -u GITHUB_SHA -u BITBUCKET_COMMIT -u CI_COMMIT_SHA GIT_CEILING_DIRECTORIES='$ROOT' node '$KIT/tools/names-stable.mjs' --dir '$NS/clean'"
