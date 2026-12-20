#!/bin/sh
# fili-assistant CLI (status, set) in an isolated home: ai.env and the personal layer, credentials never opened
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FA="$ROOT/dotfiles/home/.local/bin/fili-assistant"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" FILI_ASSISTANT_ROOT="$T/repo"
unset WAYLAND_DISPLAY
mkdir -p "$HOME/.config/filigrane" "$T/repo/users/me" "$HOME/.claude"
printf '# Generated\nFILI_AI=claude\nFILI_AI_MODEL=\x27\x27\nFILI_AGENT_MODEL=sonnet\nFILI_AI_ARGS=--dangerously-skip-permissions\\ --add-dir\\ ~\nFILIGRANE_DIR=%s\n' "$T/repo" > "$XDG_CONFIG_HOME/filigrane/ai.env"
printf 'me\n' > "$T/repo/.user-layer"
printf 'FILI_AI="claude"\nOTHER=1\n' > "$T/repo/users/me/config.env"
printf '{"secret":"never printed"}' > "$HOME/.claude/.credentials.json"
fail=0
check() { if eval "$2"; then echo "ok - fili-assistant: $1"; else echo "not ok - fili-assistant: $1"; fail=1; fi; }

check "status gives the agent, the quick model and the five agents" '"$FA" status | jq -e ".v == 1 and .agent == \"claude\" and .agent_model == \"sonnet\" and (.agents | map(.id) == [\"claude\",\"codex\",\"ollama\",\"opencode\",\"none\"])" > /dev/null'
check "signed in only means that the login file exists, its content is never output" '"$FA" status | jq -e ".agents[0].signed_in == true" > /dev/null && ! "$FA" status | grep -q "never printed"'
check "an agent without a login file is not signed in" '"$FA" status | jq -e "(.agents | map(select(.id == \"opencode\"))[0].signed_in) == false" > /dev/null'
"$FA" set agent codex
check "set agent writes ai.env and keeps the other lines" '[ "$("$FA" status | jq -r .agent)" = codex ] && grep -q "^FILI_AGENT_MODEL=sonnet" "$XDG_CONFIG_HOME/filigrane/ai.env" && [ "$(grep -c "^FILI_AI=" "$XDG_CONFIG_HOME/filigrane/ai.env")" = 1 ]'
# Regression: Codex exited on Claude Code'"'"'s --dangerously-skip-permissions kept in FILI_AI_ARGS ("unexpected argument", code 2)
check "set agent drops the options of the previous agent and keeps them for its return" '[ -z "$("$FA" status | jq -r .args)" ] && (. "$XDG_CONFIG_HOME/filigrane/ai.env" && [ -z "$FILI_AI_ARGS" ] && [ "$FILI_AI_ARGS_CLAUDE" = "--dangerously-skip-permissions --add-dir ~" ])'
printf "FILI_AI_ARGS_CODEX='--dangerously-bypass-approvals-and-sandbox'\n" >> "$XDG_CONFIG_HOME/filigrane/ai.env"
"$FA" set agent claude; c1="$("$FA" status | jq -r .args)"; "$FA" set agent ollama; c2="$("$FA" status | jq -r .args)"
"$FA" set agent opencode; c3="$("$FA" status | jq -r .args)"; "$FA" set agent codex
check "each agent gets its own options: claude and codex their own, opencode the defaults" '[ "$c1" = "--dangerously-skip-permissions --add-dir ~" ] && [ "$c2" = --dangerously-bypass-approvals-and-sandbox ] && [ -z "$c3" ] && [ "$("$FA" status | jq -r .args)" = --dangerously-bypass-approvals-and-sandbox ]'
check "older settings: a single FILI_AI_ARGS is kept only for an agent that knows all its options" '. "$ROOT/lib/ai-args.sh" && [ -z "$(ai_args_pick codex "" "--dangerously-skip-permissions --add-dir ~")" ] && [ "$(ai_args_pick codex "" "--add-dir ~")" = "--add-dir ~" ] && [ -z "$(ai_args_pick opencode "" "--add-dir ~")" ] && [ "$(ai_args_pick codex "-s read-only" "--add-dir ~")" = "-s read-only" ]'
check "set agent also changes the personal layer when it sets the variable" 'grep -qx "FILI_AI=\"codex\"" "$T/repo/users/me/config.env" && grep -qx "OTHER=1" "$T/repo/users/me/config.env"'
"$FA" set model gpt-oss:20b
check "set model writes FILI_AI_MODEL, and the layer is untouched when it does not set it" '[ "$("$FA" status | jq -r .model)" = "gpt-oss:20b" ] && ! grep -q FILI_AI_MODEL "$T/repo/users/me/config.env"'
"$FA" set agent-model ""
check "an empty value gives back the default of the agent" '[ -z "$("$FA" status | jq -r .agent_model)" ]'
check "set refuses an unknown agent, a bad key and a value with a shell character" '! "$FA" set agent nope 2> /dev/null && ! "$FA" set colour red 2> /dev/null && ! "$FA" set model "x; rm -rf /" 2> /dev/null && ! "$FA" set model "\$(id)" 2> /dev/null'
# Several agents at once: each one has its options, set one by one; the default is only the one started without a name
check "status gives the options of each agent, the default included" '"$FA" status | jq -e "(.agents | map({(.id): .args}) | add) as \$a | \$a.claude == \"--dangerously-skip-permissions --add-dir ~\" and \$a.codex == \"--dangerously-bypass-approvals-and-sandbox\" and \$a.ollama == \$a.codex and \$a.opencode == \"\"" > /dev/null'
"$FA" set args claude "--permission-mode plan --add-dir ~/x"
check "set args changes only that agent, and the layer keeps it for bootstrap" '(. "$XDG_CONFIG_HOME/filigrane/ai.env" && [ "$FILI_AI_ARGS_CLAUDE" = "--permission-mode plan --add-dir ~/x" ] && [ "$FILI_AI_ARGS" = --dangerously-bypass-approvals-and-sandbox ]) && grep -qx "FILI_AI_ARGS_CLAUDE=\"--permission-mode plan --add-dir ~/x\"" "$T/repo/users/me/config.env"'
"$FA" set args ollama "-s read-only"
check "set args of the default agent (codex, shared with ollama) also changes FILI_AI_ARGS" '(. "$XDG_CONFIG_HOME/filigrane/ai.env" && [ "$FILI_AI_ARGS_CODEX" = "-s read-only" ] && [ "$FILI_AI_ARGS" = "-s read-only" ])'
"$FA" set args claude "--model opus"
check "set args again replaces the layer line" '[ "$(grep -c "^FILI_AI_ARGS_CLAUDE=" "$T/repo/users/me/config.env")" = 1 ] && grep -qx "FILI_AI_ARGS_CLAUDE=\"--model opus\"" "$T/repo/users/me/config.env"'
check "set args refuses an unknown agent and shell characters (fili-ai reads them as shell words)" '! "$FA" set args none "-x" 2> /dev/null && ! "$FA" set args claude "\$(id)" 2> /dev/null && ! "$FA" set args codex "a; b" 2> /dev/null && ! "$FA" set args codex "\"q\"" 2> /dev/null'
check "ai.env still sources cleanly" '(. "$XDG_CONFIG_HOME/filigrane/ai.env" && [ "$FILI_AI" = codex ] && [ "$FILI_AI_MODEL" = "gpt-oss:20b" ])'
exit $fail
