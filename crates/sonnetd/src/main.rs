use sonnetd::{Daemon, config::Paths};
#[tokio::main(flavor = "current_thread")]
async fn main() -> std::process::ExitCode {
    let result = tokio::task::LocalSet::new()
        .run_until(async { Daemon::new(Paths::new()?)?.run().await })
        .await;
    match result {
        Ok(()) => std::process::ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("sonnetd: {e}");
            std::process::ExitCode::FAILURE
        }
    }
}
