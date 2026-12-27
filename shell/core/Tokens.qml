pragma Singleton
import QtQuick

QtObject {
    readonly property int dockFootprintWidth: 760
    readonly property int dockFootprintHeight: 460
    readonly property int dockPanelWidth: 556
    readonly property int dockPanelHeight: 362
    readonly property int dockIconSize: Settings.value("dock.iconSize", 28)
    readonly property int dockSpacing: Settings.value("dock.spacing", 8)
    readonly property int dockMargin: Settings.value("dock.margin", 10)
    readonly property int dockRadius: Settings.value("dock.radius", 14)
    readonly property int dockInset: grid * 2
    readonly property int dockCell: dockIconSize + dockInset * 2
    readonly property int dockGridCell: grid * 22
    readonly property int dockHandleLength: grid * 20
    readonly property int dockHandleDepth: grid + 2
    readonly property int dockHintLength: grid * 44
    readonly property int dockDot: grid
    readonly property int dockDragThreshold: grid * 2
    readonly property real dockGapHysteresis: 0.13

    readonly property int overviewColumns: Settings.value("overview.columns", 5)
    readonly property int overviewCount: Settings.value("overview.count", 10)
    readonly property bool overviewShowClose: Settings.value("overview.showClose", true)
    readonly property string overviewFont: pickerFont
    readonly property real overviewScreenFraction: 0.72
    readonly property int overviewMaxWidth: grid * 345
    readonly property int tooltipMaximumTextWidth: grid * 80
    readonly property int overviewInset: grid * 3
    readonly property int overviewGap: grid * 2
    readonly property int overviewIconMaximum: grid * 17
    readonly property real overviewIconRatio: 0.35
    readonly property int overviewNumberSize: grid * 12
    readonly property real overviewEmptyOpacity: 0.48
    readonly property real overviewLiftedOpacity: 0.32
    readonly property int overviewCaptureLimit: grid * 160
    readonly property int overviewDragThreshold: grid * 2
    readonly property string pickerFont: Qt.fontFamilies().includes("SF Compact Display") ? "SF Compact Display" : fontFamily
    readonly property int pickerInset: grid * 4
    readonly property int pickerGap: grid * 2.5
    readonly property int pickerTabsWidth: grid * 42
    readonly property int pickerControlHeight: Math.max(grid * 9, fontBody + grid * 3)
    readonly property int pickerButtonWidth: grid * 19
    readonly property int pickerCardHeight: grid * 38 + Math.max(0, fontBody - grid * 3) * 2
    readonly property int pickerMetadataHeight: fontBody * 2 + grid * 5
    readonly property int pickerPlaceholderIcon: grid * 8
    readonly property int pickerBadgeSize: grid * 7
    readonly property int pickerBadgeIcon: grid * 4
    readonly property int pickerScrollbarGutter: grid * 2
    readonly property int pickerOutline: 1
    readonly property real pickerBadgeShadowOpacity: 0.36

    readonly property int grid: 4
    readonly property int spacing: Settings.value("appearance.spacing", grid)
    readonly property bool islandRespectZone: Settings.value("island.respectZone", false)
    readonly property bool islandNotch: Settings.value("island.notch", false)
    readonly property int radiusSmall: Settings.value("appearance.radiusSmall", grid)
    readonly property int radiusMedium: Settings.value("appearance.radiusMedium", grid * 3)
    readonly property int radiusLarge: Settings.value("appearance.radiusLarge", grid * 5)

    readonly property string fontFamily: Settings.value("appearance.bodyFont", "SF Pro Display")
    readonly property string fontDisplay: Settings.value("appearance.displayFont", "SF Pro Display")
    readonly property int fontClock: fontBody + 2
    readonly property int fontBody: Settings.value("appearance.fontSize", grid * 2.75)
    readonly property int fontCaption: Math.max(9, fontBody - 1)
    readonly property int fontSmall: fontCaption
    readonly property real hairline: grid / 4
    readonly property int islandCompactWidth: Settings.value("island.width", grid * 42)
    readonly property int islandCompactHeight: Settings.value("island.height", grid * 7)
    readonly property int workspacePageSize: 3
    readonly property real workspaceDot: grid * 1.5
    readonly property real workspacePill: grid * 6
    readonly property int notificationWidth: grid * 72
    readonly property int notificationHeight: grid * 14 + Math.max(0, notificationBodyLines - 2) * (fontBody + 2) + Math.max(0, fontBody - 11) * 3
    readonly property int notificationBadge: grid * 8
    readonly property int notificationGap: spacing * 2
    readonly property int notificationLineGap: spacing / 2
    readonly property int notificationBodyLines: Settings.value("notification.bodyLines", 2)
    readonly property int launcherWidth: Settings.value("launcher.width", grid * 80)
    readonly property int launcherMinimumHeight: launcherSearchHeight + launcherRowInset * 2 + launcherRowHeight
    readonly property int launcherMaxRows: Settings.value("launcher.maxResults", 3)
    readonly property int launcherHeight: launcherSearchHeight + launcherRowInset * 2 + launcherRowHeight * launcherMaxRows + launcherStatusHeight
    readonly property int launcherInset: spacing * 4
    readonly property int launcherRowInset: spacing * 2
    readonly property int launcherSearchHeight: grid * 10
    readonly property int launcherRowHeight: Settings.value("launcher.rowHeight", grid * 9)
    readonly property int launcherStatusHeight: grid * 5
    readonly property int launcherProgressWidth: grid * 55
    readonly property int launcherProgressHeight: grid * 8
    readonly property int launcherProgressTrack: grid * 1.5
    readonly property real launcherProgressSegment: 0.32
    readonly property int launcherSearchIcon: iconSize
    readonly property int launcherRowRadius: grid * 2
    readonly property int launcherAppIcon: grid * 6
    readonly property int launcherSearchFont: fontBody + 1
    readonly property int launcherAppFont: fontBody
    readonly property int launcherQueryLimit: Settings.value("launcher.queryLimit", 64)
    readonly property int clipboardWidth: grid * 68
    readonly property int clipboardHeight: grid * 87
    readonly property int clipboardInset: spacing * 3
    readonly property int clipboardGap: spacing * 2
    readonly property int clipboardTabsWidth: grid * 41
    readonly property int clipboardTabsHeight: grid * 7
    readonly property int clipboardRowHeight: grid * 10
    readonly property int clipboardImageRowHeight: grid * 33
    readonly property int clipboardRowPadding: spacing * 2
    readonly property int clipboardBadgeHeight: grid * 5
    readonly property int clipboardBadgeWidth: grid * 7
    readonly property real clipboardBadgeTint: 0.22
    readonly property int clipboardRowGap: spacing
    readonly property int clipboardPreviewPixels: grid * 96
    readonly property int wallpaperWidth: grid * 160
    readonly property int widgetEditorWidth: grid * 156
    readonly property int widgetEditorHeight: grid * 61
    readonly property int widgetShelfControlHeight: grid * 7
    readonly property int widgetPreviewWidth: grid * 37
    readonly property int widgetToolbarHeight: grid * 13
    readonly property int widgetGrid: grid * 6
    readonly property int widgetWidth: grid * 49
    readonly property int widgetHeight: grid * 29
    readonly property int widgetLyricsWidth: grid * 80
    readonly property int widgetLyricsHeight: grid * 50
    readonly property int widgetMinWidth: grid * 37
    readonly property int widgetMinHeight: grid * 28
    readonly property int widgetMaxWidth: grid * 110
    readonly property int widgetMaxHeight: grid * 72
    readonly property int widgetInset: grid * 3
    readonly property int widgetRadius: radiusLarge + grid
    readonly property int widgetValueSize: grid * 11
    readonly property int widgetDisplaySize: grid * 10
    readonly property int widgetTitleSize: fontBody + grid
    readonly property int widgetShapeSize: grid * 16
    readonly property int widgetMeterSize: grid * 4
    readonly property int widgetTransportSize: grid * 7
    readonly property int widgetWeekCellHeight: grid * 8
    readonly property real widgetClockScale: 1.4
    readonly property real widgetClockDigitAdvance: 0.61
    readonly property real widgetClockRowOffset: 0.045
    readonly property int widgetClockShadowRadius: grid * 3
    readonly property real widgetClockShadowSoftness: 0.5
    readonly property real widgetClockShadowOpacity: 0.38
    readonly property int widgetClockShadowOffset: grid
    readonly property string widgetNumberFont: Qt.fontFamilies().includes("NotoSans Nerd Font")
        ? "NotoSans Nerd Font" : fontDisplay
    readonly property int islandMaxWidth: Math.max(islandCompactWidth, notificationWidth, launcherWidth, trayWidth,
        wallpaperWidth, controlWidth, powerWidth, clipboardWidth, mediaGlanceWidth, widgetEditorWidth)
    readonly property int islandMaxHeight: Math.max(islandCompactHeight, notificationHeight, launcherHeight, trayHeight,
        wallpaperHeight, controlPageHeight + islandPageFooter, clipboardHeight, powerBaseHeight + powerStatusHeight, mediaGlanceHeight, widgetEditorHeight)
    readonly property int wallpaperBaseHeight: wallpaperCarouselHeight
    readonly property int wallpaperHeight: wallpaperBaseHeight + wallpaperStatusHeight
    readonly property int wallpaperEmptyHeight: grid * 25
    readonly property int wallpaperCarouselHeight: grid * 28
    readonly property int wallpaperPreviewWidth: grid * 38
    readonly property int wallpaperPreviewHeight: grid * 23
    readonly property int wallpaperPreviewGap: spacing * 2
    readonly property int wallpaperStatusHeight: grid * 6
    readonly property real wallpaperSideScale: 0.70
    readonly property real wallpaperFarScale: 0.59
    readonly property real wallpaperSideFade: 0.35
    readonly property real wallpaperInputLag: 0.35
    readonly property int wallpaperDragThreshold: grid * 8
    readonly property int wallpaperWheelAngle: 120
    readonly property int wallpaperWheelPixels: grid * 12
    readonly property int controlWidth: Settings.value("control.width", grid * 86)
    readonly property int controlPreviewRows: Settings.value("control.previewRows", 2)
    readonly property int islandPageFooter: grid * 6
    readonly property int mediaCoverSize: grid * 17
    readonly property int dashboardInset: grid * 3
    readonly property int dashboardGap: grid * 2
    readonly property int dashboardGlanceHeight: grid * 25
    readonly property int dashboardFocusHeight: grid * 24
    readonly property int dashboardClockSize: Math.max(grid * 8, fontBody * 2.5)
    readonly property int dashboardWeatherSize: grid * 7
    readonly property int dashboardWeatherGlyph: grid * 11
    readonly property int dashboardCalendarHeader: grid * 7
    readonly property int dashboardCalendarDays: grid * 5
    readonly property int dashboardButtonHeight: grid * 6
    readonly property int dashboardDialSize: grid * 14
    readonly property int dashboardDialStroke: grid * 0.75
    readonly property int dashboardDialFont: grid * 4
    readonly property real dashboardTileTint: 0.12
    readonly property int mediaPlayerInset: controlInset + grid
    readonly property int mediaBackdropInset: grid * 2
    readonly property int mediaBackdropResolution: grid * 16
    readonly property int mediaBackdropBlurMax: grid * 4
    readonly property real mediaBackdropOpacity: 0.36
    readonly property real mediaBackdropLyricsOpacity: 0.45
    readonly property int mediaGlanceInset: grid
    readonly property int mediaGlanceSideInset: grid * 2
    readonly property int mediaGlanceGap: grid
    readonly property int mediaGlanceTransport: grid * 5
    readonly property int mediaGlanceSeekTouch: grid * 2
    readonly property real mediaGlanceSeekTrack: mediaSeekTrack / 2
    readonly property int mediaGlanceHeight: Math.max(islandCompactHeight + grid * 3,
        Math.ceil((fontBody + fontCaption) * 1.2) + mediaGlanceInset * 2 + mediaGlanceSeekTouch)
    readonly property int mediaGlanceWidth: islandCompactWidth + grid * 8
    readonly property int mediaFallback: grid * 12
    readonly property int mediaTitle: Math.max(grid * 5, fontBody + grid)
    readonly property int mediaLyricsFont: Math.max(grid * 6, fontBody + grid * 2)
    readonly property int widgetLyricsFont: Math.max(grid * 7, mediaLyricsFont)
    readonly property int widgetLyricsStatusFont: fontBody + grid
    readonly property real widgetLyricsWordGap: grid * 1.5
    readonly property real widgetLyricsPendingOpacity: 0.72
    readonly property int widgetLyricsMarker: grid * 2
    readonly property int widgetLyricsMarkerInset: grid * 5
    readonly property int widgetLyricsCascadeInset: grid * 6
    readonly property real widgetLyricsCascadeSize: 0.90
    readonly property int widgetLyricsCascadeGap: grid * 4
    readonly property int mediaLyricsInset: grid * 4
    readonly property int mediaLyricsGap: grid * 5
    readonly property int mediaLyricsFade: grid * 5
    readonly property int mediaLyricsBlurMax: grid * 2
    readonly property real mediaLyricsWordGap: grid
    readonly property real mediaLyricsTintAlpha: 0.10
    readonly property int mediaActionHeight: grid * 8
    readonly property int mediaActionIcon: grid * 3 + hairline * 2
    readonly property int mediaQueueRowHeight: Math.max(grid * 10, fontBody + fontCaption + grid * 3)
    readonly property int mediaSpectrumBands: 24
    readonly property real mediaSpectrumGap: grid * 0.75
    readonly property int desktopSpectrumReferenceWidth: 1920
    readonly property real desktopSpectrumSideInsetRatio: 0.018
    readonly property real desktopSpectrumBottomInsetRatio: 0.015
    readonly property real mediaSpectrumFloor: grid
    readonly property int mediaEntranceTravel: grid * 1.5
    readonly property int mediaTransport: grid * 9
    readonly property int mediaTransportPrimary: grid * 12
    readonly property int mediaSeekTouch: grid * 5
    readonly property int mediaSeekTrack: grid
    readonly property real mediaSeekWaveAmplitude: grid * 0.75
    readonly property int mediaSeekWaveLength: grid * 9
    readonly property int mediaSeekHandle: grid * 2 + hairline * 2
    readonly property int controlInset: spacing * 3
    readonly property int controlGap: spacing * 2
    readonly property int controlHeaderHeight: grid * 7
    readonly property int controlTileHeight: grid * 12
    readonly property int controlBadge: grid * 8
    readonly property int controlLevelHeight: grid * 12
    readonly property int mixerPageTravel: grid * 7
    readonly property int mixerRevealTravel: grid * 2
    readonly property int controlLabelTop: grid * 1.5
    readonly property int controlLabelFont: fontBody + 1
    readonly property int controlTimeFont: fontBody + 5
    readonly property int controlTrackTop: grid * 6
    readonly property int controlTrackHeight: grid * 4
    readonly property int controlTrackIcon: grid * 3
    readonly property int controlIconButton: grid * 5
    readonly property int controlNotificationTop: grid * 6
    readonly property int controlNotificationRow: grid * 13
    readonly property int controlNotificationBadge: grid * 7
    readonly property int notificationHistoryHeader: Math.max(grid * 10, fontBody + grid * 5)
    readonly property int notificationHistoryAction: Math.max(grid * 7, fontBody + grid * 3)
    readonly property int controlStatusHeight: grid * 4
    readonly property int controlStatusSpace: controlGap + controlStatusHeight
    readonly property int controlRadioRow: grid * 11 + Math.max(0, fontBody - 11) * 2
    readonly property int controlFixedHeight: controlInset * 2 + controlHeaderHeight + controlTileHeight * 2
        + controlLevelHeight * 2 + controlGap * 4
    readonly property int controlPageHeight: controlFixedHeight + controlNotificationTop + controlNotificationRow * 2
        + grid * 3 + controlGap + controlStatusSpace
    readonly property int batteryPowerGap: spacing * 3
    readonly property int batteryPowerInset: spacing * 3
    readonly property int batteryPowerRow: Math.max(grid * 9, fontBody + grid * 5)
    readonly property int batteryPowerChargeFont: Math.max(grid * 11, fontBody * 2)
    readonly property int batteryPowerBadge: grid * 12
    readonly property int batteryPowerIcon: grid * 7
    readonly property int batteryPowerMeter: grid * 1.5
    readonly property int batteryPowerDivider: grid * 3
    readonly property int batteryPowerPageHeight: grid * 85 + Math.max(0, fontBody - grid * 3) * 3
    readonly property int powerWidth: grid * 80
    readonly property int powerInset: spacing * 3
    readonly property int powerGap: spacing * 2
    readonly property int powerTileHeight: grid * 20
    readonly property int powerIconSize: grid * 5
    readonly property int powerConfirmWidth: grid * 24
    readonly property int powerConfirmHeight: grid * 8
    readonly property int powerStatusHeight: grid * 6
    readonly property int powerBaseHeight: powerTileHeight + powerInset * 2
    readonly property int islandTopGap: islandNotch ? 0 : Settings.value("island.gap", grid)
    readonly property int islandInset: Settings.value("island.padding", grid * 3)
    readonly property int windowPadding: grid
    readonly property int iconSize: grid * 4
    readonly property int iconGap: spacing
    readonly property int batteryWidth: grid * 5
    readonly property int batteryHeight: grid * 2.5
    readonly property color lockBaseColor: "#11131a"
    readonly property color lockDefaultInk: "#edeeee"
    readonly property color lockFailureColor: "#e65b67"
    readonly property int lockBackdropBlurMax: grid * 12
    readonly property int lockClockBlurMax: grid * 6
    readonly property int lockSidePadding: grid * 5
    readonly property real lockClockScreenShare: 0.235
    readonly property real lockClockTracking: 0.025
    readonly property int lockGlyphPadding: grid * 5
    readonly property int lockMaximumDots: Settings.value("lock.maximumDots", 12)

    readonly property int captureWidth: grid * 76
    readonly property int captureInset: spacing * 2
    readonly property int captureGap: spacing
    readonly property int captureTileHeight: grid * 13
    readonly property int captureStatusHeight: grid * 5
    readonly property int captureGlyphSize: grid * 5
    readonly property real captureGlyphStroke: grid * 0.4
    readonly property int captureMark: grid * 3
    readonly property int captureMinimum: grid
    readonly property int captureGridMinimum: grid * 12
    readonly property int captureCorner: grid * 3
    readonly property int captureCursorSize: grid * 4
    readonly property real captureCursorStroke: hairline
    readonly property int captureWindowRadius: grid * 2
    readonly property int captureWindowStroke: grid / 2
    readonly property real captureDim: 0.46
    readonly property real captureGridOpacity: 0.24
    readonly property int settingsWidth: 936
    readonly property int settingsHeight: 644
    readonly property int settingsRailWidth: 234
    readonly property int settingsRailCompact: 64
    readonly property int settingsCompactBreakpoint: 690
    readonly property int settingsWindowInset: 20
    readonly property int settingsWindowRadius: 24
    readonly property int settingsPageInset: grid * 5
    readonly property int settingsHeroHeight: 154
    readonly property int settingsRowHeight: 45
    readonly property int settingsSliderHeight: 61
    readonly property int settingsControlHeight: 30
    readonly property int settingsFieldWidth: 235
    readonly property int settingsIconBadge: 32
    readonly property int settingsHeroBadge: 54
    readonly property int settingsTitleFont: grid * 5.75
    readonly property int settingsLabelFont: grid * 3.5
    readonly property int settingsCaptionFont: grid * 3
    readonly property int settingsSliderTrack: 10
    readonly property int settingsSliderThumb: 14
    readonly property int settingsToggleWidth: 40
    readonly property int settingsToggleHeight: 23
    readonly property int settingsDisplayHeight: grid * 32
    readonly property int settingsDisplayGap: grid
    readonly property int settingsDisplayPillWidth: grid * 13
    readonly property int settingsDisplayPillHeight: grid * 5

    readonly property int desktopWidth: grid * 95
    readonly property int desktopHeight: grid * 45
    readonly property int desktopTile: grid * 8
    readonly property int trayWidth: Math.max(trayMenuWidth, controlInset * 2
        + trayAppWidth * trayVisibleApps + trayAppGap * (trayVisibleApps - 1))
    readonly property int trayMenuWidth: grid * 84
    readonly property int trayEmptyWidth: grid * 52
    readonly property int trayHeight: grid * 71 + Math.max(0, fontBody - grid * 3) * 3
    readonly property int trayVisibleApps: 4
    readonly property int trayAppWidth: grid * 26
    readonly property int trayAppGap: spacing * 2
    readonly property int trayAppHeight: trayAppIconTile + fontBody + grid * 3
    readonly property int trayDescriptionSpace: fontCaption + grid * 2
    readonly property int trayCarouselHeight: trayHeaderSpace + trayAppHeight
    readonly property int trayAction: Math.max(grid * 8, fontBody + grid * 4)
    readonly property int trayIconTile: grid * 7
    readonly property int trayAppIconTile: grid * 11
    readonly property int trayAppIcon: grid * 8
    readonly property int trayHeaderSpace: controlInset * 2 + trayAction + controlGap
    readonly property int desktopMedia: grid * 13
    readonly property int feedbackMargin: spacing * 4
    readonly property int osdWidth: Math.max(grid * 50, fontBody * 12)
    readonly property int osdHeight: Math.max(islandCompactHeight + grid * 4, fontBody + grid * 8)
    readonly property int osdSeedWidth: grid * 8
    readonly property int osdInset: grid * 4
    readonly property int osdGap: grid * 3
    readonly property int osdIcon: grid * 5
    readonly property int osdTrack: grid

    readonly property int recorderSurface: grid * 140
    readonly property int recorderSettingsWidth: grid * 95
    readonly property int recorderIdleWidth: Math.min(grid * 38, islandCompactWidth - grid * 4)
    readonly property int recorderClockWidth: grid * 26
    readonly property int recorderHoverWidth: grid * 54
    readonly property int recorderPillHeight: Math.max(grid * 7, fontClock + grid * 2)
    readonly property int recorderButton: grid * 6
    readonly property int recorderIconSize: grid * 3.5
    readonly property int recorderIndicatorInset: grid * 2.5
    readonly property int recorderDropSeed: grid * 1.5
    readonly property int recorderInset: spacing * 2
    readonly property int recorderRow: Math.max(grid * 7, fontBody + grid * 3)
    readonly property color recorderSignal: "#f45d61"
}
