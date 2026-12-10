use crate::Result;
use std::{f32::consts::TAU, io, process::Stdio};
use tokio::{
    io::AsyncReadExt,
    process::{Child, ChildStdout, Command},
};

const RATE: usize = 24_000;
const WINDOW: usize = 2048;
const HOP: usize = WINDOW / 2;
const BANDS: usize = 24;

/// Produces compact frequency levels while a dashboard client owns the monitor.
pub(crate) struct Spectrum {
    _process: Child,
    input: ChildStdout,
    audio: [f32; WINDOW],
    hann: [f32; WINDOW],
    twiddles: [[f32; 2]; HOP],
    edges: [usize; BANDS + 1],
}

impl Spectrum {
    pub(crate) fn open() -> Result<Self> {
        let mut process = Command::new("parec")
            .args([
                "--device=@DEFAULT_MONITOR@",
                "--raw",
                "--rate=24000",
                "--channels=1",
                "--format=s16le",
                "--latency-msec=35",
                "--client-name=Sonnet",
                "--stream-name=Sonnet Visualizer",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()?;
        let input = process
            .stdout
            .take()
            .ok_or_else(|| io::Error::other("missing monitor stream"))?;
        let mut edges = [0; BANDS + 1];
        for band in 0..=BANDS {
            let frequency = 55.0_f32 * (9000.0_f32 / 55.0).powf(band as f32 / BANDS as f32);
            let bin = (frequency * WINDOW as f32 / RATE as f32).round() as usize;
            edges[band] = bin.max(band.checked_sub(1).map_or(1, |index| edges[index] + 1));
        }
        Ok(Self {
            _process: process,
            input,
            audio: [0.0; WINDOW],
            hann: std::array::from_fn(|i| 0.5 - 0.5 * (TAU * i as f32 / WINDOW as f32).cos()),
            twiddles: std::array::from_fn(|i| {
                let (sin, cos) = (-TAU * i as f32 / WINDOW as f32).sin_cos();
                [cos, sin]
            }),
            edges,
        })
    }

    pub(crate) async fn next(&mut self) -> Result<[u8; BANDS]> {
        let mut pcm = [0; HOP * 2];
        self.input.read_exact(&mut pcm).await?;
        self.audio.copy_within(HOP.., 0);
        let (samples, _) = pcm.as_chunks::<2>();
        for (slot, bytes) in self.audio[HOP..].iter_mut().zip(samples) {
            *slot = f32::from(i16::from_le_bytes(*bytes)) / 32768.0;
        }
        if self.audio.iter().all(|sample| sample.abs() < 0.0005) {
            return Ok([0; BANDS]);
        }
        let mut bins: [[f32; 2]; WINDOW] = std::array::from_fn(|i: usize| {
            let index = i.reverse_bits() >> (usize::BITS - WINDOW.trailing_zeros());
            [self.audio[index] * self.hann[index], 0.0]
        });
        // Radix-2 FFT. Window and rotations are reused for the lifetime of the stream.
        for stage in 1..=WINDOW.trailing_zeros() {
            let size = 1 << stage;
            for block in bins.chunks_exact_mut(size) {
                let (left, right) = block.split_at_mut(size / 2);
                for (i, (a, b)) in left.iter_mut().zip(right).enumerate() {
                    let [cos, sin] = self.twiddles[i * (WINDOW / size)];
                    let re = b[0] * cos - b[1] * sin;
                    let im = b[0] * sin + b[1] * cos;
                    *b = [a[0] - re, a[1] - im];
                    *a = [a[0] + re, a[1] + im];
                }
            }
        }
        Ok(std::array::from_fn(|band| {
            let peak = bins[self.edges[band]..self.edges[band + 1]]
                .iter()
                .map(|[re, im]| re * re + im * im)
                .fold(0.0_f32, f32::max);
            let power = peak * (4.0 / WINDOW as f32).powi(2);
            ((10.0 * power.max(f32::MIN_POSITIVE).log10() + 56.0) / 56.0 * 100.0)
                .clamp(0.0, 100.0)
                .round() as u8
        }))
    }
}
