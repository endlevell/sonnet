use super::Command;
use crate::{Result, client::Client};
use serde_json::Value;
use std::{io, time::Duration};

const COMMANDS: &[&str] = &[
    "daemon",
    "run",
    "ipc",
    "theme",
    "island",
    "reload",
    "status",
    "subscribe",
    "picker",
    "completions",
    "--help",
    "--version",
];
const IPC_TARGETS: &[&str] = &[
    "list",
    "daemon",
    "island",
    "theme",
    "launcher",
    "wallpaper",
    "motion",
    "control",
    "power",
    "capture",
    "clipboard",
    "settings",
    "notification",
    "recorder",
    "picker",
    "lock",
    "lock-preview",
    "lock-preview-test",
];

/// Emits shell-native completion scripts and resolves candidates against the daemon registry.
pub struct Completions {
    shell: String,
}

impl Completions {
    pub fn new(shell: String) -> Self {
        Self { shell }
    }

    pub fn candidates(client: &mut Client, words: &[String]) -> String {
        let (json, words) = match words {
            [flag, rest @ ..] if flag == "--json" => (true, rest),
            _ => (false, words),
        };
        let Some((prefix, input)) = words.split_last() else {
            return String::new();
        };
        let input: Vec<&str> = input.iter().map(String::as_str).collect();
        let choices: Vec<String> = match input.as_slice() {
            [] => owned(COMMANDS.iter().copied().chain((!json).then_some("--json"))),
            ["theme"] => owned(["get", "reload"]),
            ["island"] => owned(sonnetd::core::IslandState::ALL.map(|state| state.as_str())),
            ["completions"] => owned(["bash", "zsh", "fish"]),
            ["picker"] => owned(["--allow-token"]),
            ["ipc"] | ["ipc", _] => {
                // A tab press should never wait for a busy daemon.
                let targets = client
                    .call_timeout("daemon", "list", vec![], Duration::from_millis(150))
                    .ok()
                    .and_then(|reply| reply.as_array().cloned())
                    .unwrap_or_default();
                if let ["ipc", target] = input.as_slice() {
                    let functions = targets
                        .iter()
                        .find(|entry| entry["target"].as_str() == Some(*target))
                        .and_then(|entry| entry["functions"].as_array());
                    owned(functions.into_iter().flatten().filter_map(Value::as_str))
                } else {
                    owned(
                        IPC_TARGETS
                            .iter()
                            .copied()
                            .chain(targets.iter().filter_map(|entry| entry["target"].as_str())),
                    )
                }
            }
            _ => Vec::new(),
        };
        let mut matches: Vec<_> = choices
            .into_iter()
            .filter(|name| name.starts_with(prefix) && !name.chars().any(char::is_whitespace))
            .collect();
        matches.sort_unstable();
        matches.dedup();
        matches.join("\n")
    }
}

fn owned<'a>(strings: impl IntoIterator<Item = &'a str>) -> Vec<String> {
    strings.into_iter().map(str::to_owned).collect()
}

impl Command for Completions {
    fn run(&self, _: &mut Client) -> Result<Value> {
        let script = match self.shell.as_str() {
            "bash" => {
                r#"_sonnet() {
    local cmd=1
    [[ ${COMP_WORDS[1]} == --json ]] && cmd=2
    if (( COMP_CWORD == cmd + 1 )) && [[ ${COMP_WORDS[cmd]} == run ]]; then
        mapfile -t COMPREPLY < <(compgen -f -- "${COMP_WORDS[COMP_CWORD]}")
        compopt -o filenames
    else
        mapfile -t COMPREPLY < <(sonnet __complete "${COMP_WORDS[@]:1:COMP_CWORD}")
    fi
}
complete -F _sonnet sonnet
"#
            }
            "zsh" => {
                r#"#compdef sonnet
_sonnet() {
    local cmd=2
    [[ $words[2] == --json ]] && cmd=3
    if (( CURRENT == cmd + 1 )) && [[ $words[cmd] == run ]]; then
        _files
        return
    fi
    local -a candidates
    candidates=("${(@f)$(sonnet __complete "${words[@]:1:$((CURRENT - 2))}" "$PREFIX")}")
    (( ${#candidates} )) && compadd -- "${candidates[@]}"
}
compdef _sonnet sonnet
"#
            }
            "fish" => {
                r#"function __sonnet_script_path
    set -l words (commandline -opc)
    set -e words[1]
    if test "$words[1]" = --json
        set -e words[1]
    end
    test (count $words) -eq 1; and test "$words[1]" = run
end

function __sonnet_candidates
    set -l words (commandline -opc)
    set -e words[1]
    sonnet __complete $words "$(commandline -ct)"
end

complete -c sonnet -n 'not __sonnet_script_path' -f -a '(__sonnet_candidates)'
"#
            }
            _ => {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "supported completion shells: bash, zsh, fish",
                )
                .into());
            }
        };
        Ok(Value::String(script.into()))
    }
}
