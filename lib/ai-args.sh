# shellcheck shell=sh
# Options of the AI agents (FILI_AI_ARGS): each agent has its own (FILI_AI_ARGS_CLAUDE, FILI_AI_ARGS_CODEX,
# FILI_AI_ARGS_OPENCODE; ollama runs the Codex CLI and uses FILI_AI_ARGS_CODEX). FILI_AI_ARGS in ai.env holds the options
# of the active agent, the ones fili-ai and its daemon pass. Switching agent must never keep the options of another one:
# Codex exits on Claude Code's --dangerously-skip-permissions ("unexpected argument", code 2).
# POSIX sh, sourced by bootstrap.sh and fili-assistant.

# ai_args_var AGENT: the variable of the agent's own options (empty for none)
ai_args_var() {
    case "$1" in
    claude) echo FILI_AI_ARGS_CLAUDE ;;
    codex | ollama) echo FILI_AI_ARGS_CODEX ;;
    opencode) echo FILI_AI_ARGS_OPENCODE ;;
    esac
}

# ai_args_fit AGENT ARGS: true when every option of ARGS is one the agent's CLI knows (values of options are not checked).
# Used for the single FILI_AI_ARGS of older settings, whose agent is unknown: options of another agent are dropped.
ai_args_fit() {
    case "$1" in
    claude) _known=" --dangerously-skip-permissions --permission-mode --add-dir --allowedTools --allowed-tools --disallowedTools --disallowed-tools --model --fallback-model --settings --mcp-config --strict-mcp-config --append-system-prompt --verbose --debug " ;;
    codex | ollama) _known=" --dangerously-bypass-approvals-and-sandbox -s --sandbox -a --ask-for-approval --full-auto --add-dir -c --config -p --profile -m --model --search --enable --disable " ;;
    opencode) _known=" -m --model --agent --print-logs --log-level " ;;
    *) return 1 ;;
    esac
    for _a in $2; do
        case "$_a" in
        -*) case "$_known" in *" ${_a%%=*} "*) ;; *) return 1 ;; esac ;;
        esac
    done
    return 0
}

# ai_args_pick AGENT OWN LEGACY: the options to use for AGENT: its own ones if set, else LEGACY when the agent knows all
# its options, else nothing (fili-ai's defaults for the agent)
ai_args_pick() {
    if [ -n "$2" ]; then
        printf '%s' "$2"
    elif [ -n "$3" ] && ai_args_fit "$1" "$3"; then
        printf '%s' "$3"
    fi
}
