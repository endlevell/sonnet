use crate::{Result, client::Client, commands::*, output::Printer};
use serde_json::Value;
use std::{env, io, path::PathBuf};
const USAGE: &str = "Sonnet\n\nUsage: sonnet [--json] <command>\n  picker [--allow-token]        Run the XDPH screen-sharing picker\n  daemon                        Run the daemon in the foreground\n  status                        Show daemon and QML connections\n  subscribe [event ...]         Stream a snapshot and changes (default: all events)\n  ipc <target> <fn> [args]       Call a target (JSON values or strings)\n  ipc lock | lock-preview | lock-preview-test\n                                Lock or open a safe preview\n  ipc list                      List built-in and Lua targets\n  theme get|reload              Read or reload pywal colors\n  island hidden|collapsed|launcher|wallpaper|screenshot|clipboard|desktop|tray|overview|control-center|power-menu\n  run <script> [args]           Execute local source inside the daemon\n  reload                        Reload XDG_CONFIG_HOME/sonnet/init.lua\n  completions bash|zsh|fish      Print shell completions\n\n--json must precede the command; script arguments are passed literally.\nExit codes: 0 success, 1 runtime failure, 2 invalid command line.\n";
/// Parses once and composes a command, client, and output policy.
pub struct App {
    action: Action,
    printer: Printer,
}
enum Action {
    Command(Box<dyn Command>),
    Local(Value),
    Subscribe(Subscribe),
    Picker(Picker),
    Complete(Vec<String>),
}

impl App {
    pub fn parse(args: impl Iterator<Item = std::ffi::OsString>) -> Result<Self> {
        let mut args: Vec<String> = args
            .map(|arg| {
                arg.into_string().map_err(|_| {
                    io::Error::new(
                        io::ErrorKind::InvalidInput,
                        "command arguments must be UTF-8",
                    )
                })
            })
            .collect::<std::result::Result<_, _>>()?;
        let json = args.first().is_some_and(|s| s == "--json");
        if json {
            args.remove(0);
        }
        let invalid = || {
            io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("invalid command or arguments; run `sonnet --help`\n{USAGE}"),
            )
        };
        let action = match args.first().map(String::as_str) {
            None | Some("--help" | "-h") if args.len() <= 1 => {
                Action::Local(Value::String(USAGE.into()))
            }
            Some("--version" | "-V") if args.len() == 1 => {
                Action::Local(Value::String(env!("CARGO_PKG_VERSION").into()))
            }
            Some("picker")
                if args.len() == 1
                    || args
                        .get(1)
                        .is_some_and(|flag| flag == "--allow-token" && args.len() == 2) =>
            {
                Action::Picker(Picker::new(args.len() == 2))
            }
            Some("daemon") if args.len() == 1 => Action::Command(Box::new(Daemon)),
            Some("status") if args.len() == 1 => Action::Command(Box::new(Status)),
            Some("reload") if args.len() == 1 => Action::Command(Box::new(Reload)),
            Some("ipc") if args.len() == 2 && args[1] == "list" => {
                Action::Command(Box::new(IpcList))
            }
            Some("ipc")
                if args.len() == 2
                    && matches!(
                        args[1].as_str(),
                        "lock" | "lock-preview" | "lock-preview-test"
                    ) =>
            {
                let method = match args[1].as_str() {
                    "lock" => "start",
                    "lock-preview" => "preview",
                    _ => "preview-test",
                };
                Action::Command(Box::new(Ipc::new("lock".into(), method.into(), vec![])))
            }
            Some("ipc") if args.len() >= 3 => Action::Command(Box::new(Ipc::new(
                args[1].clone(),
                args[2].clone(),
                args[3..]
                    .iter()
                    .map(|s| serde_json::from_str(s).unwrap_or_else(|_| Value::String(s.clone())))
                    .collect(),
            ))),
            Some("theme") if args.len() == 2 && matches!(args[1].as_str(), "get" | "reload") => {
                Action::Command(Box::new(Theme::new(args[1] == "reload")))
            }
            Some("island") if args.len() == 2 => Action::Command(Box::new(Island::new(
                args[1]
                    .parse::<sonnetd::core::IslandState>()
                    .map_err(|error| {
                        io::Error::new(io::ErrorKind::InvalidInput, error.to_string())
                    })?,
            ))),
            Some("__complete") => Action::Complete(args.split_off(1)),
            Some("subscribe") => Action::Subscribe(Subscribe::new(args.split_off(1))?),
            Some("run") if args.len() >= 2 => {
                Action::Command(Box::new(Run::new(args[1].clone(), args[2..].to_vec())))
            }
            Some("completions") if args.len() == 2 => {
                Action::Command(Box::new(Completions::new(args[1].clone())))
            }
            _ => return Err(invalid().into()),
        };
        Ok(Self {
            action,
            printer: Printer::new(json),
        })
    }

    pub fn run(self) -> Result<()> {
        let socket = env::var_os("XDG_RUNTIME_DIR")
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .map(|p| p.join("sonnet.sock"));
        let mut client = Client::new(socket);
        match self.action {
            Action::Command(command) => self.printer.print(&command.run(&mut client)?),
            Action::Local(value) => self.printer.print(&value),
            Action::Subscribe(command) => command.run(&mut client, &self.printer),
            Action::Picker(command) => command.run(&mut client),
            Action::Complete(words) => Printer::new(false)
                .print(&Value::String(Completions::candidates(&mut client, &words))),
        }
    }
}
