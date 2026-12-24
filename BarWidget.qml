import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Reads what Eclipse writes to $XDG_RUNTIME_DIR/eclipse-panel.json and changes the keyboard
// by running `eclipse-panel` with a flag, which hands it to the Eclipse already open.
BarWidget {
  id: root
  moduleName: "unsound-mint.eclipse"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string program: "eclipse-panel"
  readonly property bool showProfile: setting("showProfile", false) === true
  readonly property bool followTheme: setting("followTheme", false) === true

  property bool popupOpen: false
  // The status file's text, empty while Eclipse is not running.
  property string statusText: ""
  property bool installed: true

  readonly property var status: parse(statusText)
  readonly property bool connected: status !== null && status.link === "connected"
  readonly property bool writable: connected && status.writable
  readonly property var lighting: connected ? status.lighting : null
  readonly property var activeProfile: {
    var found = connected ? status.profiles.filter(function(p) { return p.active }) : []
    return found.length > 0 ? found[0] : null
  }
  readonly property string themeColor: hex(Commons.Color.accent)

  readonly property var swatches: [
    { name: "red", hex: "#ff0000" }, { name: "orange", hex: "#ff6000" }, { name: "amber", hex: "#ffbe00" },
    { name: "green", hex: "#00ff28" }, { name: "cyan", hex: "#00dcff" }, { name: "blue", hex: "#003cff" },
    { name: "purple", hex: "#9600ff" }, { name: "pink", hex: "#ff008c" }, { name: "white", hex: "#ffffff" }
  ]

  // What the slider was set to, until Eclipse reports it. Without it the knob jumps back first.
  property int pendingBrightness: -1
  // Between a click on Start Eclipse and its first status.
  property bool starting: false

  onStatusTextChanged: {
    pendingBrightness = -1
    if (statusText !== "") starting = false
  }
  Timer { interval: 2000; running: root.pendingBrightness >= 0; onTriggered: root.pendingBrightness = -1 }
  Timer { interval: 10000; running: root.starting; onTriggered: root.starting = false }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function close() { popupOpen = false }

  // Another program writes the file, so every field is checked before it is shown or used.
  function clean(value, max) {
    return typeof value === "string" ? value.replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g, "").trim().slice(0, max) : ""
  }

  function hex(color) {
    var part = function(v) { return ("0" + Math.round(v * 255).toString(16)).slice(-2) }
    return "#" + part(color.r) + part(color.g) + part(color.b)
  }

  function parse(text) {
    if (text === "" || text.length > 20000) return null
    var raw
    try { raw = JSON.parse(text) } catch (error) { return null }
    if (!raw || raw.format !== 1) return null
    var link = clean(raw.link, 20)
    var out = { link: link, pid: Number.isInteger(raw.pid) ? raw.pid : 0, keyboard: clean(raw.keyboard, 48), writable: raw.writable === true, profiles: [], effects: [], lighting: null }
    if (link !== "connected") return out
    var profiles = Array.isArray(raw.profiles) ? raw.profiles.slice(0, 3) : []
    out.profiles = profiles.filter(function(p) {
      return p && [1, 2, 3].indexOf(p.number) >= 0 && (p.in_use === true || p.active === true)
    }).map(function(p) { return { number: p.number, name: clean(p.name, 40), active: p.active === true } })
    var effects = Array.isArray(raw.effects) ? raw.effects.slice(0, 32) : []
    out.effects = effects.filter(function(e) { return e && /^[a-z-]{1,32}$/.test(e.id) })
      .map(function(e) { return { id: e.id, name: clean(e.name, 32) } })
    var l = raw.lighting
    if (l && /^[a-z-]{1,32}$/.test(l.effect) && /^#[0-9a-f]{6}$/.test(l.color)) {
      out.lighting = {
        effect: l.effect, color: l.color, rainbow: l.rainbow === true, takesColor: l.takes_color === true,
        brightness: Math.max(0, Math.min(4, Number(l.brightness) || 0))
      }
    }
    return out
  }

  function effectName(id) {
    var found = status.effects.filter(function(e) { return e.id === id })
    return found.length > 0 ? found[0].name : id
  }

  // ---- talking to Eclipse ----

  property var queue: []

  // A slider sends many values. Only the last one of each flag waits while a command runs.
  function send(flag, value) {
    if (!writable) return
    queue = queue.filter(function(c) { return c[0] !== flag }).concat([[flag, String(value)]])
    drain()
  }

  function drain() {
    if (commandProc.running || queue.length === 0) return
    var next = queue[0]
    queue = queue.slice(1)
    commandProc.command = [program, next[0], next[1]]
    commandProc.running = true
  }

  // Through uwsm, so Eclipse gets a unit of its own and outlives a shell restart.
  function start(args) {
    Quickshell.execDetached(["uwsm-app", "--", program].concat(args))
  }

  Process { id: commandProc; onExited: Qt.callLater(root.drain) }

  // Looks before the card opens, so the card does not change size while it opens. A crash leaves
  // the status file behind, and a command would then start Eclipse as a child of the shell.
  function open() {
    if (lookProc.running) return
    lookProc.command = ["sh", "-c", "command -v \"$1\" >/dev/null || exit 2; test -d \"/proc/$2\"", "sh", program, String(status ? status.pid : 0)]
    lookProc.running = true
  }

  Process {
    id: lookProc
    onExited: function(code) {
      root.installed = code !== 2
      if (code !== 0) root.statusText = ""
      root.popupOpen = true
    }
  }

  FileView {
    path: Quickshell.env("XDG_RUNTIME_DIR") + "/eclipse-panel.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.statusText = text()
    onLoadFailed: root.statusText = ""
  }

  // The palette and the settings load after the widget does. Those first changes are not the user's.
  property bool settled: false
  Timer { interval: 4000; running: true; onTriggered: root.settled = true }

  onThemeColorChanged: if (followTheme && settled) themeTimer.restart()
  onFollowThemeChanged: if (followTheme && settled) themeTimer.restart()

  // A theme change repaints in steps. The keyboard stores each color it gets, so send the last one.
  Timer {
    id: themeTimer
    interval: 1200
    onTriggered: if (root.lighting && root.lighting.takesColor && root.lighting.color !== root.themeColor) root.send("--color", root.themeColor)
  }

  // ---- bar ----

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰌌" + (root.showProfile && root.activeProfile && !vertical ? " " + root.activeProfile.name : "")
    dimmed: !root.connected
    tooltipText: root.popupOpen ? "" : root.status === null ? strings.t("notRunning")
      : root.status.link === "not-allowed" ? strings.t("notAllowed")
      : root.status.link === "failed" ? strings.t("failed")
      : !root.connected ? strings.t("searching")
      : root.activeProfile ? strings.t("tooltip").arg(root.status.keyboard).arg(root.activeProfile.name) : root.status.keyboard
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.nextProfile()
      else if (root.popupOpen) root.close()
      else root.open()
    }
  }

  function nextProfile() {
    if (!connected || status.profiles.length < 2) return
    var at = status.profiles.findIndex(function(p) { return p.active })
    send("--profile", status.profiles[(at + 1) % status.profiles.length].number)
  }

  // ---- popup ----

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Chip: Rectangle {
    id: chip
    property string label: ""
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: chosen()
    opacity: enabled ? 1 : 0.5
    scale: chipMouse.pressed ? 0.97 : 1
    Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    property bool on: false
    signal chosen()
    implicitWidth: chipLabel.implicitWidth + Style.space(16)
    implicitHeight: Style.space(26)
    radius: Style.cornerRadius
    color: on ? Commons.Color.popups.text : Qt.alpha(Commons.Color.popups.text, chipMouse.containsMouse ? 0.16 : 0.07)
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
    Label {
      id: chipLabel
      anchors.centerIn: parent
      width: Math.min(implicitWidth, chip.width - Style.space(8))
      text: chip.label
      font.pixelSize: Style.font.bodySmall
      color: chip.on ? Commons.Color.popups.background : Commons.Color.popups.text
    }
    MouseArea {
      id: chipMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: chip.chosen()
    }
  }

  component Swatch: Item {
    id: swatch
    property color tint: "white"
    property bool on: false
    property bool rainbow: false
    property string name: ""
    signal chosen()
    Accessible.role: Accessible.RadioButton
    Accessible.name: name
    Accessible.checked: on
    Accessible.onPressAction: chosen()
    width: Style.space(20)
    height: width
    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "transparent"
      border.width: Math.max(1, Style.space(2))
      border.color: swatch.on ? Commons.Color.popups.text : "transparent"
    }
    Rectangle {
      id: dot
      anchors.centerIn: parent
      width: parent.width - Style.space(swatch.on ? 8 : swatchMouse.containsMouse ? 3 : 5)
      height: width
      radius: width / 2
      color: swatch.tint
      border.width: 1
      border.color: Qt.alpha(Commons.Color.popups.text, 0.25)
      Behavior on width { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      gradient: swatch.rainbow ? spectrum : null
    }
    Gradient {
      id: spectrum
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "#ff4040" }
      GradientStop { position: 0.35; color: "#ffd000" }
      GradientStop { position: 0.6; color: "#20e070" }
      GradientStop { position: 1.0; color: "#5060ff" }
    }
    MouseArea {
      id: swatchMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: swatch.chosen()
    }
    PanelToolTip { visible: swatchMouse.containsMouse; text: swatch.name }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(14)

      Item {
        width: parent.width
        height: Math.max(title.implicitHeight, openChip.implicitHeight)
        Label {
          id: title
          anchors.left: parent.left
          anchors.right: openChip.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: root.connected ? root.status.keyboard : "Eclipse"
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Chip {
          id: openChip
          visible: root.installed
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          enabled: !root.starting
          label: strings.t(root.status === null ? "start" : "open")
          onChosen: {
            root.start(root.status === null ? ["--background"] : [])
            if (root.status !== null) root.close()
            else root.starting = true
          }
        }
      }

      Label {
        visible: !root.writable
        width: parent.width
        elide: Text.ElideNone
        wrapMode: Text.WordWrap
        color: Qt.alpha(Commons.Color.popups.text, 0.7)
        text: root.status === null ? strings.t(root.starting ? "starting" : root.installed ? "notRunning" : "notInstalled")
          : root.connected ? strings.t("readOnly")
          : root.status.link === "not-allowed" ? strings.t("notAllowed")
          : root.status.link === "failed" ? strings.t("failed") : strings.t("searching")
      }

      Column {
        visible: root.writable && root.status.profiles.length > 1
        width: parent.width
        spacing: Style.space(6)
        PanelSectionHeader { text: strings.t("profile"); foreground: Commons.Color.popups.text }
        Row {
          id: profileRow
          width: parent.width
          spacing: Style.space(6)
          Repeater {
            model: root.writable ? root.status.profiles : []
            delegate: Chip {
              width: (profileRow.width - profileRow.spacing * (root.status.profiles.length - 1)) / root.status.profiles.length
              implicitHeight: Style.space(30)
              label: modelData.name
              on: modelData.active
              onChosen: if (!modelData.active) root.send("--profile", modelData.number)
            }
          }
        }
      }

      Column {
        visible: root.writable && root.lighting !== null
        width: parent.width
        spacing: Style.space(2)
        Item {
          width: parent.width
          height: brightnessHeader.implicitHeight
          PanelSectionHeader { id: brightnessHeader; text: strings.t("brightness"); foreground: Commons.Color.popups.text }
          Label {
            anchors.right: parent.right
            anchors.baseline: brightnessHeader.baseline
            font.pixelSize: Style.font.caption
            color: Qt.alpha(Commons.Color.popups.text, 0.7)
            text: Math.round(slider.liveValue) === 0 ? strings.t("off") : Commons.I18n.formatNumber(Math.round(slider.liveValue))
          }
        }
        PanelSlider {
          id: slider
          width: parent.width
          bar: root.bar
          fillColor: Commons.Color.popups.text
          knobColor: Commons.Color.popups.text
          minimum: 0
          maximum: 4
          step: 1
          integer: true
          tickCount: 5
          value: root.pendingBrightness >= 0 ? root.pendingBrightness : root.lighting ? root.lighting.brightness : 0
          onReleased: function(v) {
            if (Math.round(v) !== root.lighting.brightness) root.pendingBrightness = Math.round(v)
            root.send("--brightness", Math.round(v))
          }
        }
      }

      Column {
        visible: root.writable && root.lighting !== null
        width: parent.width
        spacing: Style.space(6)
        PanelSectionHeader { text: strings.t("effect"); foreground: Commons.Color.popups.text }
        Flow {
          width: parent.width
          spacing: Style.space(5)
          Repeater {
            model: root.writable ? root.status.effects : []
            delegate: Chip {
              label: modelData.name
              on: root.lighting !== null && root.lighting.effect === modelData.id
              onChosen: if (!on) root.send("--effect", modelData.id)
            }
          }
        }
      }

      Column {
        visible: root.writable && root.lighting !== null
        width: parent.width
        spacing: Style.space(8)
        PanelSectionHeader { text: strings.t("color"); foreground: Commons.Color.popups.text }
        Label {
          visible: root.lighting !== null && !root.lighting.takesColor
          width: parent.width
          elide: Text.ElideNone
          wrapMode: Text.WordWrap
          color: Qt.alpha(Commons.Color.popups.text, 0.7)
          font.pixelSize: Style.font.bodySmall
          text: !root.lighting ? "" : root.lighting.effect === "per-key" ? strings.t("perKey")
            : strings.t("ownColors").arg(root.effectName(root.lighting.effect))
        }
        Row {
          id: colorRow
          visible: root.lighting !== null && root.lighting.takesColor
          readonly property string current: root.lighting && !root.lighting.rainbow ? root.lighting.color : ""
          spacing: (width - Style.space(20) * 10) / 9
          width: parent.width
          Repeater {
            model: root.swatches
            delegate: Swatch {
              name: strings.t(modelData.name)
              tint: modelData.hex
              on: colorRow.current === modelData.hex && colorRow.current !== root.themeColor
              onChosen: root.send("--color", modelData.hex)
            }
          }
          Swatch {
            rainbow: true
            name: strings.t("rainbow")
            on: root.lighting !== null && root.lighting.rainbow
            onChosen: root.send("--color", "rainbow")
          }
        }
        Row {
          visible: colorRow.visible
          spacing: Style.space(8)
          Swatch {
            id: themeSwatch
            name: strings.t("theme")
            tint: Commons.Color.accent
            on: colorRow.current === root.themeColor
            onChosen: root.send("--color", root.themeColor)
          }
          Label {
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: Style.font.bodySmall
            text: strings.t("theme")
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: themeSwatch.chosen()
            }
          }
        }
      }
    }
  }
}
