use crate::{
    Error, Result,
    ipc::{Handler, arity, handler::Reply},
};
use serde::Serialize;
use serde_json::{Value, json};
use std::{collections::HashMap, time::Duration};
use zbus::{
    Connection, Proxy,
    names::WellKnownName,
    zvariant::{ObjectPath, OwnedObjectPath, OwnedValue},
};

const ROOT: &str = "org.mpris.MediaPlayer2";
const PATH: &str = "/org/mpris/MediaPlayer2";
const MAX_TRACKS: usize = 32;
type Metadata = HashMap<String, OwnedValue>;

#[derive(Serialize)]
struct Track<'a> {
    id: &'a str,
    title: String,
    artist: String,
}

/// Reads and navigates the selected player's optional MPRIS TrackList.
pub(crate) struct MediaQueueHandler;

impl Handler for MediaQueueHandler {
    fn call(&self, name: &str, _args: &[Value]) -> Result<Value> {
        Err(Error::UnknownFunction(name.into()))
    }

    fn deferred<'a>(&'a self, name: &'a str, args: &'a [Value]) -> Option<Reply<'a>> {
        matches!(name, "get" | "go-to").then(|| {
            Box::pin(async move {
                arity(args, if name == "get" { 1 } else { 2 })?;
                let player = args[0]
                    .as_str()
                    .filter(|name| {
                        name.starts_with("org.mpris.MediaPlayer2.")
                            && WellKnownName::try_from(*name).is_ok()
                    })
                    .ok_or_else(|| Error::InvalidArgs("Expected an MPRIS player name".into()))?;
                tokio::time::timeout(
                    Duration::from_millis(1600),
                    request(name, player, args.get(1)),
                )
                .await
                .map_err(|_| Error::Config("The player did not respond".into()))?
            }) as Reply<'a>
        })
    }

    fn functions(&self) -> Vec<String> {
        ["get", "go-to"].map(String::from).into()
    }
}

async fn request(action: &str, player: &str, track: Option<&Value>) -> Result<Value> {
    let connection = Connection::session().await.map_err(player_error)?;
    let root = Proxy::new(&connection, player, PATH, ROOT)
        .await
        .map_err(player_error)?;
    match root.get_property::<bool>("HasTrackList").await {
        Ok(true) => {}
        Ok(false) => return Ok(json!({"supported":false,"tracks":[]})),
        Err(zbus::Error::FDO(error)) if matches!(*error, zbus::fdo::Error::UnknownProperty(_)) => {
            return Ok(json!({"supported":false,"tracks":[]}));
        }
        Err(error) => return Err(player_error(error)),
    }
    let queue = Proxy::new(
        &connection,
        player,
        PATH,
        "org.mpris.MediaPlayer2.TrackList",
    )
    .await
    .map_err(player_error)?;
    if action == "go-to" {
        let id = track
            .and_then(Value::as_str)
            .filter(|path| path.len() <= 512)
            .and_then(|path| ObjectPath::try_from(path).ok())
            .ok_or_else(|| Error::InvalidArgs("Expected an MPRIS track path".into()))?;
        queue
            .call::<_, _, ()>("GoTo", &(id,))
            .await
            .map_err(player_error)?;
        return Ok(Value::Null);
    }
    let ids: Vec<OwnedObjectPath> = queue.get_property("Tracks").await.map_err(player_error)?;
    let playback = Proxy::new(&connection, player, PATH, "org.mpris.MediaPlayer2.Player")
        .await
        .map_err(player_error)?;
    let current = playback
        .get_property::<Metadata>("Metadata")
        .await
        .unwrap_or_default();
    let index = current
        .get("mpris:trackid")
        .and_then(|value| <&ObjectPath<'_>>::try_from(value).ok())
        .and_then(|current| ids.iter().position(|id| id.as_str() == current.as_str()));
    let ordered = &ids[index.map_or(0, |current| current + 1)..];
    let requested = &ordered[..ordered.len().min(MAX_TRACKS)];
    let mut tracks = Vec::with_capacity(requested.len());
    if !requested.is_empty() {
        let metadata: Vec<Metadata> = queue
            .call("GetTracksMetadata", &(requested,))
            .await
            .map_err(player_error)?;
        tracks.extend(requested.iter().zip(metadata).map(|(id, mut fields)| {
            let title = fields
                .remove("xesam:title")
                .and_then(|value| String::try_from(value).ok());
            let artist = fields
                .remove("xesam:artist")
                .and_then(|value| Vec::<String>::try_from(value).ok())
                .unwrap_or_default();
            Track {
                id: id.as_str(),
                title: short_text(title.as_deref().unwrap_or("Untitled track")),
                artist: short_text(artist.first().map(String::as_str).unwrap_or_default()),
            }
        }));
    }
    Ok(json!({"supported":true,"upNext":index.is_some(),"total":ordered.len(),"tracks":tracks}))
}

fn player_error(_error: zbus::Error) -> Error {
    Error::Config("The player’s queue is unavailable".into())
}

fn short_text(value: &str) -> String {
    value
        .chars()
        .take(120)
        .map(|ch| if ch.is_whitespace() { ' ' } else { ch })
        .filter(|ch| !ch.is_control())
        .collect()
}
