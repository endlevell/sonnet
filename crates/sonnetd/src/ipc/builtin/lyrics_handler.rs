use crate::{
    Error, Result,
    ipc::{Handler, arity, handler::Reply},
    services::desktop_controls::run_with_timeout,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::time::Duration;

const LOOKUP_TIMEOUT: Duration = Duration::from_secs(6);
const RETRY_TIMEOUT: Duration = Duration::from_secs(5);

/// Reads embedded lyrics or looks up a track without blocking the shell's main IPC connection.
pub(crate) struct LyricsHandler;

#[derive(Deserialize)]
struct Track<'a> {
    title: &'a str,
    artist: &'a str,
    #[serde(default)]
    duration: u32,
    #[serde(default)]
    text: &'a str,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Lyrics {
    synced_lyrics: Option<String>,
    plain_lyrics: Option<String>,
    #[serde(default)]
    instrumental: bool,
}

#[derive(Serialize)]
struct Line<'a> {
    time: Option<f64>,
    text: &'a str,
}

impl Handler for LyricsHandler {
    fn call(&self, name: &str, _args: &[Value]) -> Result<Value> {
        Err(Error::UnknownFunction(name.into()))
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        (name == "get").then(|| {
            Box::pin(async move {
                arity(args, 1)?;
                let track = Track::deserialize(&args[0])?;
                if !track.text.trim().is_empty() {
                    return render(track.text, track.text, false);
                }
                if track.title.trim().is_empty() || track.artist.trim().is_empty() {
                    return render("", "", false);
                }
                let lyrics = fetch(track).await?;
                render(
                    lyrics.synced_lyrics.as_deref().unwrap_or_default(),
                    lyrics.plain_lyrics.as_deref().unwrap_or_default(),
                    lyrics.instrumental,
                )
            }) as Reply<'a>
        })
    }

    fn functions(&self) -> Vec<String> {
        vec!["get".into()]
    }
}

async fn fetch(track: Track<'_>) -> Result<Lyrics> {
    if track.title.len() > 512 || track.artist.len() > 512 {
        return Ok(Lyrics::default());
    }
    let title = format!("track_name={}", track.title.trim());
    let artist = format!("artist_name={}", track.artist.trim());
    let duration = format!("duration={}", track.duration);
    let mut args = vec![
        "--disable",
        "--silent",
        "--proto",
        "=https",
        "--get",
        "--connect-timeout",
        "3",
        "--user-agent",
        "Sonnet",
        "--write-out",
        "\n%{http_code}",
        "--data-urlencode",
        &title,
        "--data-urlencode",
        &artist,
    ];
    if track.duration > 0 {
        args.extend(["--data-urlencode", &duration]);
    }
    args.push("https://lrclib.net/api/get");
    if let Some(result) = lookup(&args, LOOKUP_TIMEOUT).await {
        return result;
    }
    lookup(&args, RETRY_TIMEOUT).await.unwrap_or_else(|| {
        Err(Error::Config(
            "Lyrics service temporarily unavailable".into(),
        ))
    })
}

// None means the service or network may recover on a second attempt.
async fn lookup(args: &[&str], timeout: Duration) -> Option<Result<Lyrics>> {
    let output = run_with_timeout("curl", args, 96 * 1024, timeout).await?;
    match output.rsplit_once('\n') {
        Some((_, "404")) => Some(Ok(Lyrics::default())),
        Some((body, "200")) => Some(serde_json::from_str(body).map_err(Error::from)),
        Some((_, "408" | "500" | "502" | "503" | "504")) => None,
        Some((_, "429")) => Some(Err(Error::Config("Lyrics service is busy".into()))),
        _ => Some(Err(Error::Config("Lyrics lookup failed".into()))),
    }
}

fn render(synced: &str, plain: &str, instrumental: bool) -> Result<Value> {
    let mut lines = Vec::new();
    let mut text_bytes = 0;
    for mut line in synced.lines() {
        let mut times = Vec::new();
        while let Some((tag, rest)) = line.strip_prefix('[').and_then(|s| s.split_once(']')) {
            let Some(time) = timestamp(tag) else { break };
            times.push(time);
            line = rest;
        }
        let text = line.trim();
        if !text.is_empty() {
            text_bytes += text.len().saturating_mul(times.len());
            if text_bytes >= sonnet_proto::MAX_FRAME || lines.len() + times.len() > 512 {
                return Err(Error::Config("Lyrics exceed the IPC frame limit".into()));
            }
            lines.extend(times.into_iter().map(|time| Line {
                time: Some(time),
                text,
            }));
        }
    }
    let synced = !lines.is_empty();
    if synced {
        lines.sort_by(|a, b| {
            a.time
                .partial_cmp(&b.time)
                .unwrap_or(std::cmp::Ordering::Equal)
        });
    } else {
        lines.extend(
            plain
                .lines()
                .map(str::trim)
                .filter(|line| !line.is_empty())
                .map(|text| Line { time: None, text }),
        );
    }
    let result = json!({"lines": lines, "synced": synced, "instrumental": instrumental});
    if serde_json::to_vec(&result)?.len() + 128 >= sonnet_proto::MAX_FRAME {
        return Err(Error::Config("Lyrics exceed the IPC frame limit".into()));
    }
    Ok(result)
}

fn timestamp(tag: &str) -> Option<f64> {
    let (minutes, seconds) = tag.split_once(':')?;
    let minutes = minutes.parse::<u32>().ok()?;
    let seconds = seconds.parse::<f64>().ok()?;
    (0.0..60.0)
        .contains(&seconds)
        .then_some(f64::from(minutes) * 60.0 + seconds)
}

#[cfg(test)]
mod tests {
    use super::render;

    #[test]
    fn timed_lyrics_sort_and_expand_repeat_tags() {
        let result = render(
            "[ar:Artist]\n[00:12.4][01:42.009]Again\n[00:01.20]First",
            "",
            false,
        )
        .unwrap();
        assert_eq!(result["lines"][0]["text"], "First");
        assert_eq!(result["lines"][1]["time"], 12.4);
        assert_eq!(result["lines"][2]["time"], 102.009);
        assert_eq!(result["synced"], true);
    }

    #[test]
    fn plain_lyrics_have_no_highlight_times() {
        let result = render("", " First\r\n\r\nSecond", false).unwrap();
        assert_eq!(result["lines"].as_array().unwrap().len(), 2);
        assert!(result["lines"][0]["time"].is_null());
        assert_eq!(result["synced"], false);
    }
}
