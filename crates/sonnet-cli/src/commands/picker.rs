use crate::{Result, client::Client};
use serde_json::json;
use std::{
    env,
    os::unix::process::CommandExt,
    process::{self, Command},
};

/// Runs as XDPH's picker child. Stdout belongs exclusively to the portal protocol.
pub struct Picker {
    remember: bool,
}

impl Picker {
    pub fn new(remember: bool) -> Self {
        Self { remember }
    }

    pub fn run(self, client: &mut Client) -> Result<()> {
        let windows = env::var_os("XDPH_WINDOW_SHARING_LIST").unwrap_or_default();
        let token = process::id().to_string();
        if let Some(windows) = windows.to_str() {
            match client.pick(
                &token,
                vec![json!(token), json!(windows), json!(self.remember)],
            ) {
                Ok(Some(line)) => {
                    println!("{line}");
                    return Ok(());
                }
                Ok(None) => return Ok(()),
                Err(error) => eprintln!("sonnet picker: {error}"),
            }
        }
        let mut fallback = Command::new("hyprland-share-picker");
        if self.remember {
            fallback.arg("--allow-token");
        }
        Err(fallback.exec().into())
    }
}
