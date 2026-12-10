mod app;
mod client;
mod commands;
mod output;
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn main() -> std::process::ExitCode {
    match app::App::parse(std::env::args_os().skip(1)).and_then(app::App::run) {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("sonnet: {e}");
            let code = if e
                .downcast_ref::<std::io::Error>()
                .is_some_and(|e| e.kind() == std::io::ErrorKind::InvalidInput)
            {
                2
            } else {
                1
            };
            std::process::ExitCode::from(code)
        }
    }
}
