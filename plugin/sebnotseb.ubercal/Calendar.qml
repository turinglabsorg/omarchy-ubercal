import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The merged ubercal calendar, large: month, week and day views over a dimmed
// desktop. Opened from the bar widget's agenda or with
// `omarchy-shell ubercal-calendar toggle`. Keys: ←/→ move, T today,
// M month, S/W week, G/D day, Esc closes.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string mode: "month"
  property double cursor: dayStart(Date.now())
  property double now: Date.now()
  property var events: []
  property string loadedKey: ""
  property string wantedKey: ""
  property bool loading: false
  property string error: ""

  readonly property string helper: Quickshell.env("HOME") + "/.local/bin/ubercal-bar"
  readonly property var locale: Qt.locale(Commons.I18n.formatLocale)
  readonly property int dayMs: 86400000

  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color scrim: Commons.Color.menu.scrim
  property color accent: Commons.Color.accent
  property var borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
  property string fontFamily: Style.font.menuFamily
  readonly property int hourHeight: Style.space(44)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---- dates ------------------------------------------------------------

  function dayStart(ms) { var d = new Date(ms); d.setHours(0, 0, 0, 0); return d.getTime() }
  function addDays(ms, n) { var d = new Date(ms); d.setDate(d.getDate() + n); return dayStart(d.getTime()) }
  function mondayOf(ms) { var d = new Date(dayStart(ms)); return addDays(d.getTime(), -((d.getDay() + 6) % 7)) }
  function iso(ms) { var d = new Date(ms); return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) }
  function pad(n) { return (n < 10 ? "0" : "") + n }
  function hhmm(ms) { return new Date(ms).toLocaleTimeString(locale, "HH:mm") }
  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1) }

  // The six weeks around the cursor's month: they hold every week or day
  // the other views can show for that month, so one read serves all three.
  readonly property double gridStart: { var d = new Date(cursor); d.setDate(1); return mondayOf(d.getTime()) }
  readonly property double gridEnd: addDays(gridStart, 42)
  readonly property double weekStart: mondayOf(cursor)

  readonly property string title: {
    var d = new Date(cursor)
    if (mode === "month") return root.cap(d.toLocaleDateString(locale, "MMMM yyyy"))
    if (mode === "week") {
      var a = new Date(weekStart), b = new Date(addDays(weekStart, 6))
      return a.getMonth() === b.getMonth()
        ? a.getDate() + "–" + b.getDate() + " " + b.toLocaleDateString(locale, "MMMM yyyy")
        : a.toLocaleDateString(locale, "d MMM") + " – " + b.toLocaleDateString(locale, "d MMM yyyy")
    }
    return root.cap(d.toLocaleDateString(locale, "dddd d MMMM yyyy"))
  }

  function move(step) {
    var d = new Date(cursor)
    if (mode === "month") { d.setDate(1); d.setMonth(d.getMonth() + step); cursor = d.getTime() }
    else cursor = addDays(cursor, mode === "week" ? 7 * step : step)
  }

  // ---- data -------------------------------------------------------------

  function load(force) {
    var key = iso(gridStart)
    if (!force && key === loadedKey) return
    wantedKey = key
    if (fetch.running) return
    loading = true
    fetch.command = [helper, "range", key, iso(gridEnd)]
    fetch.running = true
  }
  onCursorChanged: if (opened) load(false)

  Process {
    id: fetch
    stdout: StdioCollector {
      id: out
      onStreamFinished: {
        var data = null
        try { data = JSON.parse(out.text) } catch (e) {}
        if (data && data.ok) { root.events = (data.events || []).slice(0, 1500); root.loadedKey = data.from; root.error = "" }
        else root.error = data && data.reason === "login" ? strings.t("loginHint") : (data && data.error ? data.error : "?")
      }
    }
    onExited: {
      root.loading = false
      if (root.wantedKey !== root.loadedKey && root.error === "") Qt.callLater(function() { root.load(false) })
    }
  }

  function eventsOn(day) {
    var end = day + dayMs, list = []
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (e.start < end && (e.end > day || e.start === day)) list.push(e)
    }
    list.sort(function(a, b) { return (b.allDay - a.allDay) || (a.start - b.start) })
    return list
  }

  // Timed events of one day placed side by side where they overlap.
  function layoutDay(day) {
    var end = day + dayMs, timed = []
    for (var i = 0; i < events.length; i++) {
      var e = events[i]
      if (!e.allDay && e.start < end && e.end > day) timed.push(e)
    }
    timed.sort(function(a, b) { return a.start - b.start || b.end - a.end })
    var placed = [], cluster = [], lanes = [], clusterEnd = 0
    function flush() { for (var k = 0; k < cluster.length; k++) cluster[k].lanes = lanes.length; cluster = []; lanes = [] }
    for (var j = 0; j < timed.length; j++) {
      var ev = timed[j], s = Math.max(ev.start, day), f = Math.min(ev.end, end)
      if (cluster.length && s >= clusterEnd) flush()
      var lane = 0
      while (lane < lanes.length && lanes[lane] > s) lane++
      lanes[lane] = f
      var item = { event: ev, top: (s - day) / 3600000, hours: Math.max((f - s) / 3600000, 0.42), lane: lane, lanes: 1 }
      cluster.push(item); placed.push(item)
      clusterEnd = cluster.length === 1 ? f : Math.max(clusterEnd, f)
    }
    flush()
    return placed
  }

  function colorFor(name) {
    var h = 0, s = String(name || "")
    for (var i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) % 997
    var hue = (accent.hslHue + (h % 6) / 6) % 1
    return Qt.hsla(hue, Math.max(0.45, accent.hslSaturation), Math.min(0.62, Math.max(0.5, accent.hslLightness)), 1)
  }

  // ---- open/close -------------------------------------------------------

  function show() { now = Date.now(); if (!opened) cursor = dayStart(now); opened = true; load(true) }
  function dismiss() { opened = false }

  ShellIpc {
    target: "ubercal-calendar"
    function open(): void { root.show() }
    function close(): void { root.dismiss() }
    function toggle(): void { if (root.opened) root.dismiss(); else root.show() }
    function view(mode: string): void { if (["month", "week", "day"].indexOf(mode) >= 0) root.mode = mode; root.show() }
  }

  Timer { interval: 60000; running: root.opened; repeat: true; onTriggered: root.now = Date.now() }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Chip: Rectangle {
    id: chip
    property string label: ""
    property bool active: false
    signal clicked()
    implicitWidth: chipText.implicitWidth + Style.space(20)
    implicitHeight: chipText.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: active ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : (chipMouse.containsMouse ? Commons.Color.menu.selectedBackground : "transparent")
    border.width: 1
    border.color: active ? root.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.15)
    Label { id: chipText; anchors.centerIn: parent; text: chip.label; color: chip.active ? root.accent : root.foreground; font.pixelSize: Style.font.bodySmall }
    MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
  }

  // ---- UI ---------------------------------------------------------------

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "sebnotseb-ubercal"

    Rectangle { anchors.fill: parent; color: root.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    BorderSurface {
      id: card
      width: Math.min(Style.space(1240), panel.width - Style.gapsOut * 4)
      height: Math.min(Style.space(860), panel.height - Style.gapsOut * 4)
      anchors.centerIn: parent
      radius: Style.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.panelPadding

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: body
        anchors.fill: parent
        anchors.margins: Style.space(22)
        focus: true
        Component.onCompleted: forceActiveFocus()
        Connections { target: root; function onOpenedChanged() { if (root.opened) body.forceActiveFocus() } }

        Keys.onPressed: function(event) {
          var k = event.key
          if (k === Qt.Key_Escape) root.dismiss()
          else if (k === Qt.Key_Left || k === Qt.Key_H) root.move(-1)
          else if (k === Qt.Key_Right || k === Qt.Key_L) root.move(1)
          else if (k === Qt.Key_T) root.cursor = root.dayStart(Date.now())
          else if (k === Qt.Key_M) root.mode = "month"
          else if (k === Qt.Key_S || k === Qt.Key_W) root.mode = "week"
          else if (k === Qt.Key_G || k === Qt.Key_D) root.mode = "day"
          else if (k === Qt.Key_R) root.load(true)
          else return
          event.accepted = true
        }

        // Header
        Row {
          id: header
          width: parent.width
          height: Math.max(navPrev.implicitHeight, titleLabel.implicitHeight)
          spacing: Style.space(8)

          Chip { id: navPrev; label: "‹"; onClicked: root.move(-1) }
          Chip { label: "›"; onClicked: root.move(1) }
          Chip { label: strings.t("today"); onClicked: root.cursor = root.dayStart(Date.now()) }
          Label {
            id: titleLabel
            width: header.width - x - modes.width - Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: Style.space(8)
            text: root.title + (root.loading ? "  …" : "")
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          Row {
            id: modes
            spacing: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            Chip { label: strings.t("month"); active: root.mode === "month"; onClicked: root.mode = "month" }
            Chip { label: strings.t("week"); active: root.mode === "week"; onClicked: root.mode = "week" }
            Chip { label: strings.t("day"); active: root.mode === "day"; onClicked: root.mode = "day" }
          }
        }

        Label {
          id: errorLabel
          anchors.top: header.bottom
          anchors.topMargin: Style.space(6)
          width: parent.width
          visible: root.error !== ""
          height: visible ? implicitHeight : 0
          text: root.error
          color: Commons.Color.urgent
          font.pixelSize: Style.font.bodySmall
        }

        Item {
          id: viewArea
          anchors.top: errorLabel.bottom
          anchors.topMargin: Style.space(12)
          anchors.bottom: footer.top
          anchors.bottomMargin: Style.space(8)
          width: parent.width

          // ---- Month ----
          Item {
            anchors.fill: parent
            visible: root.mode === "month"

            Row {
              id: weekdayRow
              width: parent.width
              Repeater {
                model: 7
                delegate: Label {
                  required property int index
                  width: viewArea.width / 7
                  horizontalAlignment: Text.AlignHCenter
                  text: root.cap(new Date(root.addDays(root.mondayOf(root.now), index)).toLocaleDateString(root.locale, "ddd"))
                  opacity: 0.55
                  font.pixelSize: Style.font.bodySmall
                  bottomPadding: Style.space(6)
                }
              }
            }

            Grid {
              id: monthGrid
              anchors.top: weekdayRow.bottom
              anchors.bottom: parent.bottom
              width: parent.width
              columns: 7
              readonly property real cellW: width / 7
              readonly property real cellH: height / 6

              Repeater {
                model: 42
                delegate: Rectangle {
                  id: cell
                  required property int index
                  readonly property double day: root.addDays(root.gridStart, index)
                  readonly property bool inMonth: new Date(day).getMonth() === new Date(root.cursor).getMonth()
                  readonly property bool isToday: day === root.dayStart(root.now)
                  readonly property var items: root.eventsOn(day)
                  readonly property int fits: Math.max(0, Math.floor((height - dayNum.height - Style.space(6)) / (Style.font.bodySmall + Style.space(7))))
                  width: monthGrid.cellW
                  height: monthGrid.cellH
                  color: cellMouse.containsMouse ? Commons.Color.menu.selectedBackground : "transparent"
                  border.width: 1
                  border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)

                  MouseArea {
                    id: cellMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { root.cursor = cell.day; root.mode = "day" }
                  }

                  Rectangle {
                    id: dayNum
                    x: Style.space(6); y: Style.space(5)
                    width: Math.max(dayNumText.implicitWidth + Style.space(10), height)
                    height: dayNumText.implicitHeight + Style.space(4)
                    radius: height / 2
                    color: cell.isToday ? root.accent : "transparent"
                    Label {
                      id: dayNumText
                      anchors.centerIn: parent
                      text: new Date(cell.day).getDate()
                      color: cell.isToday ? root.background : root.foreground
                      opacity: cell.inMonth ? 1 : 0.35
                      font.pixelSize: Style.font.bodySmall
                      font.bold: cell.isToday
                    }
                  }

                  Column {
                    anchors.top: dayNum.bottom
                    anchors.topMargin: Style.space(3)
                    x: Style.space(4)
                    width: parent.width - Style.space(8)
                    spacing: Style.space(2)
                    opacity: cell.inMonth ? 1 : 0.5

                    Repeater {
                      model: cell.items.length > cell.fits ? cell.items.slice(0, Math.max(0, cell.fits - 1)) : cell.items
                      delegate: Rectangle {
                        required property var modelData
                        width: parent.width
                        height: Style.font.bodySmall + Style.space(5)
                        radius: Style.space(3)
                        color: modelData.allDay ? Qt.rgba(c.r, c.g, c.b, 0.22) : "transparent"
                        readonly property color c: root.colorFor(modelData.calendar)
                        Rectangle { visible: !modelData.allDay; width: Style.space(6); height: width; radius: width / 2; color: parent.c; anchors.verticalCenter: parent.verticalCenter; x: Style.space(2) }
                        Label {
                          x: modelData.allDay ? Style.space(4) : Style.space(12)
                          width: parent.width - x - Style.space(2)
                          anchors.verticalCenter: parent.verticalCenter
                          text: (modelData.allDay ? "" : root.hhmm(modelData.start) + " ") + modelData.title
                          font.pixelSize: Style.font.caption
                          opacity: modelData.tentative ? 0.6 : 1
                        }
                      }
                    }
                    Label {
                      visible: cell.items.length > cell.fits && cell.fits > 0
                      text: strings.t("more").arg(cell.items.length - Math.max(0, cell.fits - 1))
                      opacity: 0.6
                      font.pixelSize: Style.font.caption
                      leftPadding: Style.space(4)
                    }
                  }
                }
              }
            }
          }

          // ---- Week / Day ----
          Item {
            id: timeline
            anchors.fill: parent
            visible: root.mode !== "month"
            readonly property int days: root.mode === "week" ? 7 : 1
            readonly property double first: root.mode === "week" ? root.weekStart : root.cursor
            readonly property real gutter: Style.space(52)
            readonly property real colW: (width - gutter) / days

            // Day headings and all-day events
            Row {
              id: dayHeads
              x: timeline.gutter
              width: parent.width - timeline.gutter
              Repeater {
                model: timeline.days
                delegate: Column {
                  id: head
                  required property int index
                  readonly property double day: root.addDays(timeline.first, index)
                  readonly property bool isToday: day === root.dayStart(root.now)
                  width: timeline.colW
                  spacing: Style.space(2)
                  Label {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.cap(new Date(head.day).toLocaleDateString(root.locale, root.mode === "week" ? "ddd d" : "dddd d MMMM"))
                    color: head.isToday ? root.accent : root.foreground
                    font.bold: head.isToday
                    font.pixelSize: Style.font.bodySmall
                    bottomPadding: Style.space(4)
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.cursor = head.day; root.mode = "day" } }
                  }
                  Repeater {
                    model: root.eventsOn(head.day).filter(function(e) { return e.allDay })
                    delegate: Rectangle {
                      required property var modelData
                      readonly property color c: root.colorFor(modelData.calendar)
                      x: Style.space(2)
                      width: head.width - Style.space(4)
                      height: Style.font.bodySmall + Style.space(6)
                      radius: Style.space(3)
                      color: Qt.rgba(c.r, c.g, c.b, 0.25)
                      Label { x: Style.space(5); width: parent.width - Style.space(10); anchors.verticalCenter: parent.verticalCenter; text: modelData.title; font.pixelSize: Style.font.caption }
                    }
                  }
                }
              }
            }

            Flickable {
              id: scroller
              anchors.top: dayHeads.bottom
              anchors.topMargin: Style.space(6)
              anchors.bottom: parent.bottom
              width: parent.width
              contentHeight: root.hourHeight * 24
              clip: true
              boundsBehavior: Flickable.StopAtBounds
              Component.onCompleted: contentY = root.hourHeight * 7
              Connections { target: root; function onModeChanged() { scroller.contentY = root.hourHeight * 7 } }

              // Hour lines
              Repeater {
                model: 24
                delegate: Item {
                  required property int index
                  y: index * root.hourHeight
                  width: scroller.width
                  height: root.hourHeight
                  Label { width: timeline.gutter - Style.space(8); horizontalAlignment: Text.AlignRight; y: -height / 2; text: index === 0 ? "" : root.pad(index) + ":00"; opacity: 0.45; font.pixelSize: Style.font.caption }
                  Rectangle { x: timeline.gutter; width: parent.width - timeline.gutter; height: 1; color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) }
                }
              }

              // Day columns
              Repeater {
                model: timeline.days
                delegate: Item {
                  id: col
                  required property int index
                  readonly property double day: root.addDays(timeline.first, index)
                  x: timeline.gutter + index * timeline.colW
                  width: timeline.colW
                  height: root.hourHeight * 24

                  Rectangle { width: 1; height: parent.height; color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) }

                  Repeater {
                    model: root.layoutDay(col.day)
                    delegate: Rectangle {
                      required property var modelData
                      readonly property color c: root.colorFor(modelData.event.calendar)
                      readonly property real laneW: (col.width - Style.space(6)) / modelData.lanes
                      x: Style.space(3) + modelData.lane * laneW
                      y: modelData.top * root.hourHeight + 1
                      width: laneW - Style.space(2)
                      height: modelData.hours * root.hourHeight - 2
                      radius: Style.space(4)
                      color: Qt.rgba(c.r, c.g, c.b, modelData.event.tentative ? 0.12 : 0.24)
                      border.width: 1
                      border.color: Qt.rgba(c.r, c.g, c.b, 0.7)
                      clip: true
                      Column {
                        x: Style.space(5); y: Style.space(3)
                        width: parent.width - Style.space(10)
                        Label { width: parent.width; text: modelData.event.title; font.pixelSize: Style.font.bodySmall; font.bold: true; wrapMode: Text.Wrap; maximumLineCount: 2 }
                        Label { width: parent.width; text: root.hhmm(modelData.event.start) + "–" + root.hhmm(modelData.event.end) + (modelData.event.location ? " · " + modelData.event.location : ""); opacity: 0.7; font.pixelSize: Style.font.caption }
                        Label { width: parent.width; visible: root.mode === "day"; text: String(modelData.event.calendar).replace(/ \(.*\)$/, ""); opacity: 0.5; font.pixelSize: Style.font.caption }
                      }
                    }
                  }

                  // Now
                  Rectangle {
                    visible: col.day === root.dayStart(root.now)
                    y: (root.now - col.day) / 3600000 * root.hourHeight
                    width: parent.width
                    height: 2
                    color: Commons.Color.urgent
                    Rectangle { x: -4; y: -3; width: 8; height: 8; radius: 4; color: Commons.Color.urgent }
                  }
                }
              }
            }
          }
        }

        Label {
          id: footer
          anchors.bottom: parent.bottom
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: strings.t("calendarKeys")
          opacity: 0.45
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
