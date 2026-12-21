#!/bin/bash
# The Filigrane API without an assistant (docs/api.md): fili-api catalogs, fili-event, and the incident handlers of
# fili-incident, in isolated state, runtime and config folders.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$ROOT/dotfiles/home/.local/bin"
REAL_HOME="$HOME"   # the tests below change HOME; cargo needs the real one (its registry, its toolchain)
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/cfg" XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" XDG_RUNTIME_DIR="$T/run" HOME="$T/home" FILI_SHELL_DIRS="$T/shell"
export PATH="$BIN:$PATH"
mkdir -p "$T/shell/ctl" "$T/shell/incident" "$XDG_CONFIG_HOME" "$XDG_RUNTIME_DIR/fili/context" "$XDG_STATE_HOME/filigrane/incidents" "$HOME"
fail=0
check() { if eval "$2"; then echo "ok - api: $1"; else echo "not ok - api: $1"; fail=1; fi; }

cat > "$T/shell/ctl/demo.json" <<'J'
{ "v": 1, "app_id": "demo", "name": "Demo", "program": "demo", "ctl": "demo ctl --pid %pid",
  "commands": [ { "verb": "action", "args": "NAME", "summary": "Run a command", "reads": false }, { "verb": "state", "summary": "State", "reads": true } ],
  "actions": [ { "name": "go", "label": "Go There", "keys": "Ctrl+G", "args": "NAME" }, { "name": "quiet" } ] }
J
check "list shows a catalog" 'fili-api list | grep -q "^demo .*Demo .*2 "'
check "show finds it by name, any case" 'fili-api show DEMO | grep -q "state   \[read\]"'
check "show lists the actions with label and shortcut" 'fili-api show demo | grep -q "go NAME  Go There  (Ctrl+G)" && fili-api show demo | grep -q "^  quiet$"'
check "check refuses malformed actions" 'echo "{\"v\":1,\"app_id\":\"x\",\"name\":\"X\",\"ctl\":\"x\",\"commands\":[],\"actions\":[\"a\"]}" > "$T/act.json"; ! fili-api check "$T/act.json" > /dev/null'
check "show refuses an unknown application" '! fili-api show nothing 2> /dev/null'
check "check accepts a valid catalog" 'fili-api check "$T/shell/ctl/demo.json" > /dev/null'
LINT="$BIN/fili-api-lint"
# One fixture per rule of the format: a catalog that breaks only that rule must fail with its message
bad() { # bad "what" 'jq filter that breaks the demo catalog' "message that must appear"
    mkdir -p "$T/f"; jq "$2" "$T/shell/ctl/demo.json" > "$T/f/demo.json"
    check "the format refuses $1" 'out="$(python3 -I "$LINT" "$T/f/demo.json")"; [ $? -ne 0 ] && echo "$out" | grep -q "$3"'
}
bad "an unknown key" '.extra = 1' "unknown key extra"
bad "a newer version" '.v = 2' "this tool understands 1"
bad "a ctl without %pid" '.ctl = "demo ctl"' 'ctl must be exactly'
bad "a command without summary" 'del(.commands[0].summary)' "missing summary"
bad "a summary with a final full stop" '.commands[0].summary = "Run a command."' "full stop"
bad "a summary without a capital" '.commands[0].summary = "run a command"' "capital letter"
bad "empty args" '.commands[0].args = ""' "args: 1-120"
bad "a verb twice" '.commands += [.commands[0]]' "listed twice"
bad "reads that is not a boolean" '.commands[0].reads = "no"' "reads must be"
bad "an action twice" '.actions += [.actions[0]]' "action go is listed twice"
bad "an action argument that is not capitals" '.actions[0].args = "name"' "placeholders in capitals"
bad "a required argument after an optional one" '.actions[0].args = "[A] B"' "after an optional one"
bad "actions without the verb action" '.commands |= map(select(.verb != "action"))' "needs the verb"
bad "a malformed pattern" '.action_patterns = [{"pattern":"open","summary":"Open"}]' "name:<param>"
check "the format accepts args and patterns" 'jq ".actions[0].args = \"[NAME] [MODE]\" | .action_patterns = [{\"pattern\":\"open:<id>\",\"summary\":\"Open one\"}]" "$T/shell/ctl/demo.json" > "$T/f/demo.json"; python3 -I "$LINT" "$T/f/demo.json" > /dev/null'
# Views (Disposition, `Name:view`): a name, a label, commands of the catalog
VIEWS='.views = [{"name":"home","label":"Home","ctl":["action go ~","state"]}]'
check "the format accepts views" 'jq "$VIEWS" "$T/shell/ctl/demo.json" > "$T/f/demo.json"; python3 -I "$LINT" "$T/f/demo.json" > /dev/null'
bad "a view without label" "$VIEWS | del(.views[0].label)" "missing label"
bad "a view name with a capital" "$VIEWS | .views[0].name = \"Home\"" "views\[0\]: name"
bad "a view twice" "$VIEWS | .views += [.views[0]]" "view home is listed twice"
bad "a view command that is not a verb" "$VIEWS | .views[0].ctl = [\"open x\"]" "open is not a verb"
bad "a view action the catalog lacks" "$VIEWS | .views[0].ctl = [\"action fly\"]" "no action fly"
bad "a view without commands" "$VIEWS | .views[0].ctl = []" "a list of 1-4"
check "a view may run a family of actions" 'jq "$VIEWS | .action_patterns = [{\"pattern\":\"open:<id>\",\"summary\":\"Open one\"}] | .views[0].ctl = [\"action open:3\"]" "$T/shell/ctl/demo.json" > "$T/f/demo.json"; python3 -I "$LINT" "$T/f/demo.json" > /dev/null'
check "show lists the views" 'mkdir -p "$T/v/ctl"; jq "$VIEWS" "$T/shell/ctl/demo.json" > "$T/v/ctl/demo.json"; FILI_SHELL_DIRS="$T/v" fili-api show demo | grep -q "^  home  Home  (action go ~; state)"'
check "a previous copy of the validator is listed by its sha256" 'grep -Eq "^[0-9a-f]{64} " "$ROOT/tests/fili-shell/fili-api-lint.previous"'
check "a file is named after its app id" 'cp "$T/shell/ctl/demo.json" "$T/other.json"; python3 -I "$LINT" "$T/other.json" | grep -q "is named other.json"'
check "fili-api check is the same validator" 'jq ".extra = 1" "$T/shell/ctl/demo.json" > "$T/f/demo.json"; out="$(fili-api check "$T/f/demo.json")"; [ $? -ne 0 ] && echo "$out" | grep -q "unknown key extra"'

# Context and incident files: what the applications really write
ctx() { mkdir -p "$T/c"; printf '%s' "$1" > "$T/c/$2.json"; python3 -I "$LINT" context "$T/c/$2.json"; }
check "a context with its keys is accepted" 'ctx "{\"app\":\"Casier\",\"pid\":42,\"about\":\"What it means\",\"location\":\"/tmp\",\"selection\":[\"a\"],\"selection_count\":1,\"asked_block\":null}" 42 | grep -q "^ok"'
check "a context needs app, pid and about" 'out="$(ctx "{\"app\":\"X\"}" 43)"; echo "$out" | grep -q "missing pid" && echo "$out" | grep -q "missing about"'
check "a context file is named after its pid" 'ctx "{\"app\":\"X\",\"pid\":1,\"about\":\"a\"}" 44 | grep -q "is named 44.json, pid is 1"'
check "a context key is snake_case" 'ctx "{\"app\":\"X\",\"pid\":45,\"about\":\"a\",\"askedBlock\":1}" 45 | grep -q "snake_case"'
check "a selection is a list of strings" 'ctx "{\"app\":\"X\",\"pid\":46,\"about\":\"a\",\"selection\":\"a\"}" 46 | grep -q "selection: a list"'
INC='{"id":"demo-1-ab","app":"demo","repo":"o/r","version":"1.0","kind":"qml","signature":"0123456789abcdef","message":"boom","when":1795000000,"state":"new","system":"Void","log":["l"]}'
inc() { mkdir -p "$T/i"; printf '%s' "$1" > "$T/i/$2.json"; python3 -I "$LINT" incident "$T/i/$2.json"; }
check "an incident with its keys is accepted" 'inc "$INC" demo-1-ab | grep -q "^ok"'
check "an incident time is a number, not a string" 'inc "$(echo "$INC" | jq ".when = \"1795000000\"")" demo-1-ab | grep -q "whole number of seconds"'
check "an incident signature is 16 hex digits" 'inc "$(echo "$INC" | jq ".signature = \"xyz\"")" demo-1-ab | grep -q "16 hexadecimal"'
check "an incident state is one of four" 'inc "$(echo "$INC" | jq ".state = \"open\"")" demo-1-ab | grep -q "new, notified"'
check "an incident has no unknown key" 'inc "$(echo "$INC" | jq ".extra = 1")" demo-1-ab | grep -q "unknown key extra"'
check "a reported incident may carry issue and pr" 'inc "$(echo "$INC" | jq ".state = \"reported\" | .issue = \"u\" | .pr = \"p\"")" demo-1-ab | grep -q "^ok"'
ui() { mkdir -p "$T/u"; printf '%s' "$1" > "$T/u/ui.json"; python3 -I "$LINT" ai-ui "$T/u/ui.json"; }
check "the assistant state is accepted" 'ui "{\"v\":1,\"open\":true,\"focused\":false,\"attention\":\"waiting\",\"busy\":false}" | grep -q "^ok"'
check "the assistant state refuses a bad attention and a missing key" 'out="$(ui "{\"v\":1,\"open\":true,\"focused\":false,\"attention\":\"maybe\"}")"; echo "$out" | grep -q "missing busy" && ui "{\"v\":1,\"open\":true,\"focused\":false,\"attention\":\"maybe\",\"busy\":false}" | grep -q "attention:"'
mkdir -p "$XDG_STATE_HOME/filigrane/incidents"; echo "$INC" > "$XDG_STATE_HOME/filigrane/incidents/demo-1-ab.json"
check "doctor accepts the files of the applications" 'fili-api doctor | grep -q "^ok: .* follow the formats"'
echo "$INC" | jq '.when = "1"' > "$XDG_STATE_HOME/filigrane/incidents/demo-1-ab.json"
check "doctor reports a file that drifts" 'out="$(fili-api doctor)"; [ $? -ne 0 ] && echo "$out" | grep -q "demo-1-ab.json: when"'
rm -f "$XDG_STATE_HOME/filigrane/incidents/demo-1-ab.json"

# Contacts (docs/api.md, "Contacts"): providers and the rows of their command
CL="$BIN/fili-contacts-lint"
mkdir -p "$T/shell/contacts" "$T/k"
printf '#!/bin/sh\necho %s\n' "'[{\"v\":1,\"id\":\"a\",\"name\":\"Ada\",\"emails\":[\"ada@example.org\"],\"phones\":[],\"source\":\"demo\",\"seen\":1}]'" > "$T/k/demo-contacts"; chmod +x "$T/k/demo-contacts"
printf 'name = "Demo"\ncommand = "%s"\nicon = "mail"\n' "$T/k/demo-contacts" > "$T/shell/contacts/demo.toml"
check "a contacts provider is accepted" 'python3 -I "$CL" provider "$T/shell/contacts/demo.toml" | grep -q "^ok"'
check "a provider has no unknown key" 'printf "name = \"X\"\ncommand = \"x\"\ncmd = \"x\"\n" > "$T/k/x.toml"; python3 -I "$CL" provider "$T/k/x.toml" | grep -q "unknown key cmd"'
check "fili-api contacts lists a provider" 'fili-api contacts | grep -q "^demo .*Demo"'
check "fili-api contacts check --run checks its rows" 'fili-api contacts check --run | grep -q "^ok demo rows"'
row() { printf '%s' "[$1]" | python3 -I "$CL" rows -; }
R='{"v":1,"id":"a","name":"Ada","emails":[],"phones":["+33612345678"],"source":"demo"}'
check "a row with a phone only is accepted" 'row "$R" | grep -q "^ok"'
check "a row id is unique" 'row "$R,$R" | grep -q "listed twice"'
check "a row without name, e-mail or phone is no one" 'row "$(echo "$R" | jq -c ".name = \"\" | .phones = []")" | grep -q "no name, e-mail or phone"'
check "a row e-mail has an @" 'row "$(echo "$R" | jq -c ".emails = [\"nope\"]")" | grep -q "emails: a list"'
check "a row birthday is a date" 'row "$(echo "$R" | jq -c ".birthday = \"31/01\"")" | grep -q "birthday: YYYY-MM-DD"'
check "a row may carry an address, a birthday and a note" 'row "$(echo "$R" | jq -c ".address = \"1 rue X, Lyon\" | .birthday = \"--01-31\" | .note = \"a\\nb\"")" | grep -q "^ok"'
check "a row time is a number" 'row "$(echo "$R" | jq -c ".seen = \"1\"")" | grep -q "whole seconds"'
check "a row has no unknown key" 'row "$(echo "$R" | jq -c ".extra = 1")" | grep -q "unknown key extra"'
mkdir -p "$XDG_CONFIG_HOME/filigrane/contacts"; printf 'name = "Mine"\ncommand = "true"\n' > "$XDG_CONFIG_HOME/filigrane/contacts/demo.toml"
check "a provider of the user wins over the shipped one" 'fili-api contacts | grep -q "^demo .*Mine"'
rm -rf "$XDG_CONFIG_HOME/filigrane/contacts"

# The applications: each catalog it ships follows the format and its source, and its copy of the validator is this one
for pin in "$ROOT"/apps/*/upstream; do
    [ -f "$pin" ] || continue
    app="$(basename "$(dirname "$pin")")"
    src="$("$ROOT/scripts/upstream-dir" "$app" 2> /dev/null)" || continue
    [ -d "$src/shell/ctl" ] || continue
    # An application whose sources are in a workspace (fili-ai: crates/fili-ai-window) is checked from that crate
    root="$src"; [ -d "$src/src" ] || root="$(dirname "$(ls -d "$src"/crates/*/shell 2> /dev/null | head -1)")"
    check "$app: its catalog follows the format and its source" 'python3 -I "$src/scripts/fili-api-lint" --app "$root" > /dev/null'
    check "$app: its catalog follows the distribution's format" 'python3 -I "$LINT" "$src"/shell/ctl/*.json > /dev/null'
    # The same copy, or a previous one listed in fili-api-lint.previous (the pin catches up at its next release)
    check "$app: its fili-api-lint is the distribution one" 'cmp -s "$src/scripts/fili-api-lint" "$LINT" || grep -q "^$(sha256sum < "$src/scripts/fili-api-lint" | cut -d" " -f1) " "$ROOT/tests/fili-shell/fili-api-lint.previous"'
    for p in "$src"/shell/contacts/*.toml; do
        [ -f "$p" ] && check "$app: its contacts provider follows the format" 'python3 -I "$CL" provider "$p" > /dev/null'
    done
done
echo '{"app":"Demo","pid":'$$',"location":"/tmp"}' > "$XDG_RUNTIME_DIR/fili/context/$$.json"
echo '{"app":"Dead","pid":999999}' > "$XDG_RUNTIME_DIR/fili/context/999999.json"
check "apps lists the running ones only" 'fili-api apps | grep -q "Demo" && ! fili-api apps | grep -q Dead'

fili-event emit incident.new '{"id":"a"}'; fili-event emit theme.changed
check "events are listed in order" '[ "$(fili-event list | jq -r .name | tr "\n" " ")" = "incident.new theme.changed " ]'
check "list filters by name" '[ "$(fili-event list theme.changed | wc -l)" = 1 ]'
check "an event carries its data" '[ "$(fili-event list incident.new | jq -r .data.id)" = a ]'
check "a bad name or bad data is refused" '! fili-event emit "Bad Name" 2> /dev/null && ! fili-event emit x "{nope" 2> /dev/null'
for i in $(seq 105); do fili-event emit tick; done
check "only the last 100 events are kept" '[ "$(ls "$XDG_RUNTIME_DIR/fili/events" | wc -l)" -le 100 ]'
fili-event watch tick > "$T/watched" & wpid=$!
sleep 1.5; fili-event emit tick '{"n":1}'; sleep 2.5; kill $wpid 2> /dev/null; wait $wpid 2> /dev/null
check "watch prints a new event" 'grep -q "\"n\":1" "$T/watched"'

check "Lia's default brief points to fili-api" 'grep -q "fili-api show" "$("$ROOT/scripts/upstream-dir" fili-ai)/data/prompts/lia/_default.md"'

# fili-incident: no handler = no assistant; a handler adds its button and runs with the prompt as its last argument
# Built in a folder of its own: the caller may export CARGO_TARGET_DIR (run.sh does), and an old binary must not be the one tested
INC="$T/inc-target/release/fili-incident"
(cd "$ROOT/apps/fili-incident" && HOME="$REAL_HOME" CARGO_TARGET_DIR="$T/inc-target" cargo build --release -q --locked) || echo "# fili-incident did not build"
echo '{"id":"i1","app":"demo","repo":"o/r","kind":"manual","signature":"s","message":"boom","state":"new","log":[]}' > "$XDG_STATE_HOME/filigrane/incidents/i1.json"
check "without a handler, ask says no assistant is installed" '"$INC" ask i1 2>&1 | grep -q "no assistant installed" && [ -z "$("$INC" handlers)" ]'
printf '#!/bin/sh\nprintf "%%s" "$1" > "%s"\n' "$T/prompt" > "$T/h.sh"; chmod +x "$T/h.sh"
printf 'label = "Ask Demo"\ncommand = "%s"\n' "$T/h.sh" > "$T/shell/incident/demo.toml"
check "a shipped handler is found" '"$INC" handlers | grep -q "^demo.Ask Demo"'
"$INC" ask i1; sleep 0.5
check "ask runs it with the prompt as the last argument" 'grep -q "fili-incident show i1" "$T/prompt"'
mkdir -p "$XDG_CONFIG_HOME/filigrane/incident"; printf 'label = "Mine"\ncommand = "%s"\n' "$T/h.sh" > "$XDG_CONFIG_HOME/filigrane/incident/demo.toml"
check "a handler of the user wins over the shipped one of the same name" '"$INC" handlers | grep -q "^demo.Mine"'
# A handler made for some incidents (fili-doctor for the sound): only for them, before the general one, and given the id
printf '#!/bin/sh\nprintf "%%s" "$1" > "%s"\n' "$T/fixed" > "$T/fix.sh"; chmod +x "$T/fix.sh"
printf 'label = "Repair"\ncommand = "%s"\ntreats = "system/sound"\ninput = "id"\n' "$T/fix.sh" > "$T/shell/incident/doctor.toml"
echo '{"id":"s1","app":"sound","repo":"o/r","kind":"system","signature":"s","message":"No default output.","state":"new","log":[]}' > "$XDG_STATE_HOME/filigrane/incidents/s1.json"
"$INC" ask s1; sleep 0.5
check "a handler made for the sound treats a sound incident first, with its id" 'grep -qx "s1" "$T/fixed"'
rm -f "$T/fixed"; "$INC" ask i1; sleep 0.5
check "it does not treat the incident of an application" '[ ! -e "$T/fixed" ]'
check "ask ID HANDLER picks the general one" '"$INC" ask s1 demo && sleep 0.5 && grep -q "fili-incident show s1" "$T/prompt"'
exit $fail
