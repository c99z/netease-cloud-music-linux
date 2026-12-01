pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// Cinematic, flicker-free, album-driven dynamic stage backdrop with 6 cross-fading themes:
//   - "liquid"  : 液态流光 (silky rolling album color clouds)
//   - "aurora"  : 极光绸带 (sweeping multi-layer oblique light curtains)
//   - "caustic" : 棱镜光束 (theatrical volumetric stage spotlights + drifting caustic rings)
//   - "bokeh"   : 散景星尘 (depth-of-field floating bokeh orbs + graceful shooting stars)
//   - "wave"    : 声浪山峦 (3-layer real-time 16-band audio spectrum silk horizon)
//   - "nebula"  : 星云流光 (deep swirling dual-vortex nebula + flowing cosmic dust streams)
//
// All audio reactivity uses smooth organic momentum (flow velocity surge, wave amplitude,
// spotlight sweep, parallax drift) rather than harsh luminance strobing.
Item {
    id: backdrop
    property url source
    property bool playing: false
    property bool active: true
    property string flowStyle: "liquid"     // "liquid" | "aurora" | "caustic" | "bokeh" | "wave" | "nebula"
    property string weatherEffect: "none"   // "none" | "snow" | "rain" | "petals" | "embers" | "ink" | "cyber"
    property url sceneImageUrl: ""          // Optional AI-generated atmospheric scene painting
    property real speed: 1.0                // 0.55 | 1.0 | 1.75
    property real deckCenterXRatio: 0.28

    // Real-time audio inputs from Library.analyzer (0..1)
    property real audioEnergy: 0.0
    property real audioBass: 0.0
    property real audioMid: 0.0
    property real audioHigh: 0.0
    property real beatPulse: 0.0
    property var audioBands: []
    property real reactivity: 0.45
    property bool kineticFocus: false

    readonly property color primaryAccent: liveC1
    readonly property color secondaryAccent: liveC2
    readonly property color tertiaryAccent: liveC3
    readonly property bool showingAiScene: aiSceneA.opacity > 0.08 || aiSceneB.opacity > 0.08

    // Heavily smoothed cinematic audio envelopes (prevents any harsh flickering!)
    property real smoothEnergy: 0.0
    property real smoothBass: 0.0
    property real smoothMid: 0.0
    property real smoothHigh: 0.0
    property real smoothBeat: 0.0

    readonly property real driveBass: Math.min(1.2, smoothBass * reactivity)
    readonly property real driveMid: Math.min(1.2, smoothMid * reactivity)
    readonly property real driveHigh: Math.min(1.2, smoothHigh * reactivity)
    readonly property real driveEnergy: Math.min(1.2, smoothEnergy * reactivity)

    clip: true

    CoverPalette {
        id: coverPalette
        source: backdrop.source
    }

    // Smooth liquid cross-fade between tracks' extracted palettes
    property color liveBase: coverPalette.base
    property color liveC1: coverPalette.color1
    property color liveC2: coverPalette.color2
    property color liveC3: coverPalette.color3
    property color liveC4: coverPalette.color4
    property color liveC5: coverPalette.color5

    Behavior on liveBase { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    Behavior on liveC1 { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    Behavior on liveC2 { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    Behavior on liveC3 { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    Behavior on liveC4 { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }
    Behavior on liveC5 { ColorAnimation { duration: 1100; easing.type: Easing.InOutCubic } }

    property real flowTime: 0
    property real currentVelocity: 1.0

    function tintLift(c, k) {
        return Qt.rgba(c.r + (1 - c.r) * k, c.g + (1 - c.g) * k, c.b + (1 - c.b) * k, 1.0)
    }

    // Base fill
    Rectangle {
        anchors.fill: parent
        color: backdrop.liveBase
    }

    // =========================================================================
    // LAYER 1: 220x128 PURE-GPU SOFT ATMOSPHERIC FIELD (SMOOTH CROSS-FADING)
    // =========================================================================
    Item {
        id: gpuStage
        width: 220
        height: 128
        anchors.centerIn: parent
        scale: Math.max(backdrop.width / width, backdrop.height / height) + 0.04

        Item {
            id: lowResScene
            anchors.fill: parent
            visible: false
            layer.enabled: true
            layer.smooth: true

            Rectangle {
                anchors.fill: parent
                color: backdrop.liveBase
            }

            // -----------------------------------------------------------------
            // BASE FIELD A: LIQUID CLOUDS (used by "liquid", and softly under "bokeh")
            // -----------------------------------------------------------------
            Item {
                id: liquidGroup
                anchors.fill: parent
                opacity: backdrop.flowStyle === "liquid" ? 1.0
                       : backdrop.flowStyle === "bokeh" ? 0.72 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

                Rectangle {
                    width: 148; height: 110; radius: 55
                    color: backdrop.liveC1
                    opacity: Math.min(0.92, 0.76 + backdrop.driveBass * 0.14)
                    scale: 1.0 + backdrop.driveBass * 0.16
                    x: (0.50 + Math.sin(backdrop.flowTime * 0.52) * 0.36) * 220 - width / 2
                    y: (0.48 + Math.cos(backdrop.flowTime * 0.40) * 0.34) * 128 - height / 2
                    rotation: backdrop.flowTime * 16
                }
                Rectangle {
                    width: 142; height: 96; radius: 48
                    color: backdrop.liveC2
                    opacity: Math.min(0.90, 0.70 + backdrop.driveMid * 0.15)
                    scale: 1.0 + backdrop.driveMid * 0.14
                    x: (0.52 + Math.cos(backdrop.flowTime * 0.46 + 1.4) * 0.38) * 220 - width / 2
                    y: (0.50 + Math.sin(backdrop.flowTime * 0.58 + 0.6) * 0.34) * 128 - height / 2
                    rotation: -backdrop.flowTime * 14
                }
                Rectangle {
                    width: 136; height: 102; radius: 51
                    color: backdrop.liveC3
                    opacity: Math.min(0.86, 0.66 + backdrop.driveBass * 0.14)
                    x: (0.48 + Math.sin(backdrop.flowTime * 0.64 + 2.8) * 0.35) * 220 - width / 2
                    y: (0.52 + Math.cos(backdrop.flowTime * 0.50 + 2.1) * 0.35) * 128 - height / 2
                    rotation: backdrop.flowTime * 12 + 45
                }
                Rectangle {
                    width: 104; height: 74; radius: 37
                    color: backdrop.liveC4
                    opacity: Math.min(0.84, 0.54 + backdrop.driveHigh * 0.22)
                    x: (0.50 + Math.cos(backdrop.flowTime * 0.75 + 4.1) * 0.34) * 220 - width / 2
                    y: (0.46 + Math.sin(backdrop.flowTime * 0.68 + 3.2) * 0.30) * 128 - height / 2
                    rotation: -backdrop.flowTime * 20
                }
                Rectangle {
                    width: 120; height: 80; radius: 40
                    color: backdrop.liveC5
                    opacity: Math.min(0.78, 0.50 + backdrop.driveMid * 0.16)
                    x: (0.45 + Math.sin(backdrop.flowTime * 0.42 + 5.0) * 0.40) * 220 - width / 2
                    y: (0.54 + Math.cos(backdrop.flowTime * 0.56 + 4.5) * 0.32) * 128 - height / 2
                    rotation: backdrop.flowTime * 18
                }
                Rectangle {
                    width: 124; height: 96; radius: 48
                    color: "#04050a"
                    opacity: 0.66
                    x: (0.50 + Math.sin(backdrop.flowTime * 0.45 + 2.2) * 0.34) * 220 - width / 2
                    y: (0.50 + Math.cos(backdrop.flowTime * 0.38 + 1.0) * 0.30) * 128 - height / 2
                    rotation: backdrop.flowTime * 10
                }
            }

            // -----------------------------------------------------------------
            // BASE FIELD B: AURORA CURTAINS (used by "aurora", and softly under "wave")
            // -----------------------------------------------------------------
            Item {
                id: auroraGroup
                anchors.fill: parent
                opacity: backdrop.flowStyle === "aurora" ? 1.0
                       : backdrop.flowStyle === "wave" ? 0.68 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

                Repeater {
                    model: 5
                    delegate: Rectangle {
                        id: ribbon
                        required property int index
                        readonly property color bandColor: index === 0 ? backdrop.liveC1
                            : index === 1 ? backdrop.liveC2
                            : index === 2 ? backdrop.liveC3
                            : index === 3 ? backdrop.liveC4 : backdrop.liveC5
                        readonly property real phase: backdrop.flowTime * (0.56 + index * 0.11) + index * 1.45
                        readonly property real drive: index % 3 === 0 ? backdrop.driveBass
                            : index % 3 === 1 ? backdrop.driveMid : backdrop.driveHigh
                        width: 300
                        height: (24 + (index % 2) * 10) * (1.0 + drive * 0.28)
                        radius: height / 2
                        x: -40 + Math.sin(phase * 0.65) * 34
                        y: (8 + index * 24) + Math.sin(phase) * (14 + drive * 8)
                        rotation: -16 + Math.cos(phase * 0.72) * 14
                        opacity: Math.min(0.88, 0.58 + drive * 0.20)
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "transparent" }
                            GradientStop { position: 0.22; color: ribbon.bandColor }
                            GradientStop { position: 0.78; color: ribbon.bandColor }
                            GradientStop { position: 1.0; color: "transparent" }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // BASE FIELD C: CAUSTIC / PRISM CORE (used by "caustic")
            // -----------------------------------------------------------------
            Item {
                id: causticGroup
                anchors.fill: parent
                opacity: backdrop.flowStyle === "caustic" ? 1.0 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }
                readonly property real ox: 220 * backdrop.deckCenterXRatio
                readonly property real oy: 128 * 0.50

                Repeater {
                    model: 4
                    delegate: Item {
                        id: petal
                        required property int index
                        readonly property color beamColor: index === 0 ? backdrop.liveC1
                            : index === 1 ? backdrop.liveC2
                            : index === 2 ? backdrop.liveC3 : backdrop.liveC4
                        x: causticGroup.ox
                        y: causticGroup.oy
                        rotation: (backdrop.flowTime * (index % 2 === 0 ? 22 : -16) + index * 90) % 360
                        Rectangle {
                            x: -10
                            y: -(20 + backdrop.driveBass * 6)
                            width: 152 + backdrop.driveEnergy * 24
                            height: 40 + backdrop.driveBass * 12
                            radius: height / 2
                            opacity: Math.min(0.88, 0.62 + backdrop.driveEnergy * 0.18)
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: petal.beamColor }
                                GradientStop { position: 0.55; color: Qt.rgba(petal.beamColor.r, petal.beamColor.g, petal.beamColor.b, 0.32) }
                                GradientStop { position: 1.0; color: "transparent" }
                            }
                        }
                    }
                }

                Repeater {
                    model: 3
                    delegate: Rectangle {
                        required property int index
                        readonly property real p: ((backdrop.flowTime * 0.22) + index / 3.0) % 1.0
                        readonly property real d: 42 + p * 265
                        readonly property color ringColor: index === 0 ? backdrop.liveC2
                            : index === 1 ? backdrop.liveC3 : backdrop.liveC4
                        width: d; height: d; radius: d / 2
                        x: causticGroup.ox - d / 2
                        y: causticGroup.oy - d / 2
                        color: "transparent"
                        border.width: Math.max(4, 13 * (1 - p * 0.45))
                        border.color: ringColor
                        opacity: Math.sin(p * Math.PI) * (0.38 + backdrop.driveEnergy * 0.18)
                    }
                }
            }

            // -----------------------------------------------------------------
            // BASE FIELD D: DEEP SWIRLING NEBULA (used by "nebula")
            // -----------------------------------------------------------------
            Item {
                id: nebulaGroup
                anchors.fill: parent
                opacity: backdrop.flowStyle === "nebula" ? 1.0 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

                // Dual orbiting cosmic clouds
                Repeater {
                    model: 6
                    delegate: Rectangle {
                        required property int index
                        readonly property real angle: backdrop.flowTime * (0.38 + (index % 3) * 0.12) + index * 1.05
                        readonly property real rad: 28 + (index % 3) * 26 + backdrop.driveBass * 10
                        readonly property color c: index === 0 ? backdrop.liveC1
                            : index === 1 ? backdrop.liveC2
                            : index === 2 ? backdrop.liveC3
                            : index === 3 ? backdrop.liveC4
                            : index === 4 ? backdrop.liveC5 : backdrop.liveC2
                        width: 122 - (index % 3) * 18
                        height: 64 + (index % 2) * 22
                        radius: height / 2
                        color: c
                        opacity: 0.62 + backdrop.driveEnergy * 0.18
                        x: 110 + Math.cos(angle) * rad * 1.35 - width / 2
                        y: 64 + Math.sin(angle * 0.85) * rad * 0.85 - height / 2
                        rotation: angle * 57.3
                    }
                }

                // Deep space core for contrast
                Rectangle {
                    anchors.centerIn: parent
                    width: 82; height: 82; radius: 41
                    color: "#05060c"
                    opacity: 0.56
                }
            }
        }

        // Single GPU blur pass at tiny 220x128 resolution — zero strobing!
        MultiEffect {
            anchors.fill: parent
            source: lowResScene
            autoPaddingEnabled: false
            blurEnabled: true
            blur: backdrop.flowStyle === "liquid" || backdrop.flowStyle === "bokeh" ? 1.0
                : backdrop.flowStyle === "aurora" || backdrop.flowStyle === "wave" ? 0.84 : 0.74
            blurMax: 52
            saturation: Math.min(0.48, 0.22 + backdrop.driveEnergy * 0.20)
            smooth: true
        }
    }

    // =========================================================================
    // LAYER 2A: DEPTH-OF-FIELD BOKEH ORBS & SHOOTING STARS ("bokeh")
    // =========================================================================
    Item {
        id: bokehLayer
        anchors.fill: parent
        opacity: backdrop.flowStyle === "bokeh" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 18
            delegate: Rectangle {
                id: orb
                required property int index
                readonly property real depth: 0.35 + ((index * 37) % 65) / 100.0
                readonly property real baseD: (22 + (index % 5) * 26) * depth
                readonly property real speedY: 0.022 + depth * 0.032
                readonly property real progressY: ((backdrop.flowTime * speedY) + ((index * 19) % 100) / 100.0) % 1.0
                readonly property real baseX: ((index * 61 + 13) % 100) / 100.0
                readonly property color tint: index % 5 === 0 ? backdrop.liveC1
                    : index % 5 === 1 ? backdrop.liveC2
                    : index % 5 === 2 ? backdrop.liveC3
                    : index % 5 === 3 ? backdrop.liveC4 : backdrop.liveC5

                width: baseD * (1.0 + backdrop.driveMid * 0.16)
                height: width
                radius: width / 2
                x: backdrop.width * baseX + Math.sin(backdrop.flowTime * (0.4 + depth * 0.4) + index) * (28 * depth) - width / 2
                y: backdrop.height * (1.12 - progressY * 1.24) - height / 2
                color: Qt.rgba(tint.r, tint.g, tint.b, 0.14 + depth * 0.10)
                border.width: depth > 0.65 ? 1.5 : 1.0
                border.color: Qt.rgba(1, 1, 1, 0.10 + backdrop.driveHigh * 0.12)
                opacity: Math.sin(progressY * Math.PI) * (0.45 + depth * 0.45)

                // Soft luminous inner core
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.42
                    height: width
                    radius: width / 2
                    color: "#ffffff"
                    opacity: 0.14 + backdrop.driveHigh * 0.12
                }
            }
        }

        // 2 graceful diagonal shooting star glints gliding across the sky
        Repeater {
            model: 2
            delegate: Item {
                required property int index
                readonly property real cycle: ((backdrop.flowTime * (0.14 + index * 0.04)) + index * 0.52) % 1.0
                readonly property bool flying: cycle < 0.24
                readonly property real t: flying ? (cycle / 0.24) : 0.0
                visible: flying
                x: backdrop.width * (0.12 + index * 0.36 + t * 0.42)
                y: backdrop.height * (0.08 + index * 0.16 + t * 0.26)
                rotation: 31
                opacity: Math.sin(t * Math.PI) * 0.72

                Rectangle {
                    width: 110 + index * 35
                    height: 2
                    radius: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.78; color: "#aaffffff" }
                        GradientStop { position: 1.0; color: "#ffffff" }
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2B: REAL-TIME 16-BAND AUDIO SPECTRUM SILK HORIZON ("wave")
    // =========================================================================
    Item {
        id: waveLayer
        anchors.fill: parent
        opacity: backdrop.flowStyle === "wave" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

        Canvas {
            id: waveCanvas
            anchors.fill: parent
            renderTarget: Canvas.FramebufferObject
            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                ctx.clearRect(0, 0, w, h)
                if (w <= 0 || h <= 0)
                    return

                const bands = backdrop.audioBands
                const nBands = (bands && bands.length > 0) ? bands.length : 16
                const t = backdrop.flowTime
                const react = backdrop.reactivity

                const layers = [
                    { baseY: h * 0.76, amp: h * 0.24, col: backdrop.liveC3, alpha: 0.26, strokeA: 0.42, phase: 0.0, speed: 1.0 },
                    { baseY: h * 0.82, amp: h * 0.20, col: backdrop.liveC2, alpha: 0.32, strokeA: 0.56, phase: 1.7, speed: 1.35 },
                    { baseY: h * 0.88, amp: h * 0.16, col: backdrop.liveC1, alpha: 0.40, strokeA: 0.72, phase: 3.1, speed: 1.7 }
                ]

                for (let L = 0; L < layers.length; ++L) {
                    const cfg = layers[L]
                    const pts = 20
                    const xs = []
                    const ys = []
                    for (let i = 0; i <= pts; ++i) {
                        const frac = i / pts
                        // Mirror spectrum symmetrically from center outward so silhouette looks grand & balanced
                        const distCenter = Math.abs(frac - 0.5) * 2.0
                        const bIdx = Math.min(nBands - 1, Math.floor(distCenter * (nBands - 1)))
                        const rawVal = (bands && bands.length > bIdx) ? Number(bands[bIdx]) : 0.0
                        const env = Math.sin(frac * Math.PI) // tapered smoothly at left/right edges
                        const organicWave = (Math.sin(frac * 7.0 + t * cfg.speed + cfg.phase) * 0.5 + 0.5)
                                          * (0.14 + backdrop.driveEnergy * 0.20)
                        const audioLift = rawVal * (0.65 + 0.35 * react) * (1.0 - L * 0.14)
                        const heightPx = (organicWave + audioLift) * cfg.amp * (0.28 + 0.72 * env)
                        xs.push(frac * w)
                        ys.push(cfg.baseY - heightPx)
                    }

                    // Fill under smooth quadratic spline
                    ctx.beginPath()
                    ctx.moveTo(0, h)
                    ctx.lineTo(xs[0], ys[0])
                    for (let i = 1; i < pts; ++i) {
                        const xc = (xs[i] + xs[i + 1]) * 0.5
                        const yc = (ys[i] + ys[i + 1]) * 0.5
                        ctx.quadraticCurveTo(xs[i], ys[i], xc, yc)
                    }
                    ctx.lineTo(xs[pts], ys[pts])
                    ctx.lineTo(w, h)
                    ctx.closePath()

                    const g = ctx.createLinearGradient(0, cfg.baseY - cfg.amp, 0, h)
                    const c = cfg.col
                    g.addColorStop(0.0, Qt.rgba(c.r, c.g, c.b, cfg.alpha))
                    g.addColorStop(0.7, Qt.rgba(c.r, c.g, c.b, cfg.alpha * 0.35))
                    g.addColorStop(1.0, Qt.rgba(c.r, c.g, c.b, 0.02))
                    ctx.fillStyle = g
                    ctx.fill()

                    // Luminous crest hairline
                    ctx.beginPath()
                    ctx.moveTo(xs[0], ys[0])
                    for (let i = 1; i < pts; ++i) {
                        const xc = (xs[i] + xs[i + 1]) * 0.5
                        const yc = (ys[i] + ys[i + 1]) * 0.5
                        ctx.quadraticCurveTo(xs[i], ys[i], xc, yc)
                    }
                    ctx.lineTo(xs[pts], ys[pts])
                    const lit = backdrop.tintLift(c, 0.45)
                    ctx.strokeStyle = Qt.rgba(lit.r, lit.g, lit.b, cfg.strokeA)
                    ctx.lineWidth = L === 2 ? 2.2 : 1.5
                    ctx.stroke()
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2C: THEATRICAL VOLUMETRIC STAGE SPOTLIGHTS ("caustic")
    // =========================================================================
    Item {
        id: prismLayer
        anchors.fill: parent
        opacity: backdrop.flowStyle === "caustic" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 4
            delegate: Item {
                id: spot
                required property int index
                readonly property bool fromLeft: index % 2 === 0
                readonly property color beamTint: index === 0 ? backdrop.liveC1
                    : index === 1 ? backdrop.liveC2
                    : index === 2 ? backdrop.liveC4 : backdrop.liveC3
                readonly property real sweep: Math.sin(backdrop.flowTime * (0.42 + index * 0.11) + index * 1.7)
                x: fromLeft ? backdrop.width * (0.08 + index * 0.08) : backdrop.width * (0.92 - (index - 1) * 0.08)
                y: -40
                rotation: (fromLeft ? -26 : 26) + sweep * 24

                Rectangle {
                    x: -width / 2
                    y: 0
                    width: (110 + (spot.index % 2) * 55) * (1.0 + backdrop.driveEnergy * 0.22)
                    height: Math.max(backdrop.width, backdrop.height) * 1.25
                    radius: width / 2
                    opacity: 0.16 + backdrop.driveMid * 0.10
                    gradient: Gradient {
                        GradientStop { position: 0.00; color: spot.beamTint }
                        GradientStop { position: 0.52; color: Qt.rgba(spot.beamTint.r, spot.beamTint.g, spot.beamTint.b, 0.22) }
                        GradientStop { position: 1.00; color: "transparent" }
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2D: COSMIC NEBULA STARLIGHT STREAMS ("nebula")
    // =========================================================================
    Item {
        id: nebulaStarLayer
        anchors.fill: parent
        opacity: backdrop.flowStyle === "nebula" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1200; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 28
            delegate: Rectangle {
                required property int index
                readonly property real orbitR: 0.14 + ((index * 29) % 72) / 100.0
                readonly property real speedR: (index % 2 === 0 ? 1 : -1) * (0.14 + (index % 5) * 0.055)
                readonly property real ang: backdrop.flowTime * speedR + index * 0.78
                readonly property real sz: 2.5 + (index % 4) * 2.0
                readonly property color starCol: index % 3 === 0 ? "#ffffff"
                    : index % 3 === 1 ? backdrop.tintLift(backdrop.liveC2, 0.45)
                    : backdrop.tintLift(backdrop.liveC4, 0.45)

                width: sz * (1.4 + backdrop.driveEnergy * 1.6)
                height: sz
                radius: sz / 2
                color: starCol
                opacity: 0.24 + (index % 4) * 0.10 + backdrop.driveHigh * 0.24
                x: backdrop.width * 0.5 + Math.cos(ang) * backdrop.width * 0.52 * orbitR - width / 2
                y: backdrop.height * 0.5 + Math.sin(ang) * backdrop.height * 0.52 * orbitR - height / 2
                rotation: ang * 57.3 + 90
            }
        }
    }

    // =========================================================================
    // LAYER 2.5: AI-GENERATED ATMOSPHERIC SCENE PAINTING (2.2s CROSS-FADE + KEN BURNS)
    // =========================================================================
    Item {
        id: aiSceneStage
        anchors.fill: parent
        property int activeSlot: 0
        property url slotASource: ""
        property url slotBSource: ""

        function updateScene(url) {
            const s = String(url || "")
            if (!s.length) {
                activeSlot = -1
                return
            }
            if (activeSlot === 0 && String(slotASource) === s)
                return
            if (activeSlot === 1 && String(slotBSource) === s)
                return
            const next = (activeSlot === 0) ? 1 : 0
            if (next === 0)
                slotASource = url
            else
                slotBSource = url
            activeSlot = next
        }

        Connections {
            target: backdrop
            function onSceneImageUrlChanged() { aiSceneStage.updateScene(backdrop.sceneImageUrl) }
        }
        Component.onCompleted: updateScene(backdrop.sceneImageUrl)

        Image {
            id: aiSceneA
            anchors.centerIn: parent
            width: parent.width * 1.14
            height: parent.height * 1.14
            source: aiSceneStage.slotASource
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: true
            opacity: (aiSceneStage.activeSlot === 0 && status === Image.Ready && String(backdrop.sceneImageUrl).length > 0) ? 1.0 : 0.0
            visible: opacity > 0.005
            scale: 1.02 + Math.sin(backdrop.flowTime * 0.08) * 0.04 + backdrop.driveBass * 0.025
            anchors.horizontalCenterOffset: Math.sin(backdrop.flowTime * 0.06) * 18
            anchors.verticalCenterOffset: Math.cos(backdrop.flowTime * 0.05) * 12
            Behavior on opacity { NumberAnimation { duration: 2000; easing.type: Easing.InOutCubic } }
        }

        Image {
            id: aiSceneB
            anchors.centerIn: parent
            width: parent.width * 1.14
            height: parent.height * 1.14
            source: aiSceneStage.slotBSource
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            smooth: true
            mipmap: true
            opacity: (aiSceneStage.activeSlot === 1 && status === Image.Ready && String(backdrop.sceneImageUrl).length > 0) ? 1.0 : 0.0
            visible: opacity > 0.005
            scale: 1.02 + Math.cos(backdrop.flowTime * 0.08) * 0.04 + backdrop.driveBass * 0.025
            anchors.horizontalCenterOffset: Math.cos(backdrop.flowTime * 0.06) * 18
            anchors.verticalCenterOffset: Math.sin(backdrop.flowTime * 0.05) * 12
            Behavior on opacity { NumberAnimation { duration: 2000; easing.type: Easing.InOutCubic } }
        }
    }

    // =========================================================================
    // LAYER 2.8: 6 ATMOSPHERIC WEATHER / GENRE OVERLAYS (AGENT-DRIVEN OR MANUAL)
    // =========================================================================

    // 1) SNOW / ICE CRYSTALS ("snow")
    Item {
        id: snowLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "snow" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1100; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 30
            delegate: Rectangle {
                required property int index
                readonly property real depth: 0.35 + ((index * 31) % 65) / 100.0
                readonly property real p: ((backdrop.flowTime * (0.045 + depth * 0.065)) + ((index * 23) % 100) / 100.0) % 1.0
                readonly property real baseX: ((index * 67 + 11) % 100) / 100.0
                width: (3.2 + (index % 4) * 2.2) * depth
                height: width
                radius: width / 2
                color: index % 4 === 0 ? "#d9f4ff" : "#ffffff"
                opacity: Math.sin(p * Math.PI) * (0.35 + depth * 0.50)
                x: backdrop.width * baseX + Math.sin(backdrop.flowTime * (0.7 + depth * 0.5) + index) * (36 * depth)
                y: backdrop.height * (-0.06 + p * 1.12)
            }
        }
    }

    // 2) SLANTED LUMINOUS RAIN ("rain")
    Item {
        id: rainLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "rain" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 36
            delegate: Rectangle {
                required property int index
                readonly property real depth: 0.45 + ((index * 29) % 55) / 100.0
                readonly property real p: ((backdrop.flowTime * (0.42 + depth * 0.45)) + ((index * 17) % 100) / 100.0) % 1.0
                readonly property real startX: ((index * 59 + 7) % 115 - 8) / 100.0
                width: 1.4 + (index % 2) * 0.6
                height: (28 + (index % 4) * 14) * depth
                radius: width / 2
                rotation: 13
                color: index % 3 === 0 ? backdrop.tintLift(backdrop.liveC2, 0.55) : "#cfe8ff"
                opacity: Math.sin(p * Math.PI) * (0.20 + depth * 0.28 + backdrop.driveHigh * 0.14)
                x: backdrop.width * startX - p * backdrop.height * 0.23
                y: backdrop.height * (-0.12 + p * 1.24)
            }
        }
    }

    // 3) DRIFTING TRANSLUCENT SAKURA PETALS ("petals")
    Item {
        id: petalsLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "petals" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1100; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 20
            delegate: Item {
                id: petalItem
                required property int index
                readonly property real depth: 0.45 + ((index * 43) % 55) / 100.0
                readonly property real p: ((backdrop.flowTime * (0.048 + depth * 0.055)) + ((index * 37) % 100) / 100.0) % 1.0
                readonly property real baseX: ((index * 71 + 19) % 100) / 100.0
                readonly property color tint: index % 3 === 0 ? "#ffc2da"
                    : (index % 3 === 1 ? "#ffe5ef" : backdrop.tintLift(backdrop.liveC1, 0.62))
                width: (14 + (index % 4) * 5) * depth
                height: width * 0.62
                x: backdrop.width * baseX + Math.sin(backdrop.flowTime * 0.85 + index * 1.3) * (62 * depth) - p * 85
                y: backdrop.height * (-0.08 + p * 1.16)
                rotation: (backdrop.flowTime * (36 + (index % 4) * 16) + index * 51) % 360
                opacity: Math.sin(p * Math.PI) * (0.28 + depth * 0.34)

                // Soft outer translucent petal aura
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: Qt.rgba(petalItem.tint.r, petalItem.tint.g, petalItem.tint.b, 0.15) }
                        GradientStop { position: 0.45; color: Qt.rgba(petalItem.tint.r, petalItem.tint.g, petalItem.tint.b, 0.72) }
                        GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.18) }
                    }
                }
            }
        }
    }

    // 4) RISING FIRE EMBERS ("embers")
    Item {
        id: embersLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "embers" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 950; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 26
            delegate: Rectangle {
                required property int index
                readonly property real depth: 0.40 + ((index * 37) % 60) / 100.0
                readonly property real p: ((backdrop.flowTime * (0.11 + depth * 0.14)) + ((index * 29) % 100) / 100.0) % 1.0
                readonly property real baseX: ((index * 53 + 13) % 100) / 100.0
                width: (3.0 + (index % 4) * 2.2) * depth * (1.0 + backdrop.driveBass * 0.35)
                height: width * 1.35
                radius: width / 2
                color: index % 3 === 0 ? "#ffe07d" : (index % 3 === 1 ? "#ff834f" : "#ff4d5a")
                opacity: Math.sin(p * Math.PI) * (0.48 + depth * 0.42)
                x: backdrop.width * baseX + Math.sin(backdrop.flowTime * 1.4 + index * 1.7) * (34 * depth)
                y: backdrop.height * (1.06 - p * 1.12)
                rotation: Math.sin(backdrop.flowTime * 2.0 + index) * 25
            }
        }
    }

    // 5) ORIENTAL INK WASH CLOUDS ("ink")
    Item {
        id: inkLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "ink" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1300; easing.type: Easing.InOutCubic } }

        Repeater {
            model: 4
            delegate: Rectangle {
                required property int index
                readonly property real ph: backdrop.flowTime * (0.14 + index * 0.04) + index * 1.8
                width: backdrop.width * (0.46 + (index % 2) * 0.16)
                height: backdrop.height * (0.28 + (index % 3) * 0.08)
                radius: height / 2
                x: backdrop.width * (0.15 + index * 0.20) + Math.sin(ph) * 90 - width / 2
                y: backdrop.height * (0.22 + (index % 3) * 0.26) + Math.cos(ph * 0.8) * 45 - height / 2
                rotation: Math.sin(ph * 0.5) * 14
                color: index % 2 === 0 ? "#1e07080d" : "#22dfe6f2"
                border.width: 1
                border.color: "#12ffffff"
            }
        }
    }

    // 6) RETRO-CYBER PERSPECTIVE HORIZON GRID ("cyber")
    Item {
        id: cyberLayer
        anchors.fill: parent
        opacity: backdrop.weatherEffect === "cyber" ? 1.0 : 0.0
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: 1000; easing.type: Easing.InOutCubic } }

        Canvas {
            id: cyberCanvas
            anchors.fill: parent
            renderTarget: Canvas.FramebufferObject
            onPaint: {
                const ctx = getContext("2d")
                const w = width
                const h = height
                ctx.clearRect(0, 0, w, h)
                if (w <= 0 || h <= 0)
                    return

                const horizonY = h * 0.64
                const gridH = h - horizonY
                const c1 = backdrop.tintLift(backdrop.liveC2, 0.35)
                const c2 = backdrop.tintLift(backdrop.liveC1, 0.35)

                // Horizon neon glow strip
                const hg = ctx.createLinearGradient(0, horizonY - 36, 0, horizonY + 42)
                hg.addColorStop(0.0, "transparent")
                hg.addColorStop(0.5, Qt.rgba(c2.r, c2.g, c2.b, 0.24 + backdrop.driveBass * 0.18))
                hg.addColorStop(1.0, "transparent")
                ctx.fillStyle = hg
                ctx.fillRect(0, horizonY - 36, w, 78)

                // Converging perspective vertical rays
                ctx.strokeStyle = Qt.rgba(c1.r, c1.g, c1.b, 0.26 + backdrop.driveEnergy * 0.16)
                ctx.lineWidth = 1.2
                const cols = 14
                for (let i = -cols / 2; i <= cols / 2; ++i) {
                    const topX = w * 0.5 + i * (w * 0.048)
                    const botX = w * 0.5 + i * (w * 0.21)
                    ctx.beginPath()
                    ctx.moveTo(topX, horizonY)
                    ctx.lineTo(botX, h)
                    ctx.stroke()
                }

                // Scrolling perspective horizontal depth lines
                const scroll = (backdrop.flowTime * 0.38) % 1.0
                const rows = 9
                for (let r = 0; r < rows; ++r) {
                    const raw = (r + scroll) / rows
                    const y = horizonY + raw * raw * gridH
                    ctx.strokeStyle = Qt.rgba(c1.r, c1.g, c1.b, (0.08 + raw * 0.36) * (0.85 + backdrop.driveBass * 0.3))
                    ctx.lineWidth = 0.8 + raw * 1.1
                    ctx.beginPath()
                    ctx.moveTo(0, y)
                    ctx.lineTo(w, y)
                    ctx.stroke()
                }
            }
        }
    }

    // =========================================================================
    // LAYER 3: PLAN A CINEMATIC EDGE VIGNETTE (CLEAR CENTER WHEN AI PAINTING ACTIVE!)
    // =========================================================================
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.00; color: backdrop.showingAiScene ? "#4405060b" : (backdrop.kineticFocus ? "#5c06070d" : "#4d06070d") }
            GradientStop { position: 0.24; color: backdrop.showingAiScene ? "#0405060b" : (backdrop.kineticFocus ? "#1806070d" : "#1c06070d") }
            GradientStop { position: 0.76; color: backdrop.showingAiScene ? "#0805060b" : (backdrop.kineticFocus ? "#2206070d" : "#2606070d") }
            GradientStop { position: 1.00; color: backdrop.showingAiScene ? "#6e05060b" : (backdrop.kineticFocus ? "#8005060b" : "#8005060b") }
        }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.00; color: backdrop.showingAiScene ? "#2805060b" : (backdrop.kineticFocus ? "#4805060b" : "#3d05060b") }
            GradientStop { position: 0.22; color: "#0005060b" }
            GradientStop { position: 0.78; color: "#0005060b" }
            GradientStop { position: 1.00; color: backdrop.showingAiScene ? "#2805060b" : (backdrop.kineticFocus ? "#4c05060b" : "#4505060b") }
        }
    }

    // =========================================================================
    // VSYNC-LOCKED ORGANIC MOTION DRIVER (SILKY MOMENTUM, ZERO STROBE!)
    // =========================================================================
    FrameAnimation {
        running: backdrop.active
        onTriggered: {
            const dt = Math.min(0.05, frameTime)
            // Slow silky envelopes so backdrop glides like real stage lighting
            const kSlow = Math.min(1, dt * 3.6)
            const kMed = Math.min(1, dt * 5.0)
            backdrop.smoothEnergy += (backdrop.audioEnergy - backdrop.smoothEnergy) * kSlow
            backdrop.smoothBass += (backdrop.audioBass - backdrop.smoothBass) * kMed
            backdrop.smoothMid += (backdrop.audioMid - backdrop.smoothMid) * kSlow
            backdrop.smoothHigh += (backdrop.audioHigh - backdrop.smoothHigh) * kMed
            backdrop.smoothBeat += (backdrop.beatPulse - backdrop.smoothBeat) * Math.min(1, dt * 6.5)

            // Beats gently push flow momentum forward like an ocean swell (never blinks!)
            const audioBoost = 0.76 + backdrop.smoothEnergy * 0.85 * backdrop.reactivity
                             + backdrop.smoothBeat * 0.55 * backdrop.reactivity
            const targetVel = backdrop.playing ? backdrop.speed * audioBoost : 0.08
            backdrop.currentVelocity += (targetVel - backdrop.currentVelocity) * Math.min(1, dt * 3.2)
            backdrop.flowTime += dt * backdrop.currentVelocity

            if (waveLayer.visible)
                waveCanvas.requestPaint()
            if (cyberLayer.visible)
                cyberCanvas.requestPaint()
        }
    }
}
