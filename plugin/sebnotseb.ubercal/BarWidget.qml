import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The merged ubercal calendar in the bar: the next event (or the one running
// now) as a label, the next seven days as a card on click, and a notification
// ten minutes before each timed event. Data comes from ~/.local/bin/ubercal-bar,
// which talks to ubercal's MCP server.
BarWidget {
  id: root
  moduleName: "sebnotseb.ubercal"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property var events: []
  property bool needsLogin: false
  property bool stale: false
  property double updatedAt: 0
  property double now: Date.now()
  property bool popupOpen: false
  property bool refreshPending: false
  property string pendingCommand: "events"
  property var notified: ({})
  property string draft: ""
  property var preview: null
  property string addStatus: ""
  property bool addFailed: false

  readonly property string helper: Quickshell.env("HOME") + "/.local/bin/ubercal-bar"
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { popupOpen = false }

  // An IPC target routes to one instance; relay to every live one.
  function peers() {
    var items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    return items.filter(function(w) { return w && typeof w.togglePanel === "function" })
  }
  function togglePanel() { popupOpen = !popupOpen; if (popupOpen) refresh(true) }
  function quickAdd(text) {
    popupOpen = true
    if (loadedField) loadedField.text = text
    draft = text
    addDraft()
  }

  function refresh(sync) {
    pendingCommand = sync ? "sync" : (pendingCommand === "sync" && refreshPending ? "sync" : "events")
    if (proc.running) { refreshPending = true; return }
    proc.command = [helper, pendingCommand]
    proc.running = true
  }

  function load(text) {
    var data
    try { data = JSON.parse(text) } catch (e) { return }
    if (!data) return
    needsLogin = data.ok === false && data.reason === "login"
    if (data.ok) {
      events = Array.isArray(data.events) ? data.events.slice(0, 400) : []
      stale = !!data.stale
      updatedAt = Number(data.at) || 0
    }
  }

  function previewText(p) {
    if (!p || !p.title) return ""
    var d = new Date(p.startMs), day = dayName(dayStart(p.startMs))
    var when = p.allDay ? day + ", " + strings.t("allDay").toLowerCase() : day + ", " + hhmm(p.startMs) + "–" + hhmm(p.endMs)
    return "→ " + when + " · " + p.title
  }

  function addDraft() {
    var text = draft.trim()
    if (!text || adder.running) return
    addStatus = strings.t("adding"); addFailed = false
    adder.command = [helper, "add", text]
    adder.running = true
  }

  function hhmm(ms) { return new Date(ms).toLocaleTimeString(locale, "HH:mm") }

  function dayStart(ms) { var d = new Date(ms); d.setHours(0, 0, 0, 0); return d.getTime() }

  // The event running now (timed, not all-day), else the next one today.
  readonly property var current: {
    var t = now, endOfDay = dayStart(t) + 86400000
    var running = null, next = null
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (e.allDay || e.end <= t) continue
      if (e.start <= t) { if (!running) running = e }
      else if (e.start < endOfDay && (!next || e.start < next.start)) next = e
    }
    return running ? { event: running, running: true } : (next ? { event: next, running: false } : null)
  }

  function shorten(text, n) { return text.length > n ? text.slice(0, n - 1) + "…" : text }

  // The bar's only clock: the time in the format shell.json gives this
  // widget (like omarchy.clock's), then the event running or coming next.
  readonly property string clockFormat: setting("format", "HH:mm")
  readonly property string clockText: clock.date.toLocaleTimeString(locale, clockFormat)
  readonly property string eventText: {
    if (needsLogin || !current) return ""
    var e = current.event
    if (current.running) return strings.t("now").arg(shorten(e.title, 30))
    return hhmm(e.start) + " " + shorten(e.title, 30)
  }
  readonly property string label: eventText && !vertical ? clockText + "  ·  " + eventText : clockText

  SystemClock {
    id: clock
    precision: SystemClock.Minutes
    onDateChanged: { root.now = Date.now(); root.notifyDue() }
  }

  // Days with their events, for the card.
  readonly property var days: {
    var groups = [], byDay = {}, today = dayStart(now)
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (e.end <= now && !e.allDay) continue
      if (e.allDay && e.end <= today) continue
      var key = Math.max(dayStart(e.start), today)
      if (!byDay[key]) { byDay[key] = { day: key, items: [] }; groups.push(byDay[key]) }
      byDay[key].items.push(e)
    }
    groups.sort(function(a, b) { return a.day - b.day })
    for (var g = 0; g < groups.length; g++)
      groups[g].items.sort(function(a, b) { return (b.allDay - a.allDay) || (a.start - b.start) })
    return groups
  }

  function dayName(ms) {
    var today = dayStart(now)
    if (ms === today) return strings.t("today")
    if (ms === today + 86400000) return strings.t("tomorrow")
    var s = new Date(ms).toLocaleDateString(locale, "dddd d MMMM")
    return s.charAt(0).toUpperCase() + s.slice(1)
  }

  function notifyDue() {
    var seen = notified, changed = false
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (e.allDay) continue
      var lead = e.start - now
      var key = e.start + "|" + e.title
      if (lead > 0 && lead <= 600000 && !seen[key]) {
        seen[key] = true; changed = true
        var body = strings.t("startsAt").arg(hhmm(e.start)) + (e.location ? " · " + e.location : "")
        Quickshell.execDetached(["notify-send", "-a", "ubercal", "-i", "x-office-calendar", e.title, body])
      }
    }
    if (changed) notified = seen
  }

  ShellIpc {
    target: "ubercal"
    function refresh(): void { root.refresh(false) }
    function sync(): void { root.refresh(true) }
    function add(text: string): void { root.peers().forEach(function(w) { w.quickAdd(text) }) }
    function toggle(): void { root.peers().forEach(function(w) { w.togglePanel() }) }
  }

  Process {
    id: proc
    stdout: StdioCollector { id: out; onStreamFinished: root.load(out.text) }
    onExited: {
      if (root.refreshPending) { root.refreshPending = false; Qt.callLater(function() { root.refresh(root.pendingCommand === "sync") }) }
    }
  }

  Timer { id: parseDelay; interval: 200; onTriggered: { if (root.draft.trim()) { parser.command = [root.helper, "parse", root.draft]; parser.running = true } else root.preview = null } }
  onDraftChanged: { addStatus = ""; parseDelay.restart() }

  Process {
    id: parser
    stdout: StdioCollector { id: parsed; onStreamFinished: { try { root.preview = JSON.parse(parsed.text) } catch (e) { root.preview = null } } }
  }

  Process {
    id: adder
    stdout: StdioCollector {
      id: added
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(added.text) } catch (e) {}
        if (data && data.ok && data.added) {
          root.load(added.text)
          root.addStatus = strings.t("added").arg(root.previewText(data.added).replace(/^→ /, ""))
          root.addFailed = false
          root.draft = ""
          if (root.loadedField) root.loadedField.text = ""
        } else {
          root.addStatus = strings.t("addFailed").arg(data && data.error ? data.error : "?")
          root.addFailed = true
        }
      }
    }
  }

  property Item loadedField: null

  // The time column is as wide as its widest label ("Tutto il giorno" or a
  // time range), so a title never runs under it.
  TextMetrics { id: allDayMetrics; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; text: strings.t("allDay") }
  TextMetrics { id: rangeMetrics; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; text: "00:00–00:00" }
  readonly property real timeColumn: Math.ceil(Math.max(allDayMetrics.advanceWidth, rangeMetrics.advanceWidth)) + Style.space(4)

  // Start from the last copy at once: reading ubercal takes seconds, and the
  // widget is rebuilt on every shell restart, wake and plugin reload.
  Process {
    id: cached
    command: [root.helper, "cached"]
    running: true
    stdout: StdioCollector { id: cachedOut; onStreamFinished: if (root.updatedAt === 0) root.load(cachedOut.text) }
  }

  // Every five minutes, ubercal's own pace; the clock ticks every 30 seconds.
  Timer { interval: 300000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.refresh(false) }
  Timer {
    interval: 30000; running: true; repeat: true
    onTriggered: { root.now = Date.now(); root.notifyDue() }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.label
    tooltipText: root.needsLogin ? strings.t("loginHint") : (root.current ? root.current.event.title : strings.t("noEventsToday"))
    onPressed: function(mouseButton) {
      if (root.needsLogin) { Quickshell.execDetached([root.helper, "login"]); return }
      if (mouseButton === Qt.RightButton) { root.refresh(true); return }
      root.popupOpen = !root.popupOpen
      if (root.popupOpen) root.refresh(true)
    }
  }

  KeyboardPanel {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: field
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(Math.min(column.implicitHeight, Style.space(600)))

    Flickable {
      anchors.fill: parent
      contentHeight: column.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Column {
        id: column
        width: parent.width
        spacing: Style.space(8)

        Row {
          width: parent.width
          Text {
            width: parent.width - refreshLabel.width - calendarLabel.width - Style.space(12)
            textFormat: Text.PlainText
            text: strings.t("agenda")
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
          }
          Text {
            id: calendarLabel
            rightPadding: Style.space(12)
            textFormat: Text.PlainText
            text: "󰸗 " + strings.t("openCalendar")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.close(); Quickshell.execDetached(["omarchy-shell", "ubercal-calendar", "open"]) } }
          }
          Text {
            id: refreshLabel
            textFormat: Text.PlainText
            text: proc.running ? "…" : "󰑐 " + strings.t("refresh")
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.refresh(true) }
          }
        }

        TextField {
          id: field
          width: parent.width
          placeholderText: strings.t("placeholder")
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          onTextChanged: root.draft = text
          Keys.onReturnPressed: function(event) { event.accepted = true; root.addDraft() }
          Keys.onEnterPressed: function(event) { event.accepted = true; root.addDraft() }
          Component.onCompleted: root.loadedField = field
          Keys.onEscapePressed: root.close()
        }

        Text {
          width: parent.width
          visible: text !== ""
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: root.addStatus !== "" ? root.addStatus : (root.draft.trim() ? root.previewText(root.preview) : "")
          color: root.addFailed ? Commons.Color.urgent : Commons.Color.popups.text
          opacity: root.addStatus !== "" ? 1 : 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          visible: root.stale || root.updatedAt > 0
          textFormat: Text.PlainText
          text: root.stale ? strings.t("stale") : strings.t("updated").arg(root.hhmm(root.updatedAt))
          color: Commons.Color.popups.text
          opacity: 0.55
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          visible: root.days.length === 0
          textFormat: Text.PlainText
          text: strings.t("empty")
          color: Commons.Color.popups.text
          opacity: 0.7
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Repeater {
          model: root.days
          delegate: Column {
            required property var modelData
            width: column.width
            spacing: Style.space(4)

            Text {
              textFormat: Text.PlainText
              text: root.dayName(modelData.day)
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              topPadding: Style.space(4)
            }

            Repeater {
              model: modelData.items
              delegate: Row {
                required property var modelData
                width: column.width
                spacing: Style.space(10)
                opacity: modelData.tentative ? 0.6 : 1

                Text {
                  width: root.timeColumn
                  textFormat: Text.PlainText
                  text: modelData.allDay ? strings.t("allDay") : root.hhmm(modelData.start) + "–" + root.hhmm(modelData.end)
                  color: Commons.Color.popups.text
                  opacity: 0.7
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                }
                Column {
                  width: parent.width - root.timeColumn - Style.space(10)
                  Text {
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: modelData.title
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                  }
                  Text {
                    width: parent.width
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    text: String(modelData.calendar).replace(/ \(.*\)$/, "") + (modelData.location ? " · " + modelData.location : "")
                    color: Commons.Color.popups.text
                    opacity: 0.5
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
