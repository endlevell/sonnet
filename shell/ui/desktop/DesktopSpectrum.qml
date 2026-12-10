import QtQuick
import "../../core"

QtObject {
    id: root
    required property bool active
    required property var samples
    required property int count
    required property int frameRate
    required property int idleDelay
    required property bool showPeaks

    property var values: []
    property var peaks: []
    property bool quiet: true

    property var bands: []
    property real time: 0
    property real pendingTime: 0
    readonly property real slowdown: Motion.reducedMotion ? Motion.desktopSpectrumReducedFactor : 1

    onActiveChanged: {
        if (active) accept();
        else {
            frames.stop();
            silence.stop();
            quiet = true;
            bands = [];
            pendingTime = 0;
        }
    }
    onSamplesChanged: accept()
    onCountChanged: {
        bands = [];
        accept();
    }
    onShowPeaksChanged: {
        if (active && bands.length) frames.start();
    }
    onIdleDelayChanged: if (silence.running) silence.restart()
    Component.onCompleted: accept()

    function accept(): void {
        if (!active || count <= 0) return;
        const audible = samples.some(level => level > 0);
        if (audible) {
            silence.stop();
            quiet = false;
        } else if (!quiet && !silence.running) {
            silence.start();
        }

        if (bands.length !== count)
            bands = Array.from({length: count}, () => ({value: 0, from: 0, to: 0, start: time, peak: 0, release: time}));

        let changed = false;
        for (let i = 0; i < count; ++i) {
            const index = i * Math.max(0, samples.length - 1) / Math.max(1, count - 1);
            const left = Math.floor(index);
            const blend = index - left;
            const target = ((samples[left] ?? 0) * (1 - blend) + (samples[left + 1] ?? 0) * blend) / 100;
            const band = bands[i];
            if (band.to === target) continue;
            band.from = band.value;
            band.to = target;
            band.start = time;
            changed = true;
        }
        if (changed || values.length !== count) frames.start();
    }

    function advance(seconds: real): void {
        const elapsed = seconds * 1000;
        time += elapsed;
        pendingTime += elapsed;
        const interval = 1000 / frameRate;
        if (pendingTime + 0.1 < interval) return;
        const delta = pendingTime;
        pendingTime = Math.max(0, pendingTime - interval * Math.max(1, Math.floor(pendingTime / interval)));

        const next = [];
        const nextPeaks = [];
        let moving = false;
        const attack = Motion.desktopSpectrumAttack * slowdown / Motion.timeScale;
        const decay = Motion.desktopSpectrumDecay * slowdown / Motion.timeScale;
        for (const band of bands) {
            const duration = band.to > band.from ? attack : decay;
            const progress = Math.min(1, (time - band.start) / duration);
            band.value = band.to + (band.from - band.to) * Math.pow(1 - progress, 3);
            next.push(band.value);
            if (showPeaks) {
                if (band.value >= band.peak) {
                    band.peak = band.value;
                    band.release = time + Motion.desktopSpectrumPeakHold / Motion.timeScale;
                } else {
                    const fall = Math.max(0, Math.min(delta, time - band.release));
                    band.peak = Math.max(band.value, band.peak - fall * Motion.timeScale / Motion.desktopSpectrumPeakFall);
                }
                nextPeaks.push(band.peak);
            } else {
                band.peak = band.value;
            }
            moving = moving || progress < 1 || (showPeaks && band.peak > band.value);
        }
        values = next;
        peaks = nextPeaks;
        if (!moving) {
            pendingTime = 0;
            frames.stop();
        }
    }

    property FrameAnimation frames: FrameAnimation {
        running: false
        onTriggered: root.advance(frameTime)
    }
    property Timer silence: Timer {
        interval: root.idleDelay
        onTriggered: root.quiet = true
    }
}
