pragma Singleton
import QtQuick
import Quickshell

QtObject {
    readonly property QtObject onboarding: QtObject {
        readonly property real appear: Settings.value("motion.onboarding.appear", 2000)
        readonly property real glance: Settings.value("motion.onboarding.glance", 420)
        readonly property real hold: Settings.value("motion.onboarding.hold", 420)
        readonly property real blink: Settings.value("motion.onboarding.blink", 105)
        readonly property real smile: Settings.value("motion.onboarding.smile", 490)
        readonly property real smileHold: Settings.value("motion.onboarding.smileHold", 630)
        readonly property real rise: Settings.value("motion.onboarding.rise", 1200)
        readonly property real reveal: Settings.value("motion.onboarding.reveal", 1800)
        readonly property real echoDelay: Settings.value("motion.onboarding.echoDelay", 150)
        readonly property real cardIn: Settings.value("motion.onboarding.cardIn", 420)
        readonly property real cardOut: Settings.value("motion.onboarding.cardOut", 260)
        readonly property real step: Settings.value("motion.onboarding.step", 420)
        readonly property real breathe: Settings.value("motion.onboarding.breathe", 1700)
        readonly property real idleBlink: Settings.value("motion.onboarding.idleBlink", 4800)
        readonly property real diameter: Settings.value("motion.onboarding.diameter", 160)
        readonly property real gaze: Settings.value("motion.onboarding.gaze", 8)
        readonly property real smileDepth: Settings.value("motion.onboarding.smileDepth", 10)
        readonly property real bodyGlow: Settings.value("motion.onboarding.bodyGlow", 0.19)
        readonly property real breatheAmount: Settings.value("motion.onboarding.breatheAmount", 0.015)
        readonly property real ringWidth: Settings.value("motion.onboarding.ringWidth", 2.5)
        readonly property real feather: Settings.value("motion.onboarding.feather", 40)
        readonly property real ringGlow: Settings.value("motion.onboarding.ringGlow", 13)
        readonly property real scrim: Settings.value("motion.onboarding.scrim", 0.18)
        readonly property real cardTravel: Settings.value("motion.onboarding.cardTravel", 14)
        readonly property real stepTravel: Settings.value("motion.onboarding.stepTravel", 26)
        readonly property real startScale: Settings.value("motion.onboarding.startScale", 0.9)
        readonly property real cardScale: Settings.value("motion.onboarding.cardScale", 0.96)
        readonly property real anticipation: Settings.value("motion.onboarding.anticipation", 0.055)
        readonly property real stretch: Settings.value("motion.onboarding.stretch", 0.09)
        readonly property real eyeSquint: Settings.value("motion.onboarding.eyeSquint", 0.15)
        readonly property real rimLight: Settings.value("motion.onboarding.rimLight", 0.3)
        readonly property real echoStrength: Settings.value("motion.onboarding.echoStrength", 0.32)
    }

    readonly property QtObject dock: QtObject {
        readonly property real swingMaxAngle: Settings.value("motion.dock.swingMaxAngle", 18)
        readonly property real swingStiffness: Settings.value("motion.dock.swingStiffness", 5)
        readonly property real swingDamping: Settings.value("motion.dock.swingDamping", 0.45)
        readonly property real idleJiggle: Settings.value("motion.dock.idleJiggle", 1.5)
        readonly property real lift: 1.1
        readonly property int jiggleHalfPeriod: 180
        readonly property int swingRestDelay: 64
        readonly property real velocityGain: 9
        readonly property real poofScale: 0.55
        readonly property int hideDelay: 400
        readonly property real hoverScale: 1.18
        readonly property int jumpHeight: 12
        readonly property int jumpLift: 120
        readonly property int jumpLand: 170
    }

    readonly property int overviewRefreshDelay: 65
    readonly property real overviewCardReveal: 0.5
    readonly property real overviewDragScale: 1.05
    readonly property int pickerWidth: Settings.value("motion.pickerWidth", 416)
    readonly property int pickerHeight: Settings.value("motion.pickerHeight", 460)
    readonly property int pickerCardFade: Settings.value("motion.pickerCardFade", 150)
    readonly property int pickerTabDuration: Settings.value("motion.pickerTabDuration", 250)
    readonly property int pickerTabOffset: Settings.value("motion.pickerTabOffset", 16)
    readonly property real pickerSelectedScale: Settings.value("motion.pickerSelectedScale", 1.02)
    readonly property real pickerPressScale: Settings.value("motion.pickerPressScale", 0.97)
    readonly property int pickerPressDuration: Settings.value("motion.pickerPressDuration", 85)
    readonly property int pickerReducedDuration: Settings.value("motion.pickerReducedDuration", 130)

    readonly property bool reducedMotion: Quickshell.env("SONNET_REDUCED_MOTION") === "1"
        || Settings.value("motion.reducedMotion", false)
    readonly property int launcherProgressMinimum: Settings.values["motion.launcherProgressMinimum"] ?? 620
    readonly property int launcherProgressSweep: Settings.values["motion.launcherProgressSweep"] ?? 720

    readonly property real widthSpring: Settings.values["motion.widthSpring"] ?? 4.3
    readonly property real widthDamping: Settings.values["motion.widthDamping"] ?? 0.35
    readonly property real heightSpring: Settings.values["motion.heightSpring"] ?? 4.0
    readonly property real heightDamping: Settings.values["motion.heightDamping"] ?? 0.33
    readonly property real mass: Settings.values["motion.mass"] ?? 1
    readonly property real epsilon: Settings.values["motion.epsilon"] ?? 0.25
    // The radius uses the height spring so corner motion tracks the vertical silhouette.
    readonly property int horizontalHeadroom: 16
    readonly property int verticalHeadroom: 32
    readonly property int outgoingDuration: Settings.values["motion.outgoingDuration"] ?? 120
    readonly property int incomingDelay: Settings.values["motion.incomingDelay"] ?? 75
    readonly property int incomingDuration: Settings.values["motion.incomingDuration"] ?? 220
    readonly property real outgoingScale: Settings.values["motion.outgoingScale"] ?? 0.94
    readonly property real incomingScale: Settings.values["motion.incomingScale"] ?? 0.92
    readonly property int outgoingBlur: Settings.values["motion.outgoingBlur"] ?? 6
    readonly property int incomingBlur: Settings.values["motion.incomingBlur"] ?? 8
    readonly property int blurMax: Settings.values["motion.blurMax"] ?? 8
    readonly property int workspaceHold: 1050
    readonly property int outgoingEasing: Easing.OutQuad
    readonly property int incomingEasing: Easing.OutCubic

    readonly property real launcherHighlightSpring: Settings.values["motion.launcherHighlightSpring"] ?? 6.5
    readonly property real launcherHighlightDamping: Settings.values["motion.launcherHighlightDamping"] ?? 0.46
    readonly property real launcherRowSpring: Settings.values["motion.launcherRowSpring"] ?? 5
    readonly property real launcherRowDamping: Settings.values["motion.launcherRowDamping"] ?? 0.42
    readonly property real launcherIconSpring: Settings.values["motion.launcherIconSpring"] ?? 7
    readonly property real launcherIconDamping: Settings.values["motion.launcherIconDamping"] ?? 0.55
    readonly property real launcherIconEpsilon: Settings.values["motion.launcherIconEpsilon"] ?? 0.005
    readonly property real launcherSelectedScale: Settings.values["motion.launcherSelectedScale"] ?? 1.04
    readonly property real launcherPressedScale: Settings.values["motion.launcherPressedScale"] ?? 0.98
    readonly property int launcherPressDuration: Settings.values["motion.launcherPressDuration"] ?? 55
    readonly property int launcherRowEnterDuration: Settings.values["motion.launcherRowEnterDuration"] ?? 120
    readonly property int launcherRowExitDuration: Settings.values["motion.launcherRowExitDuration"] ?? 80
    readonly property int launcherRowStagger: Settings.values["motion.launcherRowStagger"] ?? 12
    readonly property real launcherRowOffset: Settings.values["motion.launcherRowOffset"] ?? 4
    readonly property real mediaArtworkScale: 0.96
    readonly property int dashboardStagger: 42
    readonly property int dashboardMonthDuration: 210
    readonly property real dashboardMonthOffset: 12
    readonly property real dashboardPressScale: 0.96
    readonly property int mediaEntranceStagger: 28
    readonly property real mediaSeekFocusScale: 1.16
    readonly property int mediaSeekWavePeriod: 920
    readonly property int mediaDetailTransition: 290
    readonly property int desktopSpectrumAttack: Settings.value("motion.desktopSpectrumAttack", mediaSpectrumAttack)
    readonly property int desktopSpectrumDecay: Settings.value("motion.desktopSpectrumDecay", mediaSpectrumDecay)
    readonly property int desktopSpectrumPeakHold: Settings.value("motion.desktopSpectrumPeakHold", 150)
    readonly property int desktopSpectrumPeakFall: Settings.value("motion.desktopSpectrumPeakFall", 550)
    readonly property real desktopSpectrumReducedFactor: Settings.value("motion.desktopSpectrumReducedFactor", 2)
    readonly property int mediaSpectrumAttack: 65
    readonly property int mediaSpectrumDecay: 135
    readonly property int mediaLyricsFollow: 350
    readonly property int mediaLyricsTimeout: 12500
    readonly property int mediaLyricsLineFade: 260
    readonly property real mediaLyricsNearOpacity: 0.50
    readonly property real mediaLyricsFarOpacity: 0.30
    readonly property real mediaLyricsBeforeBlur: 0.48
    readonly property real mediaLyricsAfterBlur: 0.26
    readonly property real mediaLyricsWordLift: 1.5
    readonly property int widgetLyricsFollow: 410
    readonly property int widgetLyricsFollowEasing: Easing.InOutCubic
    readonly property real widgetLyricsWordLift: 3.5
    readonly property real widgetLyricsWordScale: 0.055
    readonly property real widgetLyricsSpotlightRest: 0.84
    readonly property real widgetLyricsSpotlightDim: 0.43
    readonly property real widgetLyricsCascadeLift: 0.45
    readonly property real mediaLyricsWordMaxSeconds: 0.65
    readonly property real mediaLyricsWordTailSeconds: 0.4
    readonly property int controlFeedbackDuration: Settings.values["motion.controlFeedbackDuration"] ?? 110
    readonly property real controlPressScale: Settings.values["motion.controlPressScale"] ?? 0.975
    readonly property real controlLevelSpring: Settings.values["motion.controlLevelSpring"] ?? 5
    readonly property real controlLevelDamping: Settings.values["motion.controlLevelDamping"] ?? 0.50
    readonly property int mixerEnterDuration: incomingDuration + Math.round(incomingDelay / 2)
    readonly property int mixerExitDuration: outgoingDuration + Math.round(incomingDelay / 2)
    readonly property int mixerRevealStep: Math.round(incomingDelay / 4)
    readonly property int powerNavigationDuration: Settings.values["motion.powerNavigationDuration"] ?? 180
    readonly property real powerSelectionScale: Settings.values["motion.powerSelectionScale"] ?? 1.06
    readonly property int powerTilesDuration: Settings.values["motion.powerTilesDuration"] ?? 160
    readonly property int powerPromptTitleDuration: Settings.values["motion.powerPromptTitleDuration"] ?? 190
    readonly property int powerPromptButtonsDuration: Settings.values["motion.powerPromptButtonsDuration"] ?? 240
    readonly property int powerPromptExitDuration: Settings.values["motion.powerPromptExitDuration"] ?? 130
    readonly property real powerTilesExitScale: Settings.values["motion.powerTilesExitScale"] ?? 0.96
    readonly property real powerPromptTitleOffset: Settings.values["motion.powerPromptTitleOffset"] ?? 4
    readonly property real powerPromptButtonsOffset: Settings.values["motion.powerPromptButtonsOffset"] ?? 7
    readonly property int wallpaperRevealDuration: Settings.values["motion.wallpaperRevealDuration"] ?? 280
    readonly property int wallpaperCrossfadeDuration: Settings.values["motion.wallpaperCrossfadeDuration"] ?? 220
    readonly property int wallpaperDismissDuration: Settings.values["motion.wallpaperDismissDuration"] ?? 200

    // Carousel browsing has its own coordinate and keeps its existing response.
    readonly property real carouselSpring: Settings.values["motion.carouselSpring"] ?? 4.2
    readonly property real carouselDamping: Settings.values["motion.carouselDamping"] ?? 0.48
    readonly property real carouselMass: Settings.values["motion.carouselMass"] ?? 1
    readonly property real carouselEpsilon: Settings.values["motion.carouselEpsilon"] ?? 0.001

    // Each frame is one logical millisecond. timeScale changes playback speed.
    readonly property real timeScale: Settings.values["motion.timeScale"] ?? 1
    readonly property real pickDiameter: Settings.values["motion.pickDiameter"] ?? 80
    readonly property int pickContentOut: Settings.values["motion.pickContentOut"] ?? 150
    readonly property real pickContentScale: Settings.values["motion.pickContentScale"] ?? 0.95
    readonly property int pickFallDuration: Settings.values["motion.pickFallDuration"] ?? 550
    readonly property int pickImpactDuration: Settings.values["motion.pickImpactDuration"] ?? 350
    readonly property int pickCheckDraw: Settings.values["motion.pickCheckDraw"] ?? 500
    readonly property int pickBreath: Settings.values["motion.pickBreath"] ?? 200
    readonly property int pickRiseDuration: Settings.values["motion.pickRiseDuration"] ?? 600
    readonly property int pickSettleDuration: Settings.values["motion.pickSettleDuration"] ?? 200
    readonly property int pickOverlap: Settings.values["motion.pickOverlap"] ?? 75
    readonly property int pickCheckFade: Settings.values["motion.pickCheckFade"] ?? 75
    readonly property real pickCheckStroke: Settings.values["motion.pickCheckStroke"] ?? 5.25
    readonly property real pickStretchX: Settings.values["motion.pickStretchX"] ?? 0.90
    readonly property real pickStretchY: Settings.values["motion.pickStretchY"] ?? 1.15
    readonly property real pickSquashX: Settings.values["motion.pickSquashX"] ?? 1.15
    readonly property real pickSquashY: Settings.values["motion.pickSquashY"] ?? 0.85
    readonly property real pickFirstWobbleX: Settings.values["motion.pickFirstWobbleX"] ?? 1.08
    readonly property real pickFirstWobbleY: Settings.values["motion.pickFirstWobbleY"] ?? 0.93
    readonly property real pickSecondWobbleX: Settings.values["motion.pickSecondWobbleX"] ?? 0.97
    readonly property real pickSecondWobbleY: Settings.values["motion.pickSecondWobbleY"] ?? 1.03
    readonly property int pickRippleDelay: Settings.values["motion.pickRippleDelay"] ?? 58
    readonly property int pickRippleDuration: Settings.values["motion.pickRippleDuration"] ?? 292
    readonly property real pickRippleScale: Settings.values["motion.pickRippleScale"] ?? 2.1
    readonly property real pickRippleStroke: Settings.values["motion.pickRippleStroke"] ?? 1.1
    readonly property real pickRippleOpacity: Settings.values["motion.pickRippleOpacity"] ?? 0.4
    readonly property int pickTransfer: Settings.values["motion.pickTransfer"] ?? 64
    readonly property real pickSettleSquash: Settings.values["motion.pickSettleSquash"] ?? 0.035

    // Lock and unlock use a shared logical timeline across every monitor.
    readonly property int lockContentOut: Settings.values["motion.lockContentOut"] ?? 120
    readonly property int lockTravel: Settings.values["motion.lockTravel"] ?? 680
    readonly property int lockClockDelay: Settings.values["motion.lockClockDelay"] ?? 200
    readonly property int lockClockIn: Settings.values["motion.lockClockIn"] ?? 440
    readonly property int lockClockOut: Settings.values["motion.lockClockOut"] ?? 350
    readonly property int lockBackdropTime: Settings.values["motion.lockBackdropTime"] ?? 500
    readonly property int lockArrivalFade: Settings.values["motion.lockArrivalFade"] ?? 230
    readonly property int lockReturnFade: Settings.values["motion.lockReturnFade"] ?? 160
    readonly property int lockConfirmTime: Settings.values["motion.lockConfirmTime"] ?? 200
    readonly property int lockReducedTime: Settings.values["motion.lockReducedTime"] ?? 200
    readonly property int lockMinuteFade: Settings.values["motion.lockMinuteFade"] ?? 200
    readonly property int lockDotIn: Settings.values["motion.lockDotIn"] ?? 175
    readonly property int lockDotOut: Settings.values["motion.lockDotOut"] ?? 95
    readonly property int lockCheckingPulse: Settings.values["motion.lockCheckingPulse"] ?? 560
    readonly property int lockFailureTime: Settings.values["motion.lockFailureTime"] ?? 400
    readonly property real lockOvershoot: Settings.values["motion.lockOvershoot"] ?? 0.045
    readonly property real lockTravelEasing: Settings.values["motion.lockTravelEasing"] ?? 0.25
    readonly property real backdropDim: Settings.values["motion.backdropDim"] ?? Settings.values["motion.lockDim"] ?? 0.23
    readonly property real backdropBlur: Settings.values["motion.backdropBlur"] ?? Settings.values["motion.lockBlur"] ?? 0.32
    readonly property real lockClockBlur: Settings.values["motion.lockClockBlur"] ?? 0.42
    readonly property real lockClockInScale: Settings.values["motion.lockClockInScale"] ?? 0.94
    readonly property real lockClockOutScale: Settings.values["motion.lockClockOutScale"] ?? 1.03
    readonly property int lockPillWidth: Settings.values["motion.lockPillWidth"] ?? 200
    readonly property int lockPillHeight: Settings.values["motion.lockPillHeight"] ?? 36
    readonly property int lockPillBottom: Settings.values["motion.lockPillBottom"] ?? 72
    readonly property int lockClockSize: Settings.values["motion.lockClockSize"] ?? 0
    readonly property real lockDotSize: Settings.values["motion.lockDotSize"] ?? 5
    readonly property real lockDotGap: Settings.values["motion.lockDotGap"] ?? 7
    readonly property real lockDotPop: Settings.values["motion.lockDotPop"] ?? 1.18
    readonly property real lockPulseOpacity: Settings.values["motion.lockPulseOpacity"] ?? 0.58
    readonly property real lockConfirmScale: Settings.values["motion.lockConfirmScale"] ?? 1.055
    readonly property real lockShakeDistance: Settings.values["motion.lockShakeDistance"] ?? 12
    readonly property real lockFailureTint: Settings.values["motion.lockFailureTint"] ?? 0.5
    readonly property real refractionStrength: Settings.values["motion.refractionStrength"]
        ?? (Settings.values["motion.lockGlassRefraction"] !== undefined ? Settings.values["motion.lockGlassRefraction"] * 1000 : 18)
    readonly property real glassThickness: Settings.values["motion.glassThickness"] ?? 12
    readonly property real highlightStrength: Settings.values["motion.highlightStrength"] ?? Settings.values["motion.lockGlassHighlight"] ?? 0.78
    readonly property real rimWidth: Settings.values["motion.rimWidth"] ?? 1.25
    readonly property real tintAlpha: Settings.values["motion.tintAlpha"] ?? 0.10
    readonly property real saturationBoost: Settings.values["motion.saturationBoost"] ?? 0.12
    readonly property real brightnessBoost: Settings.values["motion.brightnessBoost"] ?? 0.20
    readonly property real shadowStrength: Settings.values["motion.shadowStrength"] ?? 0.25
    readonly property real lockGlassFallbackOpacity: Settings.values["motion.lockGlassOpacity"] ?? 0.78
    readonly property real lockGlassFallbackRim: Settings.values["motion.lockGlassRim"] ?? 0.54
    readonly property real lockGlassAccentTint: Settings.values["motion.lockGlassTint"] ?? 0.04
    readonly property real lockGlassInnerShade: Settings.values["motion.lockGlassShadow"] ?? 0.14
    readonly property real lockRefractionSourceBlur: Settings.values["motion.lockRefractionSourceBlur"] ?? 0.14
    readonly property int lockPreviewBackdropTime: 5000

    readonly property int clipboardPreviewDelay: Settings.values["motion.clipboardPreviewDelay"] ?? 90
    readonly property int clipboardScrollDuration: Settings.values["motion.clipboardScrollDuration"] ?? 170
    readonly property int clipboardFeedbackDuration: Settings.values["motion.clipboardFeedbackDuration"] ?? 115
    readonly property real clipboardTabSpring: Settings.values["motion.clipboardTabSpring"] ?? 3.1
    readonly property real clipboardTabDamping: Settings.values["motion.clipboardTabDamping"] ?? 0.46

    readonly property int captureFrameTimeout: Settings.values["motion.captureFrameTimeout"] ?? 500
    readonly property int captureRetractBudget: 900
    readonly property int captureShutter: Settings.values["motion.captureShutter"] ?? 510
    readonly property int captureReducedShutter: Settings.values["motion.captureReducedShutter"] ?? 220
    readonly property real captureShutterClose: Settings.values["motion.captureShutterClose"] ?? 0.36
    readonly property real captureShutterHold: 0.14
    readonly property real captureShutterSeamOpacity: 0.42
    readonly property real captureShutterOutlineOpacity: 0.58
    readonly property real captureBladeOpacity: Settings.values["motion.captureBladeOpacity"] ?? 0.82
    readonly property int captureTileTransition: Settings.values["motion.captureTileTransition"] ?? 150
    readonly property real captureTilePressScale: Settings.values["motion.captureTilePressScale"] ?? 0.97
    readonly property int widgetSettleDuration: 240
    readonly property real widgetDragScale: 1.06

    readonly property int settingsPanelIn: Math.round((reducedMotion ? 120 : 400) / timeScale)
    readonly property int settingsPanelOut: Math.round((reducedMotion ? 95 : 245) / timeScale)
    readonly property int settingsPanelFadeIn: Math.round((reducedMotion ? 120 : 245) / timeScale)
    readonly property int settingsTooltipDelay: 360
    readonly property int settingsPageIn: Math.round((reducedMotion ? 125 : 310) / timeScale)
    readonly property int settingsPageRevealDelay: Math.round((reducedMotion ? 0 : 36) / timeScale)
    readonly property int settingsPageFadeOut: Math.round((reducedMotion ? 95 : 135) / timeScale)
    readonly property int settingsPageOut: Math.round((reducedMotion ? 95 : 210) / timeScale)
    readonly property int settingsMenuIn: Math.round((reducedMotion ? 100 : 210) / timeScale)
    readonly property int settingsMenuOut: Math.round(110 / timeScale)
    readonly property int settingsFeedback: Math.round(Math.max(125, controlFeedbackDuration) / timeScale)
    readonly property real settingsPanelScale: 0.93
    readonly property real settingsPanelContentOpacity: 0.78
    readonly property real settingsPanelOvershoot: 0.7
    readonly property real settingsMenuScale: 0.96
    readonly property real settingsPressScale: 0.95
    readonly property real settingsHoverScale: 1.07
    readonly property real settingsThumbScale: 1.22
    readonly property int settingsPanelTravel: 24
    readonly property int settingsPanelArrival: Easing.OutBack
    readonly property int settingsPanelDeparture: Easing.InOutCubic
    readonly property int settingsPageTravel: 28
    readonly property int settingsRailNudge: 2
    readonly property int settingsEaseOut: Easing.OutCubic
    readonly property int settingsEaseIn: Easing.InCubic

    // Recorder-specific feedback and placement use the shared island motion above.
    readonly property int osdHold: 1050
    readonly property real recorderDropRate: Settings.value("motion.recorderDropRate", 2)
    readonly property real recorderReturnRate: Settings.value("motion.recorderReturnRate", 3)
    readonly property int recorderHoverGrace: Settings.value("motion.recorderHoverGrace", 400)
    readonly property int recorderFade: Settings.value("motion.recorderFade", 145)
    readonly property int recorderDigit: Settings.value("motion.recorderDigit", 300)
    readonly property int recorderPulse: Settings.value("motion.recorderPulse", 920)
    readonly property real recorderPulseScale: Settings.value("motion.recorderPulseScale", 0.83)
    readonly property real recorderPulseOpacity: Settings.value("motion.recorderPulseOpacity", 0.67)
    readonly property int recorderShake: Settings.value("motion.recorderShake", 400)
    readonly property int recorderShakeDistance: Settings.value("motion.recorderShakeDistance", 7)
    readonly property int recorderGap: Settings.value("motion.recorderGap", 6)
    readonly property int recorderDot: Settings.value("motion.recorderDot", 10)
}
