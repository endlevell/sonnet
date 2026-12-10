import QtQuick
import "../core"

Timer {
    id: root
    interval: Motion.outgoingDuration

    function defer(retracting: bool, moving: bool, reducedMotion: bool): bool {
        stop();
        // A resting card gives its content time to leave. An in-flight spring
        // takes the new target immediately so it keeps its velocity.
        if (!retracting || moving || reducedMotion)
            return false;
        start();
        return true;
    }
}
