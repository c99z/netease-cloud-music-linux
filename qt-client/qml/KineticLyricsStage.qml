pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import QtMultimedia

// Dynamic, cinema/MV-grade solo kinetic typography stage driven by live audio FFT/beats
// and YRC/LRC lyrics. Every line choreographs:
//  - Spatial anchor choreography (7 balanced viewport regions, never stuck in center)
//  - Multi-typeface pairing (Noto Serif CJK SC, Noto Sans CJK SC Black, AR PL UKai CN, Noto Sans Mono CJK SC)
//  - Album-harmonized luminous color palettes (contrast-lifted tints, highlight accents, multi-hue gradients)
//  - 8 distinct enter/hold/exit motion families with fast, musical auto-switching:
//      1. karaokePop   - 逐字弹跳: rhythmic word-by-word spring bounce + glowing highlight
//      2. scatter      - 飞字聚散: characters fly & spin in from all directions, then explode apart
//      3. pulseFlash   - 鼓点闪现: giant bold poster slam + beat micro-shake + RGB chromatic split
//      4. wave         - 声浪波纹: continuous audio-reactive sine wave per character + color gradient
//      5. kineticSplit - 海报错落: asymmetric big/small magazine chunks + accent bar + giant ghost text
//      6. typewriter   - 节奏敲击: rhythmic monospace reveal with blinking neon accent cursor
//      7. vertical     - 竖排诗韵: vertical calligraphy columns (UKai) with seal accent
//      8. mist         - 柔雾飘散: deep blur-to-sharp drift with serif/calligraphy elegance
Item {
    id: stage
    required property Library library
    property bool active: false
    property bool playing: false

    // 5 live album-extracted colors from FluidBackdrop
    property color color1: "#fc3d49"
    property color color2: "#6ec8ff"
    property color color3: "#c59bff"
    property color color4: "#ffd166"
    property color color5: "#63e6be"

    // User preferences
    property string presetPreference: "auto"  // "auto" | one of the 11 mood keys
    property string intensityMode: "standard" // "soft" | "standard" | "intense"
    property bool showTranslation: true

    // AI Director integration (optional; gracefully falls back to local heuristics when unavailable)
    readonly property LyricDirector director: library.director
    readonly property var directorPlan: (director && director.enabled) ? director.plan : ({})
    readonly property var directorSections: (directorPlan && directorPlan.sections) ? directorPlan.sections : []
    readonly property var directorCues: (directorPlan && directorPlan.cues) ? directorPlan.cues : []
    readonly property bool hasDirectorPlan: directorSections.length > 0

    readonly property int activeSectionIndex: {
        if (!directorSections.length)
            return -1
        let found = 0
        for (let i = 0; i < directorSections.length; ++i) {
            const s = directorSections[i]
            const st = Number(s.startMs || 0)
            const ed = Number(s.endMs || 0)
            if (livePos >= st && (ed <= 0 || livePos < ed))
                return i
            if (livePos >= st)
                found = i
        }
        return found
    }
    readonly property var activeSection: (activeSectionIndex >= 0 && activeSectionIndex < directorSections.length)
        ? directorSections[activeSectionIndex] : null
    readonly property string activeSectionLabel: activeSection ? String(activeSection.label || "") : ""

    function findCueForLine(idx) {
        if (!directorCues.length || idx < 0)
            return null
        for (let i = 0; i < directorCues.length; ++i) {
            if (Number(directorCues[i].lineIndex) === idx)
                return directorCues[i]
        }
        return null
    }

    function detectSemanticWeather(lineTxt) {
        const s = String(lineTxt || "")
        if (/[雪冬冰霜寒梅冷]/.test(s)) return "snow"
        if (/[雨泪淋伞湿雷]/.test(s)) return "rain"
        if (/[花春樱落瓣芬芳桃]/.test(s)) return "petals"
        if (/[火燃焰光烫太阳烈破晓]/.test(s)) return "embers"
        if (/[墨江湖剑月竹烟山水古风长安青丝]/.test(s)) return "ink"
        if (/[霓虹电音赛博太空宇宙未来失重像素]/.test(s)) return "cyber"
        return "none"
    }

    readonly property string activeSceneImageUrl: {
        if (!director || !director.enabled || !director.aiImagesEnabled)
            return ""
        const imgs = director.sceneImages
        if (!imgs)
            return ""
        const target = Math.max(0, activeSectionIndex)
        const secKey = String(target)
        if (imgs[secKey])
            return String(imgs[secKey])
        // Graceful fallback to the nearest ready scene while current scene is still painting
        let bestUrl = ""
        let bestDist = 999
        const keys = Object.keys(imgs)
        for (let i = 0; i < keys.length; ++i) {
            const k = keys[i]
            if (!imgs[k]) continue
            const dist = Math.abs(Number(k) - target)
            if (dist < bestDist) {
                bestDist = dist
                bestUrl = String(imgs[k])
            }
        }
        return bestUrl
    }
    readonly property bool hasAiBackdrop: activeSceneImageUrl.length > 0

    property string semanticWeather: "none"
    readonly property string recommendedWeather: {
        const valid = ["none", "snow", "rain", "petals", "embers", "ink", "cyber"]
        const cue = findCueForLine(activeLineIndex)
        if (cue && cue.weather && valid.indexOf(String(cue.weather)) >= 0)
            return String(cue.weather)
        if (activeSection && activeSection.weather && valid.indexOf(String(activeSection.weather)) >= 0)
            return String(activeSection.weather)
        return semanticWeather
    }

    readonly property real intensityScale: intensityMode === "soft" ? 0.65
        : intensityMode === "intense" ? 1.45 : 1.0

    // Live audio features from C++ AudioAnalyzer
    readonly property AudioAnalyzer analyzer: library.analyzer
    readonly property real audioEnergy: analyzer ? analyzer.energy : 0
    readonly property real audioBass: analyzer ? analyzer.bass : 0
    readonly property real audioMid: analyzer ? analyzer.mid : 0
    readonly property real audioHigh: analyzer ? analyzer.high : 0
    readonly property real beatPulse: analyzer ? analyzer.beatPulse : 0
    readonly property real tempoEnergy: analyzer ? analyzer.tempoEnergy : 0.35
    readonly property real spectralCentroid: analyzer ? analyzer.spectralCentroid : 0.4
    readonly property real liveBpm: analyzer ? analyzer.bpm : 96

    readonly property var lines: library.lyrics
    readonly property var track: library.currentTrack
    readonly property bool timedLyrics: lines.length > 0 && lines[0].time >= 0
    readonly property bool instrumentalTrack: lines.length === 0
        || (lines.length === 1 && lines[0].time < 0 && String(lines[0].text || "").indexOf("纯音乐") >= 0)

    // Continuous smooth time counter for wave animations & ambient motion
    property real stageTime: 0
    property real clockAnchor: 0
    property real clockAnchorWall: 0
    property real livePos: 0

    function syncClock() {
        clockAnchor = library.playbackPosition
        clockAnchorWall = Date.now()
        livePos = clockAnchor
    }

    Connections {
        target: stage.library
        enabled: stage.active
        function onPlaybackPositionChanged() { stage.syncClock() }
        function onPlaybackChanged() { stage.syncClock() }
        function onQueueChanged() {
            stage.syncClock()
            stage.resetStage()
        }
        function onLyricsChanged() {
            stage.syncClock()
            stage.resetStage()
        }
    }

    FrameAnimation {
        running: stage.active && stage.playing
        onTriggered: {
            const dt = Math.min(0.05, frameTime)
            stage.stageTime += dt
            stage.livePos = stage.clockAnchor + (Date.now() - stage.clockAnchorWall)
        }
    }

    onActiveChanged: {
        if (active) {
            syncClock()
            Qt.callLater(refreshCurrentLine)
        }
    }

    // Color utility: blend any album color toward crisp bright readability while keeping vibrant hue
    function luminousColor(baseCol, liftAmount) {
        const c = Qt.color(baseCol)
        const k = Math.max(0.0, Math.min(1.0, liftAmount))
        const r = c.r + (1.0 - c.r) * k
        const g = c.g + (1.0 - c.g) * k
        const b = c.b + (1.0 - c.b) * k
        return Qt.rgba(Math.min(1.0, r), Math.min(1.0, g), Math.min(1.0, b), 1.0)
    }

    function lerpColor(a, b, t) {
        const ca = Qt.color(a)
        const cb = Qt.color(b)
        const k = Math.max(0.0, Math.min(1.0, t))
        return Qt.rgba(ca.r + (cb.r - ca.r) * k,
                       ca.g + (cb.g - ca.g) * k,
                       ca.b + (cb.b - ca.b) * k,
                       1.0)
    }

    // Pick a vibrant, high-contrast color scheme for the current line (main, accent, glow, subtitle)
    function pickColorScheme(lineIdx, moodKey, colorMoodHint, cueAccentHex) {
        const albumPool = [color1, color2, color3, color4, color5]
        const rawA = albumPool[Math.abs(lineIdx) % albumPool.length]
        const rawB = albumPool[Math.abs(lineIdx + 2) % albumPool.length]

        const presets = {
            album: {
                main: luminousColor(rawA, 0.72),
                accent: luminousColor(rawB, 0.28),
                glow: rawB,
                alt: luminousColor(rawB, 0.65)
            },
            warmGold: {
                main: lerpColor("#fff1cc", luminousColor(rawA, 0.68), 0.35),
                accent: lerpColor("#ff9e7d", luminousColor(rawB, 0.32), 0.45),
                glow: "#ffbe6b",
                alt: "#ffe0a8"
            },
            coolIce: {
                main: lerpColor("#d9f2ff", luminousColor(rawB, 0.75), 0.38),
                accent: lerpColor("#6ef2ff", luminousColor(rawA, 0.30), 0.40),
                glow: "#4be8ff",
                alt: "#d8c4ff"
            },
            sakura: {
                main: lerpColor("#ffe0ec", luminousColor(rawA, 0.72), 0.38),
                accent: lerpColor("#ff6da5", luminousColor(rawB, 0.25), 0.45),
                glow: "#ff5c93",
                alt: "#ffc8de"
            },
            neonCyber: {
                main: "#f0fcff",
                accent: "#ff4fd8",
                glow: "#29e8ff",
                alt: "#8ef6ff"
            },
            inkMono: {
                main: "#f3efe6",
                accent: "#e8b87d",
                glow: "#9eb2c4",
                alt: "#d4cfc4"
            },
            emberRed: {
                main: "#fff0e3",
                accent: "#ff6b4a",
                glow: "#ff4838",
                alt: "#ffd29d"
            }
        }

        let chosen
        if (colorMoodHint && presets[colorMoodHint]) {
            chosen = presets[colorMoodHint]
        } else {
            const list = [presets.album, presets.warmGold, presets.coolIce, presets.sakura, presets.neonCyber, presets.emberRed]
            let idx = Math.abs(lineIdx * 5 + variantIndex) % list.length
            if (moodKey === "vertical" || moodKey === "inkBloom")
                chosen = (lineIdx % 2 === 0) ? presets.inkMono : presets.warmGold
            else if (moodKey === "typewriter" || moodKey === "glitchSlice")
                chosen = (lineIdx % 2 === 0) ? presets.neonCyber : presets.coolIce
            else
                chosen = list[idx]
        }

        if (cueAccentHex && /^#[0-9a-fA-F]{6}$/.test(String(cueAccentHex))) {
            return {
                main: chosen.main,
                accent: Qt.color(String(cueAccentHex)),
                glow: Qt.color(String(cueAccentHex)),
                alt: chosen.alt
            }
        }
        return chosen
    }

    // Pick typeface + weight + italic + spacing per mood and Agent font hint
    function pickTypography(moodKey, varIdx, fontHint) {
        if (moodKey === "vertical") {
            return { family: "AR PL UKai CN", weight: Font.Normal, italic: false, letterSpacing: 4.2 }
        }
        if (moodKey === "typewriter") {
            return { family: "Noto Sans Mono CJK SC", weight: Font.DemiBold, italic: false, letterSpacing: 2.0 }
        }
        if (moodKey === "inkBloom") {
            return { family: varIdx % 2 === 0 ? "AR PL UKai CN" : "Noto Serif CJK SC", weight: Font.Normal, italic: false, letterSpacing: 3.8 }
        }
        if (moodKey === "glitchSlice") {
            return { family: "Noto Sans CJK SC", weight: Font.Black, italic: true, letterSpacing: 1.4 }
        }

        const hintFamily = fontHint === "kai" ? "AR PL UKai CN"
            : fontHint === "serif" ? "Noto Serif CJK SC"
            : fontHint === "mono" ? "Noto Sans Mono CJK SC"
            : fontHint === "sans" ? "Noto Sans CJK SC" : ""

        if (moodKey === "mist") {
            return {
                family: hintFamily || (varIdx === 1 ? "AR PL UKai CN" : "Noto Serif CJK SC"),
                weight: varIdx === 2 ? Font.Medium : Font.Light,
                italic: false,
                letterSpacing: 3.2
            }
        }
        if (moodKey === "pulseFlash" || moodKey === "echoTrail") {
            return {
                family: hintFamily || "Noto Sans CJK SC",
                weight: Font.Black,
                italic: varIdx === 1,
                letterSpacing: moodKey === "echoTrail" ? 2.4 : 1.0
            }
        }
        if (moodKey === "kineticSplit") {
            return {
                family: hintFamily || (varIdx === 2 ? "Noto Serif CJK SC" : "Noto Sans CJK SC"),
                weight: Font.Black,
                italic: varIdx === 0,
                letterSpacing: 1.6
            }
        }
        if (moodKey === "scatter") {
            return {
                family: hintFamily || (varIdx === 0 ? "Noto Sans CJK SC" : (varIdx === 1 ? "Noto Serif CJK SC" : "AR PL UKai CN")),
                weight: Font.Bold,
                italic: false,
                letterSpacing: 2.2
            }
        }
        if (moodKey === "wave") {
            return {
                family: hintFamily || (varIdx % 2 === 0 ? "Noto Serif CJK SC" : "Noto Sans CJK SC"),
                weight: Font.Bold,
                italic: false,
                letterSpacing: 2.5
            }
        }
        return {
            family: hintFamily || (varIdx === 2 ? "Noto Serif CJK SC" : "Noto Sans CJK SC"),
            weight: Font.Bold,
            italic: false,
            letterSpacing: 1.4
        }
    }

    // Spatial choreography: 7 viewport focal zones so every line dances across the stage
    property int lastAnchorIdx: -1
    function pickSpatialAnchor(moodKey, lineLen) {
        // Anchors: { rx, ry, align, rot } where rx/ry are fraction of stage width/height
        const allAnchors = [
            { name: "center",         rx:  0.00, ry:  0.00, align: Text.AlignHCenter, rot:  0.0 },
            { name: "topLeft",        rx: -0.14, ry: -0.15, align: Text.AlignLeft,    rot: -1.2 },
            { name: "bottomRight",    rx:  0.14, ry:  0.15, align: Text.AlignRight,   rot:  1.2 },
            { name: "topRight",       rx:  0.13, ry: -0.14, align: Text.AlignRight,   rot:  1.0 },
            { name: "bottomLeft",     rx: -0.13, ry:  0.14, align: Text.AlignLeft,    rot: -1.0 },
            { name: "leftEditorial",  rx: -0.15, ry: -0.02, align: Text.AlignLeft,    rot:  0.0 },
            { name: "rightEditorial", rx:  0.15, ry:  0.03, align: Text.AlignRight,   rot:  0.0 }
        ]

        let candidates
        if (moodKey === "vertical") {
            // Vertical columns look extraordinary off-center left, off-center right, or center
            candidates = [
                { name: "vLeft",   rx: -0.18, ry: -0.02, align: Text.AlignHCenter, rot: 0.0 },
                { name: "vRight",  rx:  0.18, ry:  0.02, align: Text.AlignHCenter, rot: 0.0 },
                { name: "vCenter", rx:  0.00, ry: -0.01, align: Text.AlignHCenter, rot: 0.0 }
            ]
            const pick = (Math.abs(activeLineIndex) + variantIndex) % candidates.length
            return candidates[pick]
        }

        // Tighten horizontal shift for very long lines so text always stays inside margins
        const damp = lineLen > 20 ? 0.50 : (lineLen > 14 ? 0.72 : 1.0)
        let idx = (Math.abs(activeLineIndex * 3 + variantIndex * 2) + 1) % allAnchors.length
        if (idx === lastAnchorIdx)
            idx = (idx + 2) % allAnchors.length
        lastAnchorIdx = idx

        const raw = allAnchors[idx]
        const rotScale = (moodKey === "pulseFlash" || moodKey === "scatter") ? 2.2
            : (moodKey === "kineticSplit" ? 1.4 : 0.35)
        return {
            name: raw.name,
            rx: raw.rx * damp,
            ry: raw.ry,
            align: raw.align,
            rot: raw.rot * rotScale
        }
    }

    function findLineIndex(posMs) {
        if (!timedLyrics)
            return -1
        let low = 0
        let high = lines.length
        while (low < high) {
            const mid = Math.floor((low + high) / 2)
            if (lines[mid].time <= posMs)
                low = mid + 1
            else
                high = mid
        }
        return low - 1
    }

    readonly property int activeLineIndex: findLineIndex(livePos)

    readonly property bool inInterlude: {
        if (instrumentalTrack || !timedLyrics)
            return true
        if (activeLineIndex < 0)
            return true
        const cur = lines[activeLineIndex]
        const dur = estimateLineDuration(activeLineIndex)
        const nextLine = (activeLineIndex + 1 < lines.length) ? lines[activeLineIndex + 1] : null
        const gapToNext = nextLine ? (nextLine.time - cur.time) : 99999
        if (cur.duration > 0 && gapToNext > cur.duration + 3800 && livePos > cur.time + cur.duration + 1400)
            return true
        if (cur.duration <= 0 && gapToNext > 11000 && livePos > cur.time + Math.min(dur, 7500))
            return true
        return false
    }

    // Active mood state driven by musical Auto-Director or user lock
    property string activeMood: "karaokePop"
    property int variantIndex: 0
    property int linesInCurrentMood: 0
    property var recentMoods: []
    property int displayedLineIndex: -2
    property int activeSlotId: 0

    readonly property string activeMoodLabel: moodLabelOf(activeMood)
    readonly property string recommendedFlowStyle: {
        const validFlows = ["liquid", "aurora", "caustic", "bokeh", "wave", "nebula"]
        if (activeSection && activeSection.backdrop && validFlows.indexOf(String(activeSection.backdrop)) >= 0)
            return String(activeSection.backdrop)
        switch (activeMood) {
        case "vertical":
        case "inkBloom":     return "bokeh"
        case "wave":
        case "typewriter":   return "wave"
        case "pulseFlash":
        case "kineticSplit":
        case "glitchSlice":  return "caustic"
        case "scatter":
        case "echoTrail":    return "nebula"
        case "karaokePop":   return "aurora"
        default:             return "liquid"
        }
    }

    function moodLabelOf(key) {
        switch (key) {
        case "karaokePop":   return "逐字弹跳"
        case "scatter":      return "飞字聚散"
        case "pulseFlash":   return "鼓点闪现"
        case "wave":         return "声浪波纹"
        case "kineticSplit": return "海报错落"
        case "typewriter":   return "节奏敲击"
        case "vertical":     return "竖排诗韵"
        case "mist":         return "柔雾飘散"
        case "inkBloom":     return "水墨晕染"
        case "glitchSlice":  return "故障撕裂"
        case "echoTrail":    return "迷幻重影"
        default:             return "智能自动"
        }
    }

    function estimateLineDuration(idx) {
        if (idx < 0 || idx >= lines.length)
            return 3200
        const line = lines[idx]
        if (line.duration && line.duration > 200)
            return Math.max(900, Math.min(12000, line.duration))
        if (idx + 1 < lines.length && lines[idx + 1].time > line.time)
            return Math.max(1000, Math.min(9500, lines[idx + 1].time - line.time))
        return 3800
    }

    // Tokenize into timed characters/words with deterministic scatter vectors
    function buildTokens(lineObj, lineDur) {
        const text = String(lineObj.text || "").trim()
        if (!text.length)
            return []

        const yrcWords = lineObj.words
        const rawTokens = []
        if (yrcWords && yrcWords.length > 0) {
            for (let i = 0; i < yrcWords.length; ++i) {
                const w = yrcWords[i]
                const sub = text.substr(w.offset, w.length)
                if (!sub.length)
                    continue
                rawTokens.push({ text: sub, startMs: w.time, durMs: Math.max(90, w.duration || 220) })
            }
        }

        if (rawTokens.length === 0) {
            const parts = []
            let buf = ""
            for (let i = 0; i < text.length; ++i) {
                const ch = text.charAt(i)
                const code = text.charCodeAt(i)
                const isCjk = (code >= 0x4E00 && code <= 0x9FFF) || (code >= 0x3040 && code <= 0x30FF)
                           || (code >= 0xAC00 && code <= 0xD7AF)
                if (isCjk) {
                    if (buf.length) { parts.push(buf); buf = "" }
                    parts.push(ch)
                } else if (ch === " ") {
                    if (buf.length) { parts.push(buf + " "); buf = "" }
                    else if (parts.length) { parts[parts.length - 1] += " " }
                } else {
                    buf += ch
                }
            }
            if (buf.length) parts.push(buf)

            let finalParts = parts
            if (parts.length > 24) {
                finalParts = []
                for (let i = 0; i < parts.length; i += 2)
                    finalParts.push(parts[i] + (i + 1 < parts.length ? parts[i + 1] : ""))
            }
            const n = Math.max(1, finalParts.length)
            const span = Math.max(600, lineDur * 0.84)
            const step = span / n
            const startBase = lineObj.time + Math.min(160, lineDur * 0.04)
            for (let i = 0; i < finalParts.length; ++i) {
                rawTokens.push({
                    text: finalParts[i],
                    startMs: startBase + i * step,
                    durMs: Math.max(140, step * 1.15)
                })
            }
        }

        const out = []
        const n = rawTokens.length
        for (let i = 0; i < n; ++i) {
            // Deterministic varied scatter vector per character so "scatter" flies from all 360°
            const angle = ((i * 137.5 + (lineObj.time % 360)) * Math.PI) / 180.0
            const dist = 160 + ((i * 53 + 29) % 150)
            const spin = ((i % 2 === 0 ? 1 : -1) * (24 + (i * 19) % 42))
            out.push({
                text: rawTokens[i].text,
                startMs: rawTokens[i].startMs,
                durMs: rawTokens[i].durMs,
                idx: i,
                ratio: n > 1 ? i / (n - 1) : 0.5,
                sx: Math.cos(angle) * dist,
                sy: Math.sin(angle) * dist * 0.78,
                srot: spin
            })
        }
        return out
    }

    // Split into 2-3 bold asymmetric magazine chunks for "kineticSplit"
    function buildChunks(lineObj, lineDur) {
        const text = String(lineObj.text || "").trim()
        if (!text.length)
            return []

        let rawChunks = text.split(/[\s，,。、；;！？!?\-—\/]+/).filter(s => s.length > 0)
        if (rawChunks.length === 1 && text.length >= 6) {
            const splitAt = Math.round(text.length * 0.44)
            rawChunks = [text.slice(0, splitAt), text.slice(splitAt)]
        } else if (rawChunks.length > 3) {
            const merged = []
            const per = Math.ceil(rawChunks.length / 3)
            const joiner = /[a-zA-Z]/.test(text) ? " " : ""
            for (let i = 0; i < rawChunks.length; i += per)
                merged.push(rawChunks.slice(i, i + per).join(joiner))
            rawChunks = merged
        }

        const count = rawChunks.length
        const delayStep = Math.min(300, Math.max(110, Math.floor((lineDur * 0.36) / Math.max(1, count))))
        const result = []
        for (let i = 0; i < count; ++i) {
            result.push({
                text: rawChunks[i],
                delayMs: i * delayStep,
                emphasized: (count === 1) || (i === count - 1),
                idx: i
            })
        }
        return result
    }

    // Split text into 1 or 2 vertical calligraphy columns for "vertical"
    function buildVerticalColumns(lineObj) {
        const text = String(lineObj.text || "").trim()
        if (!text.length)
            return []
        // Replace spaces with pause gaps; split long lines into 2 poetic columns (right-to-left order!)
        const clean = text.replace(/\s+/g, " ")
        let cols
        if (clean.length <= 9) {
            cols = [clean]
        } else {
            const parts = clean.split(/[\s，,。、；;！？!?]+/).filter(s => s.length > 0)
            if (parts.length >= 2) {
                const mid = Math.ceil(parts.length / 2)
                cols = [parts.slice(0, mid).join(" "), parts.slice(mid).join(" ")]
            } else {
                const mid = Math.ceil(clean.length / 2)
                cols = [clean.slice(0, mid), clean.slice(mid)]
            }
        }
        // Traditional Chinese vertical order: first phrase on right, second on left
        const out = []
        for (let c = cols.length - 1; c >= 0; --c) {
            const chars = []
            const s = cols[c]
            for (let k = 0; k < s.length; ++k)
                chars.push(s.charAt(k))
            out.push({ chars: chars, colOrder: c })
        }
        return out
    }

    // Lively musical Auto-Director: honors AI Director cues & sections first, then falls back
    // to rich audio-reactive diversity across all 11 choreography styles!
    function pickMoodForLine(lineObj, lineDur, cue, section) {
        const validMoods = ["karaokePop", "scatter", "pulseFlash", "wave", "kineticSplit",
                            "typewriter", "vertical", "mist", "inkBloom", "glitchSlice", "echoTrail"]
        if (presetPreference !== "auto" && validMoods.indexOf(presetPreference) >= 0)
            return presetPreference

        const text = String(lineObj.text || "").trim()
        const cleanLen = text.replace(/\s+/g, "").length
        const isMostlyCjk = /[\u4E00-\u9FFF]/.test(text) && !/[a-zA-Z]{4,}/.test(text)

        // 1) Exact AI Director cue for this specific lyric line takes top priority!
        if (cue && cue.effect && validMoods.indexOf(String(cue.effect)) >= 0) {
            const cueEff = String(cue.effect)
            if (cueEff !== "vertical" || (isMostlyCjk && cleanLen <= 18)) {
                linesInCurrentMood = 0
                return cueEff
            }
        }

        // 2) AI Director section theme anchors the section's opening lines, then rotates complementary effects
        const secEff = (section && section.effect && validMoods.indexOf(String(section.effect)) >= 0)
            ? String(section.effect) : ""

        const charsPerSec = cleanLen / Math.max(0.7, lineDur / 1000.0)
        const hasYrc = !!(lineObj.words && lineObj.words.length >= 2)
        const e = tempoEnergy
        const b = audioBass

        if (linesInCurrentMood > 0 && linesInCurrentMood < 2 && Math.abs(audioEnergy - e) < 0.22)
            return activeMood

        const scores = {
            karaokePop:   (hasYrc ? 1.45 : 0.95) + (e >= 0.20 && e <= 0.80 ? 0.85 : 0.40),
            scatter:      0.95 + (e > 0.35 ? 0.75 : 0.35) + (cleanLen <= 18 ? 0.45 : 0.10),
            pulseFlash:   (e > 0.46 || b > 0.48 ? 1.55 : 0.55) + (charsPerSec > 3.2 ? 0.55 : 0.15),
            wave:         0.90 + (e >= 0.22 && e <= 0.75 ? 0.70 : 0.35) + (cleanLen >= 5 ? 0.35 : 0.10),
            kineticSplit: 0.95 + (cleanLen >= 7 ? 0.75 : 0.25) + (e > 0.32 ? 0.55 : 0.20),
            typewriter:   0.85 + (cleanLen <= 22 ? 0.55 : 0.20) + (spectralCentroid > 0.32 ? 0.45 : 0.20),
            vertical:     (isMostlyCjk && cleanLen >= 4 && cleanLen <= 16 ? 1.35 : -2.0) + (e < 0.58 ? 0.55 : 0.05),
            mist:         (e < 0.50 ? 1.25 : 0.45) + (charsPerSec < 3.6 ? 0.55 : 0.15),
            inkBloom:     (isMostlyCjk ? 1.20 : 0.40) + (e < 0.52 ? 0.65 : 0.15),
            glitchSlice:  (e > 0.48 || b > 0.52 ? 1.40 : 0.35) + (spectralCentroid > 0.45 ? 0.45 : 0.10),
            echoTrail:    0.95 + (e >= 0.34 ? 0.70 : 0.30) + (cleanLen <= 18 ? 0.35 : 0.10)
        }

        // Strongly boost the AI section's preferred effect when not just used
        if (secEff.length && scores[secEff] !== undefined)
            scores[secEff] += 1.25

        // Anti-repeat penalty so every 2 lines bring fresh visual energy
        for (let r = 0; r < recentMoods.length; ++r) {
            const key = recentMoods[r]
            if (scores[key] !== undefined)
                scores[key] -= (r === recentMoods.length - 1) ? 2.5 : (1.5 - r * 0.22)
        }

        let bestKey = "karaokePop"
        let bestScore = -999
        for (let i = 0; i < validMoods.length; ++i) {
            const k = validMoods[i]
            const jitter = (((Math.abs(activeLineIndex) * 41 + i * 23) % 10) / 10.0) * 0.38
            const total = scores[k] + jitter
            if (total > bestScore) {
                bestScore = total
                bestKey = k
            }
        }

        if (bestKey !== activeMood) {
            const hist = recentMoods.slice(-4)
            hist.push(bestKey)
            recentMoods = hist
            linesInCurrentMood = 0
        }
        return bestKey
    }

    onPresetPreferenceChanged: {
        if (presetPreference !== "auto") {
            activeMood = presetPreference
            linesInCurrentMood = 0
            refreshCurrentLine(true)
        } else {
            recentMoods = []
            linesInCurrentMood = 0
            refreshCurrentLine(true)
        }
    }

    function resetStage() {
        displayedLineIndex = -2
        linesInCurrentMood = 0
        recentMoods = []
        lastAnchorIdx = -1
        semanticWeather = "none"
        slotA.clearImmediate()
        slotB.clearImmediate()
        Qt.callLater(refreshCurrentLine)
    }

    Connections {
        target: stage.director
        enabled: stage.active
        function onPlanChanged() {
            if (stage.hasDirectorPlan)
                Qt.callLater(stage.refreshCurrentLine, true)
        }
    }

    function refreshCurrentLine(forceReplay) {
        if (!active)
            return
        if (inInterlude || activeLineIndex < 0 || activeLineIndex >= lines.length) {
            if (displayedLineIndex !== -1) {
                const prev = activeSlotId === 0 ? slotA : slotB
                prev.leave(activeMood, variantIndex)
                displayedLineIndex = -1
            }
            return
        }
        if (!forceReplay && activeLineIndex === displayedLineIndex)
            return

        const lineObj = lines[activeLineIndex]
        const lineDur = estimateLineDuration(activeLineIndex)
        const cue = findCueForLine(activeLineIndex)
        const section = activeSection
        const nextMood = pickMoodForLine(lineObj, lineDur, cue, section)
        const prevMood = activeMood
        const prevVariant = variantIndex

        activeMood = nextMood
        variantIndex = (variantIndex + 1) % 3
        linesInCurrentMood += 1
        displayedLineIndex = activeLineIndex

        const cleanText = String(lineObj.text || "").trim()
        const semW = detectSemanticWeather(cleanText)
        if (semW !== "none")
            semanticWeather = semW

        const paletteObj = pickColorScheme(
            activeLineIndex, activeMood,
            section ? String(section.colorMood || "") : "",
            cue ? String(cue.accentColor || "") : ""
        )
        const typoObj = pickTypography(activeMood, variantIndex, section ? String(section.font || "") : "")
        const anchorObj = pickSpatialAnchor(activeMood, cleanText.length)
        const highlightWord = (cue && cue.highlight) ? String(cue.highlight).trim() : ""

        const outgoing = activeSlotId === 0 ? slotA : slotB
        activeSlotId = 1 - activeSlotId
        const incoming = activeSlotId === 0 ? slotA : slotB

        outgoing.leave(prevMood, prevVariant)
        incoming.enter(
            lineObj, activeMood, variantIndex, lineDur,
            buildTokens(lineObj, lineDur),
            buildChunks(lineObj, lineDur),
            buildVerticalColumns(lineObj),
            paletteObj, typoObj, anchorObj, highlightWord
        )
    }

    onActiveLineIndexChanged: refreshCurrentLine(false)
    onInInterludeChanged: refreshCurrentLine(false)

    // Forward real-time drum/onset beats to active slot
    Connections {
        target: stage.analyzer
        enabled: stage.active && stage.playing
        function onBeatDetected() {
            const curSlot = stage.activeSlotId === 0 ? slotA : slotB
            curSlot.triggerBeat(stage.beatPulse)
        }
    }

    // =========================================================================
    // LAYER 1: SUBTLE EXPANDING BEAT RIPPLE (ZERO HARSH FLASHING)
    // =========================================================================
    Item {
        anchors.fill: parent
        clip: true
        opacity: stage.playing ? 0.9 : 0.3
        Behavior on opacity { NumberAnimation { duration: 480 } }

        // Soft expanding beat ripple ring on major musical accents
        Rectangle {
            id: beatWave
            anchors.centerIn: parent
            readonly property real baseSize: Math.min(stage.width, stage.height) * 0.36
            width: baseSize
            height: baseSize
            radius: width / 2
            color: "transparent"
            border.width: 1.4
            border.color: Qt.rgba(stage.color2.r, stage.color2.g, stage.color2.b, 0.36)
            opacity: 0
            scale: 0.65

            ParallelAnimation {
                id: beatWaveAnim
                NumberAnimation {
                    target: beatWave; property: "scale"
                    from: 0.62; to: 1.65 + stage.intensityScale * 0.18
                    duration: 920; easing.type: Easing.OutCubic
                }
                SequentialAnimation {
                    NumberAnimation {
                        target: beatWave; property: "opacity"
                        from: 0.0; to: Math.min(0.36, 0.22 * stage.intensityScale)
                        duration: 180; easing.type: Easing.OutQuad
                    }
                    NumberAnimation {
                        target: beatWave; property: "opacity"
                        to: 0.0; duration: 740; easing.type: Easing.InQuad
                    }
                }
            }

            Connections {
                target: stage.analyzer
                enabled: stage.active && stage.playing
                function onBeatDetected() {
                    if (!beatWaveAnim.running && (stage.activeMood === "pulseFlash" || stage.activeMood === "kineticSplit") && stage.beatPulse > 0.72) {
                        beatWaveAnim.restart()
                    }
                }
            }
        }
    }

    // =========================================================================
    // LAYER 2: DOUBLE-BUFFERED SOLO KINETIC LYRIC STAGE (SLOT A & SLOT B)
    // =========================================================================
    component LyricSlot: Item {
        id: slot
        anchors.fill: parent

        property bool occupied: false
        property bool isLeaving: false
        property string mood: "karaokePop"
        property int variant: 0
        property string lineText: ""
        property string highlightWord: ""
        property string translationText: ""
        property real lineStartMs: 0
        property real lineDurationMs: 3200
        property var tokens: []
        property var chunks: []
        property var verticalCols: []

        function escapeHtml(s) {
            return String(s || "")
                .replace(/&/g, "&amp;")
                .replace(/</g, "&lt;")
                .replace(/>/g, "&gt;")
        }

        // Rich-text spotlight markup when AI Director picks a key phrase in the line
        readonly property bool hasHighlight: highlightWord.length > 0 && lineText.indexOf(highlightWord) >= 0
        readonly property string heroRichText: {
            if (!hasHighlight)
                return escapeHtml(lineText)
            const idx = lineText.indexOf(highlightWord)
            const before = escapeHtml(lineText.slice(0, idx))
            const mid = escapeHtml(highlightWord)
            const after = escapeHtml(lineText.slice(idx + highlightWord.length))
            const bigPx = Math.round(baseFontPx * 1.26)
            return before
                 + "<span style=\"color:" + accentTextColor + "; font-size:" + bigPx + "px; font-weight:900;\">"
                 + mid + "</span>"
                 + after
        }

        // Dynamic typography, color & spatial anchor per line!
        property string fontFamily: "Noto Sans CJK SC"
        property int fontWeight: Font.Bold
        property bool fontItalic: false
        property real letterSpacing: 1.5
        property color mainColor: "#ffffff"
        property color accentTextColor: "#ff9bb5"
        property color glowColor: "#fc3d49"
        property color altColor: "#bfe6ff"

        property real anchorRx: 0.0
        property real anchorRy: 0.0
        property int textAlign: Text.AlignHCenter
        property real anchorRot: 0.0

        // Animated choreography channels
        property real slotOpacity: 0.0
        property real slotScale: 1.0
        property real slotOffsetX: 0.0
        property real slotOffsetY: 0.0
        property real slotRotation: 0.0
        property real slotBlur: 0.0
        property real scatterProgress: 1.0  // 0 = scattered afar, 1 = assembled cleanly
        property real splitProgress: 1.0    // 0 -> 1 staggered chunk slide
        property real verticalProgress: 1.0 // 0 -> 1 calligraphy reveal
        property real beatShakeX: 0.0
        property real beatShakeY: 0.0
        property real beatScaleBoost: 0.0
        property real chromaSplit: 0.0

        readonly property real maxTextWidth: Math.min(Math.max(460, stage.width * 0.72), 920)

        // Responsive dramatic typography sizing
        readonly property real baseFontPx: {
            const vw = Math.max(760, stage.width)
            const len = lineText.length
            let px = vw * 0.048
            if (mood === "pulseFlash")
                px *= 1.22
            else if (mood === "kineticSplit")
                px *= 1.12
            else if (mood === "vertical")
                px *= 0.96
            else if (mood === "typewriter")
                px *= 0.88

            if (len > 28)
                px *= 0.64
            else if (len > 20)
                px *= 0.76
            else if (len > 13)
                px *= 0.88
            else if (len <= 6)
                px *= 1.24

            return Math.round(Math.max(26, Math.min(82, px)))
        }

        function clearImmediate() {
            enterAnim.stop()
            leaveAnim.stop()
            beatAnim.stop()
            chromaAnim.stop()
            driftAnim.stop()
            occupied = false
            isLeaving = false
            slotOpacity = 0
            slotBlur = 0
            lineText = ""
            translationText = ""
            tokens = []
            chunks = []
            verticalCols = []
        }

        function enter(lineObj, moodKey, varIdx, lineDur, tokenList, chunkList, vCols, paletteObj, typoObj, anchorObj, hlWord) {
            leaveAnim.stop()
            enterAnim.stop()
            beatAnim.stop()
            chromaAnim.stop()
            driftAnim.stop()

            occupied = true
            isLeaving = false
            mood = moodKey
            variant = varIdx
            lineText = String(lineObj.text || "").trim()
            highlightWord = String(hlWord || "")
            translationText = String(lineObj.translation || "").trim()
            lineStartMs = lineObj.time || 0
            lineDurationMs = lineDur
            tokens = tokenList
            chunks = chunkList
            verticalCols = vCols

            fontFamily = typoObj.family
            fontWeight = typoObj.weight
            fontItalic = typoObj.italic
            letterSpacing = typoObj.letterSpacing

            mainColor = paletteObj.main
            accentTextColor = paletteObj.accent
            glowColor = paletteObj.glow
            altColor = paletteObj.alt

            anchorRx = anchorObj.rx
            anchorRy = anchorObj.ry
            textAlign = anchorObj.align
            anchorRot = anchorObj.rot

            beatShakeX = 0
            beatShakeY = 0
            beatScaleBoost = 0
            chromaSplit = 0
            scatterProgress = 1.0
            splitProgress = 1.0
            verticalProgress = 1.0

            const k = stage.intensityScale

            if (mood === "scatter") {
                slotOpacity = 0.0
                slotScale = 1.08
                slotOffsetX = 0
                slotOffsetY = 0
                slotRotation = anchorRot * 1.4
                slotBlur = 0.0
                scatterProgress = 0.0
                enterDuration = 620
                enterEasing = Easing.OutExpo
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
            } else if (mood === "pulseFlash") {
                slotOpacity = 0.0
                slotScale = 1.48 + 0.12 * k
                slotOffsetX = (varIdx === 1 ? -65 : varIdx === 2 ? 65 : 0) * k
                slotOffsetY = (varIdx === 0 ? 36 : -22) * k
                slotRotation = anchorRot + (varIdx === 1 ? -5.5 : 5.5) * k
                slotBlur = 0.0
                enterDuration = 230
                enterEasing = Easing.OutBack
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
                chromaPeak = 10.5 * k
                chromaAnim.restart()
            } else if (mood === "kineticSplit") {
                slotOpacity = 0.0
                slotScale = 0.96
                slotOffsetX = 0
                slotOffsetY = 16 * k
                slotRotation = anchorRot
                slotBlur = 0.0
                splitProgress = 0.0
                enterDuration = 540
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
            } else if (mood === "vertical") {
                slotOpacity = 0.0
                slotScale = 0.94
                slotOffsetX = 0
                slotOffsetY = -28 * k
                slotRotation = 0
                slotBlur = 0.32
                verticalProgress = 0.0
                enterDuration = 720
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = 0
                enterAnim.restart()
            } else if (mood === "inkBloom") {
                slotOpacity = 0.0
                slotScale = 0.84
                slotOffsetX = 0
                slotOffsetY = 24 * k
                slotRotation = 0
                slotBlur = 0.94 * Math.min(1.25, k)
                enterDuration = 900
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = 0
                enterAnim.restart()
                driftFrom = 1.0
                driftTo = 1.08
                driftDur = Math.max(2200, lineDur)
                driftAnim.restart()
            } else if (mood === "glitchSlice") {
                slotOpacity = 0.0
                slotScale = 1.24 + 0.08 * k
                slotOffsetX = (varIdx % 2 === 0 ? -72 : 72) * k
                slotOffsetY = 0
                slotRotation = anchorRot
                slotBlur = 0.0
                enterDuration = 190
                enterEasing = Easing.OutExpo
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
                chromaPeak = 12.5 * k
                chromaAnim.restart()
            } else if (mood === "echoTrail") {
                slotOpacity = 0.0
                slotScale = 0.88
                slotOffsetX = (varIdx % 2 === 0 ? -42 : 42) * k
                slotOffsetY = 26 * k
                slotRotation = anchorRot
                slotBlur = 0.25
                enterDuration = 520
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
            } else if (mood === "mist") {
                slotOpacity = 0.0
                slotScale = 0.90
                slotOffsetX = (varIdx === 1 ? -32 : varIdx === 2 ? 32 : 0) * k
                slotOffsetY = 38 * k
                slotRotation = anchorRot
                slotBlur = 0.78 * Math.min(1.25, k)
                enterDuration = 760
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
                driftFrom = 1.0
                driftTo = 1.06
                driftDur = Math.max(2000, lineDur)
                driftAnim.restart()
            } else if (mood === "wave") {
                slotOpacity = 0.0
                slotScale = 0.92
                slotOffsetX = 0
                slotOffsetY = 26 * k
                slotRotation = anchorRot
                slotBlur = 0.24
                enterDuration = 460
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
            } else if (mood === "typewriter") {
                slotOpacity = 0.0
                slotScale = 0.98
                slotOffsetX = -18 * k
                slotOffsetY = 0
                slotRotation = 0
                slotBlur = 0.0
                enterDuration = 220
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = 0
                enterAnim.restart()
            } else { // karaokePop
                slotOpacity = 0.0
                slotScale = 0.95
                slotOffsetX = 0
                slotOffsetY = 18 * k
                slotRotation = anchorRot
                slotBlur = 0.0
                enterDuration = 280
                enterEasing = Easing.OutCubic
                enterTargetScale = 1.0
                enterTargetX = 0
                enterTargetY = 0
                enterTargetRot = anchorRot
                enterAnim.restart()
            }
        }

        function leave(moodKey, varIdx) {
            if (!occupied)
                return
            enterAnim.stop()
            driftAnim.stop()
            isLeaving = true
            const k = stage.intensityScale

            if (moodKey === "scatter") {
                leaveDuration = 480
                leaveTargetScale = 1.15
                leaveTargetX = 0
                leaveTargetY = 0
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.15
                leaveScatterTo = -0.95 // explode outward in opposite directions!
            } else if (moodKey === "pulseFlash") {
                leaveDuration = 220
                leaveTargetScale = 0.72
                leaveTargetX = (varIdx === 1 ? 110 : varIdx === 2 ? -110 : 0) * k
                leaveTargetY = (varIdx === 0 ? -55 : 28) * k
                leaveTargetRot = anchorRot + (varIdx === 1 ? 5.0 : -5.0) * k
                leaveTargetBlur = 0.0
                leaveScatterTo = 1.0
                chromaPeak = 8.5 * k
                chromaAnim.restart()
            } else if (moodKey === "inkBloom") {
                leaveDuration = 720
                leaveTargetScale = 1.18
                leaveTargetX = 0
                leaveTargetY = -28 * k
                leaveTargetRot = 0
                leaveTargetBlur = 0.96
                leaveScatterTo = 1.0
            } else if (moodKey === "glitchSlice") {
                leaveDuration = 190
                leaveTargetScale = 0.82
                leaveTargetX = (varIdx % 2 === 0 ? 120 : -120) * k
                leaveTargetY = 0
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.0
                leaveScatterTo = 1.0
                chromaPeak = 11.0 * k
                chromaAnim.restart()
            } else if (moodKey === "echoTrail") {
                leaveDuration = 460
                leaveTargetScale = 1.12
                leaveTargetX = (varIdx % 2 === 0 ? 54 : -54) * k
                leaveTargetY = -28 * k
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.42
                leaveScatterTo = 1.0
            } else if (moodKey === "mist") {
                leaveDuration = 600
                leaveTargetScale = 1.09
                leaveTargetX = (varIdx === 1 ? 36 : -36) * k
                leaveTargetY = -48 * k
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.85 * Math.min(1.2, k)
                leaveScatterTo = 1.0
            } else if (moodKey === "vertical") {
                leaveDuration = 520
                leaveTargetScale = 0.95
                leaveTargetX = 0
                leaveTargetY = 44 * k
                leaveTargetRot = 0
                leaveTargetBlur = 0.45
                leaveScatterTo = 1.0
            } else if (moodKey === "kineticSplit") {
                leaveDuration = 340
                leaveTargetScale = 0.92
                leaveTargetX = (varIdx % 2 === 0 ? -90 : 90) * k
                leaveTargetY = -20 * k
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.22
                leaveScatterTo = 1.0
            } else if (moodKey === "typewriter") {
                leaveDuration = 240
                leaveTargetScale = 0.96
                leaveTargetX = 32 * k
                leaveTargetY = -12 * k
                leaveTargetRot = 0
                leaveTargetBlur = 0.0
                leaveScatterTo = 1.0
            } else {
                leaveDuration = 380
                leaveTargetScale = 0.90
                leaveTargetX = 0
                leaveTargetY = -34 * k
                leaveTargetRot = anchorRot
                leaveTargetBlur = 0.30
                leaveScatterTo = 1.0
            }
            leaveAnim.restart()
        }

        function triggerBeat(strength) {
            if (!occupied || isLeaving)
                return
            const k = stage.intensityScale * Math.max(0.55, Math.min(1.25, strength))

            if (mood === "pulseFlash" || mood === "glitchSlice") {
                const angle = ((stage.analyzer ? stage.analyzer.beatCount : 1) * 137.5) * Math.PI / 180.0
                shakePeakX = Math.cos(angle) * (mood === "glitchSlice" ? 13.0 : 10.5) * k
                shakePeakY = Math.sin(angle) * (mood === "glitchSlice" ? 4.5 : 7.5) * k
                scalePeak = 0.085 * k
                beatAnim.restart()
                chromaPeak = (mood === "glitchSlice" ? 11.5 : 8.0) * k
                chromaAnim.restart()
            } else if (mood === "scatter" || mood === "kineticSplit" || mood === "echoTrail") {
                const dir = ((stage.analyzer ? stage.analyzer.beatCount : 0) % 2 === 0) ? 1 : -1
                shakePeakX = dir * 4.5 * k
                shakePeakY = -5.5 * k
                scalePeak = 0.055 * k
                beatAnim.restart()
                if (strength > 0.62) {
                    chromaPeak = 5.0 * k
                    chromaAnim.restart()
                }
            } else if (mood === "karaokePop" || mood === "wave" || mood === "typewriter") {
                shakePeakX = 0
                shakePeakY = -3.8 * k
                scalePeak = 0.036 * k
                beatAnim.restart()
            } else {
                shakePeakX = 0
                shakePeakY = -1.6 * k
                scalePeak = 0.018 * k
                beatAnim.restart()
            }
        }

        property int enterDuration: 420
        property int enterEasing: Easing.OutCubic
        property real enterTargetScale: 1.0
        property real enterTargetX: 0
        property real enterTargetY: 0
        property real enterTargetRot: 0

        property int leaveDuration: 360
        property real leaveTargetScale: 0.94
        property real leaveTargetX: 0
        property real leaveTargetY: -26
        property real leaveTargetRot: 0
        property real leaveTargetBlur: 0.25
        property real leaveScatterTo: 1.0

        property real driftFrom: 1.0
        property real driftTo: 1.05
        property int driftDur: 3000

        property real shakePeakX: 0
        property real shakePeakY: 0
        property real scalePeak: 0.04
        property real chromaPeak: 6.0

        ParallelAnimation {
            id: enterAnim
            NumberAnimation {
                target: slot; property: "slotOpacity"; to: 1.0
                duration: Math.max(130, slot.enterDuration * 0.65); easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: slot; property: "slotScale"; to: slot.enterTargetScale
                duration: slot.enterDuration; easing.type: slot.enterEasing
            }
            NumberAnimation {
                target: slot; property: "slotOffsetX"; to: slot.enterTargetX
                duration: slot.enterDuration; easing.type: slot.enterEasing
            }
            NumberAnimation {
                target: slot; property: "slotOffsetY"; to: slot.enterTargetY
                duration: slot.enterDuration; easing.type: slot.enterEasing
            }
            NumberAnimation {
                target: slot; property: "slotRotation"; to: slot.enterTargetRot
                duration: slot.enterDuration; easing.type: slot.enterEasing
            }
            NumberAnimation {
                target: slot; property: "slotBlur"; to: 0.0
                duration: slot.enterDuration; easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: slot; property: "scatterProgress"; to: 1.0
                duration: Math.max(420, slot.enterDuration); easing.type: Easing.OutExpo
            }
            NumberAnimation {
                target: slot; property: "splitProgress"; to: 1.0
                duration: Math.max(440, slot.enterDuration); easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: slot; property: "verticalProgress"; to: 1.0
                duration: Math.max(580, slot.enterDuration); easing.type: Easing.OutCubic
            }
        }

        ParallelAnimation {
            id: leaveAnim
            NumberAnimation {
                target: slot; property: "slotOpacity"; to: 0.0
                duration: slot.leaveDuration; easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: slot; property: "slotScale"; to: slot.leaveTargetScale
                duration: slot.leaveDuration; easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: slot; property: "slotOffsetX"; to: slot.leaveTargetX
                duration: slot.leaveDuration; easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: slot; property: "slotOffsetY"; to: slot.leaveTargetY
                duration: slot.leaveDuration; easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: slot; property: "slotRotation"; to: slot.leaveTargetRot
                duration: slot.leaveDuration; easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: slot; property: "slotBlur"; to: slot.leaveTargetBlur
                duration: slot.leaveDuration; easing.type: Easing.InQuad
            }
            NumberAnimation {
                target: slot; property: "scatterProgress"; to: slot.leaveScatterTo
                duration: slot.leaveDuration; easing.type: Easing.InExpo
            }
            onFinished: {
                if (slot.isLeaving) {
                    slot.occupied = false
                    slot.isLeaving = false
                }
            }
        }

        NumberAnimation {
            id: driftAnim
            target: slot
            property: "slotScale"
            from: slot.driftFrom
            to: slot.driftTo
            duration: slot.driftDur
            easing.type: Easing.Linear
        }

        ParallelAnimation {
            id: beatAnim
            SequentialAnimation {
                NumberAnimation { target: slot; property: "beatShakeX"; to: slot.shakePeakX; duration: 34; easing.type: Easing.OutQuad }
                NumberAnimation { target: slot; property: "beatShakeX"; to: -slot.shakePeakX * 0.55; duration: 48; easing.type: Easing.InOutQuad }
                NumberAnimation { target: slot; property: "beatShakeX"; to: 0; duration: 85; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                NumberAnimation { target: slot; property: "beatShakeY"; to: slot.shakePeakY; duration: 34; easing.type: Easing.OutQuad }
                NumberAnimation { target: slot; property: "beatShakeY"; to: 0; duration: 120; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                NumberAnimation { target: slot; property: "beatScaleBoost"; to: slot.scalePeak; duration: 42; easing.type: Easing.OutQuad }
                NumberAnimation { target: slot; property: "beatScaleBoost"; to: 0; duration: 175; easing.type: Easing.OutCubic }
            }
        }

        SequentialAnimation {
            id: chromaAnim
            NumberAnimation { target: slot; property: "chromaSplit"; to: slot.chromaPeak; duration: 36; easing.type: Easing.OutQuad }
            NumberAnimation { target: slot; property: "chromaSplit"; to: 0; duration: 185; easing.type: Easing.OutCubic }
        }

        // Giant translucent editorial watermark echoing behind bold poster modes
        Label {
            visible: slot.occupied && slot.slotOpacity > 0.01
                     && (slot.mood === "pulseFlash" || slot.mood === "kineticSplit")
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: -slot.anchorRx * stage.width * 0.45
            anchors.verticalCenterOffset: -slot.anchorRy * stage.height * 0.45
            width: stage.width * 0.94
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
            text: slot.lineText
            textFormat: Text.PlainText
            color: slot.accentTextColor
            opacity: slot.slotOpacity * (0.065 + stage.beatPulse * 0.075 * stage.intensityScale)
            scale: 1.0 + stage.audioBass * 0.08 * stage.intensityScale
            rotation: -slot.anchorRot * 0.6
            font.family: slot.fontFamily
            font.pixelSize: Math.round(slot.baseFontPx * 2.15)
            font.weight: Font.Black
            font.italic: true
        }

        // Positioned lyric choreography container (moves cleanly across 7 spatial regions!)
        Item {
            id: stageBody
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: slot.anchorRx * stage.width + slot.slotOffsetX + slot.beatShakeX
            anchors.verticalCenterOffset: slot.anchorRy * stage.height + slot.slotOffsetY + slot.beatShakeY
            width: slot.maxTextWidth
            height: contentHolder.implicitHeight + 90
            visible: slot.occupied && slot.slotOpacity > 0.004
            opacity: slot.slotOpacity
            scale: slot.slotScale + slot.beatScaleBoost + stage.audioMid * 0.022 * stage.intensityScale
            rotation: slot.slotRotation
            layer.enabled: slot.slotBlur > 0.015
            layer.smooth: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: Math.min(1.0, slot.slotBlur)
                blurMax: 38
            }

            // Plan A Local Soft Text Halo: follows each lyric across all 7 regions so bright
            // AI paintings stay 100% vivid while typography stays razor-sharp & readable!
            Item {
                visible: stage.hasAiBackdrop
                anchors.centerIn: contentHolder
                width: Math.min(stageBody.width + 80, Math.max(360, contentHolder.implicitWidth + 120))
                height: contentHolder.implicitHeight + 84
                z: -1
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width
                    height: parent.height
                    radius: Math.min(width, height) * 0.48
                    color: "#2205070e"
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.78
                    height: parent.height * 0.76
                    radius: Math.min(width, height) * 0.48
                    color: "#2c05070e"
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 0.56
                    height: parent.height * 0.54
                    radius: Math.min(width, height) * 0.48
                    color: "#2605070e"
                }
            }

            ColumnLayout {
                id: contentHolder
                anchors.centerIn: parent
                width: parent.width
                spacing: 16

                // -------------------------------------------------------------
                // VIEW 1: RHYTHMIC WORD-BY-WORD SPRING BOUNCE ("karaokePop")
                // -------------------------------------------------------------
                Item {
                    visible: slot.mood === "karaokePop"
                    Layout.fillWidth: true
                    implicitHeight: karaokeFlow.implicitHeight + 16

                    Label {
                        id: measureKaraoke
                        visible: false
                        text: slot.lineText
                        textFormat: Text.PlainText
                        font.family: slot.fontFamily
                        font.pixelSize: slot.baseFontPx
                        font.weight: slot.fontWeight
                        font.letterSpacing: slot.letterSpacing
                    }

                    Flow {
                        id: karaokeFlow
                        width: Math.min(parent.width, measureKaraoke.implicitWidth + slot.tokens.length * 4 + 24)
                        x: slot.textAlign === Text.AlignLeft ? 0
                         : slot.textAlign === Text.AlignRight ? Math.max(0, parent.width - width)
                         : Math.max(0, (parent.width - width) / 2)
                        spacing: 2

                        Repeater {
                            model: slot.mood === "karaokePop" ? slot.tokens : []
                            delegate: Item {
                                id: kWord
                                required property int index
                                required property var modelData
                                readonly property bool triggered: slot.isLeaving
                                    || stage.livePos >= modelData.startMs - 55
                                readonly property bool singing: !slot.isLeaving
                                    && stage.livePos >= modelData.startMs - 35
                                    && stage.livePos <= modelData.startMs + Math.max(280, modelData.durMs + 160)

                                width: kLabel.implicitWidth
                                height: kLabel.implicitHeight + 10

                                Rectangle {
                                    anchors.centerIn: kLabel
                                    width: kLabel.implicitWidth + 24
                                    height: kLabel.implicitHeight + 12
                                    radius: height / 2
                                    color: slot.glowColor
                                    opacity: kWord.singing ? (0.36 + stage.audioMid * 0.22) : 0.0
                                    Behavior on opacity { NumberAnimation { duration: 160 } }
                                }

                                Label {
                                    id: kLabel
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: kWord.triggered ? (kWord.singing ? -9 * stage.intensityScale : 0) : 34 * stage.intensityScale
                                    text: kWord.modelData.text
                                    textFormat: Text.PlainText
                                    color: kWord.singing ? slot.accentTextColor
                                         : (kWord.index % 3 === 0 ? slot.altColor : slot.mainColor)
                                    opacity: kWord.triggered ? (kWord.singing ? 1.0 : 0.90) : 0.0
                                    scale: kWord.triggered ? (kWord.singing ? 1.16 : 1.0) : 0.48
                                    rotation: kWord.triggered ? 0 : ((kWord.index % 2 === 0 ? -16 : 16) * stage.intensityScale)
                                    font.family: slot.fontFamily
                                    font.pixelSize: slot.baseFontPx
                                    font.weight: slot.fontWeight
                                    font.letterSpacing: slot.letterSpacing
                                    style: Text.Raised
                                    styleColor: "#c8000000"

                                    Behavior on color { ColorAnimation { duration: 180 } }
                                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                                    Behavior on y { NumberAnimation { duration: 310; easing.type: Easing.OutBack } }
                                    Behavior on scale { NumberAnimation { duration: 300; easing.type: Easing.OutBack } }
                                    Behavior on rotation { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 2: 360° FLY-IN & EXPLODE-OUT CHARACTERS ("scatter")
                // -------------------------------------------------------------
                Item {
                    visible: slot.mood === "scatter"
                    Layout.fillWidth: true
                    implicitHeight: scatterFlow.implicitHeight + 16

                    Label {
                        id: measureScatter
                        visible: false
                        text: slot.lineText
                        textFormat: Text.PlainText
                        font.family: slot.fontFamily
                        font.pixelSize: slot.baseFontPx
                        font.weight: slot.fontWeight
                        font.letterSpacing: slot.letterSpacing
                    }

                    Flow {
                        id: scatterFlow
                        width: Math.min(parent.width, measureScatter.implicitWidth + slot.tokens.length * 4 + 24)
                        x: slot.textAlign === Text.AlignLeft ? 0
                         : slot.textAlign === Text.AlignRight ? Math.max(0, parent.width - width)
                         : Math.max(0, (parent.width - width) / 2)
                        spacing: 2

                        Repeater {
                            model: slot.mood === "scatter" ? slot.tokens : []
                            delegate: Item {
                                id: sChar
                                required property int index
                                required property var modelData
                                readonly property real disp: 1.0 - slot.scatterProgress // 1 -> 0 on enter, 0 -> ~1.95 on leave
                                width: sLbl.implicitWidth
                                height: sLbl.implicitHeight + 8

                                Label {
                                    id: sLbl
                                    x: sChar.modelData.sx * sChar.disp * stage.intensityScale
                                    y: sChar.modelData.sy * sChar.disp * stage.intensityScale
                                    rotation: sChar.modelData.srot * sChar.disp * stage.intensityScale
                                    scale: Math.max(0.35, 1.0 + Math.abs(sChar.disp) * 0.45)
                                    text: sChar.modelData.text
                                    textFormat: Text.PlainText
                                    color: stage.lerpColor(slot.mainColor, slot.accentTextColor, sChar.modelData.ratio)
                                    font.family: slot.fontFamily
                                    font.pixelSize: slot.baseFontPx
                                    font.weight: slot.fontWeight
                                    font.letterSpacing: slot.letterSpacing
                                    style: Text.Raised
                                    styleColor: "#c8000000"
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 3: AUDIO-REACTIVE COLOR WAVE ("wave")
                // -------------------------------------------------------------
                Item {
                    visible: slot.mood === "wave"
                    Layout.fillWidth: true
                    implicitHeight: waveFlow.implicitHeight + 28

                    Label {
                        id: measureWave
                        visible: false
                        text: slot.lineText
                        textFormat: Text.PlainText
                        font.family: slot.fontFamily
                        font.pixelSize: slot.baseFontPx
                        font.weight: slot.fontWeight
                        font.letterSpacing: slot.letterSpacing
                    }

                    Flow {
                        id: waveFlow
                        width: Math.min(parent.width, measureWave.implicitWidth + slot.tokens.length * 4 + 24)
                        x: slot.textAlign === Text.AlignLeft ? 0
                         : slot.textAlign === Text.AlignRight ? Math.max(0, parent.width - width)
                         : Math.max(0, (parent.width - width) / 2)
                        spacing: 2

                        Repeater {
                            model: slot.mood === "wave" ? slot.tokens : []
                            delegate: Item {
                                id: wChar
                                required property int index
                                required property var modelData
                                readonly property real amp: (9.0 + stage.audioEnergy * 18.0 + stage.beatPulse * 10.0) * stage.intensityScale
                                readonly property real waveVal: Math.sin(stage.stageTime * 4.4 - index * 0.58)
                                width: wLbl.implicitWidth
                                height: wLbl.implicitHeight + 14

                                Label {
                                    id: wLbl
                                    y: wChar.waveVal * wChar.amp
                                    rotation: wChar.waveVal * 4.5 * stage.intensityScale
                                    text: wChar.modelData.text
                                    textFormat: Text.PlainText
                                    color: stage.lerpColor(slot.mainColor, slot.accentTextColor,
                                                           (wChar.modelData.ratio + 0.5 + wChar.waveVal * 0.25) % 1.0)
                                    font.family: slot.fontFamily
                                    font.pixelSize: slot.baseFontPx
                                    font.weight: slot.fontWeight
                                    font.letterSpacing: slot.letterSpacing
                                    style: Text.Raised
                                    styleColor: "#c8000000"
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 4: RHYTHMIC TYPEWRITER + BLINKING NEON CURSOR ("typewriter")
                // -------------------------------------------------------------
                Item {
                    id: typewriterBox
                    visible: slot.mood === "typewriter"
                    Layout.fillWidth: true
                    implicitHeight: typeRow.implicitHeight + 16

                    readonly property int shownCount: {
                        if (slot.mood !== "typewriter" || !slot.tokens.length)
                            return 0
                        if (slot.isLeaving)
                            return slot.tokens.length
                        let cnt = 0
                        for (let i = 0; i < slot.tokens.length; ++i) {
                            if (stage.livePos >= slot.tokens[i].startMs - 50)
                                cnt = i + 1
                            else
                                break
                        }
                        return Math.max(1, cnt)
                    }

                    readonly property string typedSlice: {
                        if (slot.mood !== "typewriter")
                            return ""
                        let s = ""
                        const lim = Math.min(shownCount, slot.tokens.length)
                        for (let i = 0; i < lim; ++i)
                            s += slot.tokens[i].text
                        return s
                    }

                    Row {
                        id: typeRow
                        spacing: 6
                        x: slot.textAlign === Text.AlignRight ? Math.max(0, typewriterBox.width - width)
                         : slot.textAlign === Text.AlignHCenter ? Math.max(0, (typewriterBox.width - width) / 2) : 0

                        Label {
                            id: typeLbl
                            width: Math.min(slot.maxTextWidth - 20, implicitWidth)
                            wrapMode: Text.Wrap
                            text: typewriterBox.typedSlice
                            textFormat: Text.PlainText
                            color: slot.mainColor
                            font.family: slot.fontFamily
                            font.pixelSize: slot.baseFontPx
                            font.weight: slot.fontWeight
                            font.letterSpacing: slot.letterSpacing
                            style: Text.Raised
                            styleColor: "#c8000000"
                        }

                        // Neon pulsing cursor
                        Rectangle {
                            width: Math.max(4, slot.baseFontPx * 0.11)
                            height: Math.max(28, slot.baseFontPx * 1.05)
                            radius: width / 2
                            anchors.verticalCenter: typeLbl.verticalCenter
                            color: slot.accentTextColor
                            opacity: 0.45 + 0.55 * Math.abs(Math.sin(stage.stageTime * 5.8))
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 5: ASYMMETRIC MAGAZINE POSTER CHUNKS ("kineticSplit")
                // -------------------------------------------------------------
                ColumnLayout {
                    visible: slot.mood === "kineticSplit"
                    Layout.fillWidth: true
                    spacing: 10

                    // Accent color editorial rule bar
                    Rectangle {
                        Layout.alignment: slot.textAlign === Text.AlignLeft ? Qt.AlignLeft
                                        : slot.textAlign === Text.AlignRight ? Qt.AlignRight : Qt.AlignHCenter
                        width: (54 + stage.audioBass * 72 * stage.intensityScale) * slot.splitProgress
                        height: 4
                        radius: 2
                        color: slot.accentTextColor
                    }

                    Repeater {
                        model: slot.mood === "kineticSplit" ? slot.chunks : []
                        delegate: Item {
                            id: chunkBox
                            required property int index
                            required property var modelData
                            readonly property real delayNorm: Math.min(0.60, modelData.delayMs / 900.0)
                            readonly property real localP: Math.max(0, Math.min(1, (slot.splitProgress - delayNorm) / Math.max(0.25, 1.0 - delayNorm)))
                            readonly property real dir: index % 2 === 0 ? -1 : 1
                            readonly property real staggerX: slot.chunks.length > 1 ? (index === 0 ? -42 : 42) : 0

                            Layout.fillWidth: true
                            implicitHeight: chunkLabel.implicitHeight + 6

                            Label {
                                id: chunkLabel
                                width: parent.width
                                x: (slot.textAlign === Text.AlignHCenter ? chunkBox.staggerX : 0)
                                   + chunkBox.dir * (1.0 - chunkBox.localP) * 110 * stage.intensityScale
                                y: (1.0 - chunkBox.localP) * 18
                                horizontalAlignment: slot.textAlign
                                wrapMode: Text.Wrap
                                text: chunkBox.modelData.text
                                textFormat: Text.PlainText
                                color: chunkBox.modelData.emphasized ? slot.accentTextColor : slot.mainColor
                                opacity: Math.min(1.0, chunkBox.localP * 1.25)
                                font.family: chunkBox.modelData.emphasized ? slot.fontFamily : "Noto Serif CJK SC"
                                font.pixelSize: Math.round(slot.baseFontPx * (chunkBox.modelData.emphasized ? 1.18 : 0.78))
                                font.weight: chunkBox.modelData.emphasized ? Font.Black : Font.Medium
                                font.italic: chunkBox.modelData.emphasized && slot.fontItalic
                                font.letterSpacing: chunkBox.modelData.emphasized ? 2.2 : 1.0
                                style: Text.Raised
                                styleColor: "#cc000000"
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 6: ORIENTAL VERTICAL CALLIGRAPHY ("vertical")
                // -------------------------------------------------------------
                Item {
                    visible: slot.mood === "vertical"
                    Layout.fillWidth: true
                    implicitHeight: Math.min(stage.height * 0.68, Math.max(220, vertRow.implicitHeight + 24))

                    Row {
                        id: vertRow
                        anchors.centerIn: parent
                        spacing: 24

                        // Thin vertical hairline decoration + seal dot
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 1.5
                                height: 48 * slot.verticalProgress
                                color: Qt.rgba(slot.accentTextColor.r, slot.accentTextColor.g, slot.accentTextColor.b, 0.55)
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 8; height: 8; radius: 4
                                color: slot.accentTextColor
                                opacity: 0.85
                            }
                        }

                        Repeater {
                            model: slot.mood === "vertical" ? slot.verticalCols : []
                            delegate: Column {
                                id: vCol
                                required property int index
                                required property var modelData
                                spacing: 4
                                anchors.top: parent.top
                                anchors.topMargin: index * 24

                                Repeater {
                                    model: vCol.modelData.chars
                                    delegate: Label {
                                        required property int index
                                        required property string modelData
                                        readonly property real p: Math.max(0, Math.min(1, slot.verticalProgress * 1.6 - index * 0.09))
                                        text: modelData
                                        textFormat: Text.PlainText
                                        color: (vCol.index === 0 && index === 0) ? slot.accentTextColor : slot.mainColor
                                        opacity: p
                                        scale: 0.86 + p * 0.14
                                        font.family: slot.fontFamily
                                        font.pixelSize: Math.min(44, Math.max(26, Math.round(slot.baseFontPx * 0.86)))
                                        font.weight: Font.Normal
                                        style: Text.Raised
                                        styleColor: "#cc000000"
                                    }
                                }
                            }
                        }
                    }
                }

                // -------------------------------------------------------------
                // VIEW 7: HERO SINGLE-LINE ("pulseFlash" | "mist" | "inkBloom" | "glitchSlice" | "echoTrail")
                // -------------------------------------------------------------
                Item {
                    visible: slot.mood === "pulseFlash" || slot.mood === "mist"
                          || slot.mood === "inkBloom" || slot.mood === "glitchSlice" || slot.mood === "echoTrail"
                    Layout.fillWidth: true
                    implicitHeight: heroLabel.implicitHeight + 28

                    // Echo trail layered ghosts (signature of "echoTrail")
                    Label {
                        visible: slot.mood === "echoTrail"
                        anchors.centerIn: heroLabel
                        anchors.horizontalCenterOffset: -20 - stage.audioBass * 22 * stage.intensityScale
                        anchors.verticalCenterOffset: 12 + stage.audioBass * 12 * stage.intensityScale
                        width: heroLabel.width
                        text: slot.lineText
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: heroLabel.horizontalAlignment
                        color: slot.altColor
                        opacity: 0.22 + stage.audioMid * 0.14
                        font: heroLabel.font
                    }
                    Label {
                        visible: slot.mood === "echoTrail"
                        anchors.centerIn: heroLabel
                        anchors.horizontalCenterOffset: 20 + stage.audioBass * 22 * stage.intensityScale
                        anchors.verticalCenterOffset: -12 - stage.audioBass * 12 * stage.intensityScale
                        width: heroLabel.width
                        text: slot.lineText
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: heroLabel.horizontalAlignment
                        color: slot.accentTextColor
                        opacity: 0.26 + stage.beatPulse * 0.18
                        font: heroLabel.font
                    }

                    // Glitch upper slice tear (signature of "glitchSlice")
                    Item {
                        visible: slot.mood === "glitchSlice" && (slot.chromaSplit > 0.4 || stage.beatPulse > 0.35)
                        anchors.left: heroLabel.left
                        anchors.right: heroLabel.right
                        anchors.top: heroLabel.top
                        height: heroLabel.height * 0.46
                        clip: true
                        Label {
                            x: (slot.chromaSplit + stage.beatPulse * 10) * stage.intensityScale
                            y: 0
                            width: heroLabel.width
                            text: slot.lineText
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            horizontalAlignment: heroLabel.horizontalAlignment
                            color: "#3ef4ff"
                            opacity: 0.72
                            font: heroLabel.font
                        }
                    }

                    // Cyan chromatic RGB split ghost
                    Label {
                        visible: slot.chromaSplit > 0.3
                        anchors.centerIn: heroLabel
                        anchors.horizontalCenterOffset: -slot.chromaSplit
                        anchors.verticalCenterOffset: -slot.chromaSplit * 0.28
                        width: heroLabel.width
                        text: slot.lineText
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: heroLabel.horizontalAlignment
                        color: "#3ef4ff"
                        opacity: Math.min(0.78, slot.chromaSplit / 8.0)
                        font: heroLabel.font
                    }

                    // Magenta/accent chromatic RGB split ghost
                    Label {
                        visible: slot.chromaSplit > 0.3
                        anchors.centerIn: heroLabel
                        anchors.horizontalCenterOffset: slot.chromaSplit
                        anchors.verticalCenterOffset: slot.chromaSplit * 0.28
                        width: heroLabel.width
                        text: slot.lineText
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: heroLabel.horizontalAlignment
                        color: slot.accentTextColor
                        opacity: Math.min(0.82, slot.chromaSplit / 7.5)
                        font: heroLabel.font
                    }

                    // Luminous color bloom behind text
                    Label {
                        anchors.centerIn: heroLabel
                        width: heroLabel.width
                        text: slot.lineText
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: heroLabel.horizontalAlignment
                        color: slot.glowColor
                        opacity: (slot.mood === "pulseFlash" || slot.mood === "glitchSlice")
                            ? Math.min(0.58, 0.22 + stage.beatPulse * 0.36 * stage.intensityScale)
                            : Math.min(0.40, 0.14 + stage.audioMid * 0.24 * stage.intensityScale)
                        scale: 1.028
                        font: heroLabel.font
                    }

                    Label {
                        id: heroLabel
                        anchors.centerIn: parent
                        width: parent.width
                        text: slot.hasHighlight ? slot.heroRichText : slot.lineText
                        textFormat: slot.hasHighlight ? Text.RichText : Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: slot.textAlign
                        color: slot.mainColor
                        font.family: slot.fontFamily
                        font.pixelSize: slot.baseFontPx
                        font.weight: slot.fontWeight
                        font.italic: slot.fontItalic
                        font.letterSpacing: (slot.mood === "mist" || slot.mood === "inkBloom")
                            ? (slot.letterSpacing + stage.audioMid * 2.0) : slot.letterSpacing
                        lineHeight: 1.24
                        style: Text.Raised
                        styleColor: "#cc000000"
                    }
                }

                // Translation subtitle aligned with the current spatial anchor
                Label {
                    visible: stage.showTranslation && slot.translationText.length > 0 && slot.mood !== "vertical"
                    Layout.fillWidth: true
                    text: slot.translationText
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: slot.textAlign
                    color: slot.altColor
                    opacity: 0.84
                    font.family: "Noto Serif CJK SC"
                    font.pixelSize: Math.max(14, Math.round(slot.baseFontPx * 0.36))
                    font.weight: Font.Normal
                    font.letterSpacing: 1.0
                    style: Text.Raised
                    styleColor: "#b8000000"
                }
            }
        }
    }

    LyricSlot { id: slotA }
    LyricSlot { id: slotB }

    // =========================================================================
    // LAYER 3: INTERLUDE / INSTRUMENTAL BREATHING CENTERPIECE
    // =========================================================================
    ColumnLayout {
        anchors.centerIn: parent
        spacing: 22
        opacity: stage.inInterlude ? 1.0 : 0.0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 640; easing.type: Easing.InOutCubic } }

        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: 16
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    readonly property real drive: index === 0 ? stage.audioBass
                        : index === 1 ? stage.audioMid : stage.audioHigh
                    readonly property real d: 10 + drive * 18 * stage.intensityScale + stage.beatPulse * 6
                    width: d
                    height: d
                    radius: d / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: index === 1 ? stage.luminousColor(stage.color3, 0.55)
                         : (index === 0 ? stage.luminousColor(stage.color1, 0.35)
                                        : stage.luminousColor(stage.color2, 0.35))
                    opacity: stage.playing ? Math.min(0.95, 0.45 + drive * 0.50) : 0.28
                    Behavior on width { NumberAnimation { duration: 85; easing.type: Easing.OutQuad } }
                    Behavior on height { NumberAnimation { duration: 85; easing.type: Easing.OutQuad } }
                }
            }
        }

        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 6
            Label {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: Math.min(stage.width * 0.76, 760)
                text: stage.library.lyricsBusy ? "正在加载歌词…"
                    : (stage.track.title || Qt.application.displayName)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: stage.luminousColor(stage.color1, 0.72)
                font.family: "Noto Serif CJK SC"
                font.pixelSize: 26
                font.weight: Font.DemiBold
                font.letterSpacing: 3.0
                style: Text.Raised
                styleColor: "#cc000000"
            }
            Label {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: Math.min(stage.width * 0.76, 680)
                visible: text.length > 0
                text: stage.instrumentalTrack
                    ? [stage.track.artist, "纯音乐"].filter(Boolean).join(" · ")
                    : (stage.track.artist || "")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: "#88ffffff"
                font.family: "Noto Serif CJK SC"
                font.pixelSize: 13
                font.letterSpacing: 1.5
            }
        }
    }
}
