import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar icon and panel for Desk Setup.
//
// A desk is the set of apps a kind of work needs, each with the workspace it
// belongs on: a "Web Dev" desk might put a browser on 1, terminals on 2, and
// VS Code on 3. Picking one runs bin/desk-setup, which opens what isn't already
// open and moves each new window to its workspace. "Save this desk" captures
// the windows open now, so desks are made by arranging things once, not by
// writing config. Desks live in ~/.config/omarchy/desk-setup.json.
//
// After a reboot (the first time the shell starts in a login session) the
// panel opens by itself to ask what today's work is; askAtLogin turns that off.
Panel {
  id: root
  moduleName: "herremig.desk-setup"
  ipcTarget: "herremig.desk-setup"
  manageIpc: false

  readonly property string cli: Qt.resolvedUrl("bin/desk-setup").toString().replace(/^file:\/\//, "")
  readonly property bool askAtLogin: setting("askAtLogin", true) !== false
  // The name of the desks' entry in the Super + Space menu. The script keeps
  // a copy in the desks file, so it names the entry the same way when it
  // runs outside the shell.
  readonly property string menuLabel: String(setting("menuLabel", "Set Up My Desk")).replace(/[\x00-\x1f]/g, "").trim().slice(0, 60)
  onMenuLabelChanged: labelProc.apply()
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
  readonly property string askedMarker: runtimeDir + "/herremig.desk-setup.asked"

  // The bar icon: md-monitor_dashboard, a screen with its windows laid out.
  property string barGlyph: "󰨇"
  property string today: ""
  property var desks: []
  property string configPath: ""
  property bool loaded: false
  property bool failed: false
  property bool busy: false
  property string launching: ""
  property string message: ""
  property bool messageIsError: false
  property int selected: 0
  property string pendingDelete: ""
  property Item nameField: null

  readonly property color fg: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color muted: Qt.darker(fg, 1.4)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property real radius: Style.cornerRadius > 0 ? Style.space(8) : 0

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function clip(value, max) { return String(value === undefined || value === null ? "" : value).slice(0, max) }

  // ---------------------------------------------------------------- data

  function refresh() {
    if (listProc.running || labelProc.running) return
    listProc.running = true
  }

  // The file is the user's own, but it is hand-editable, so bound it.
  function parse(text) {
    var data
    try {
      data = JSON.parse(String(text).slice(0, 1048576))
    } catch (err) {
      root.failed = true
      return
    }
    var iconOk = function(v) { return /^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$/.test(v) || /^\/[^\x00-\x1f]{1,300}\.(png|svg)$/.test(v) }
    var list = Array.isArray(data.desks) ? data.desks.slice(0, 100) : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var d = list[i] || {}
      var name = root.clip(d.name, 60).trim()
      if (name === "") continue
      var apps = Array.isArray(d.apps) ? d.apps.slice(0, 40) : []
      // Group the apps by workspace: one group per workspace on the card.
      var byWs = {}
      var order = []
      var count = 0
      for (var j = 0; j < apps.length; j++) {
        var a = apps[j] || {}
        var ws = Number(a.workspace)
        if (!(ws >= 1 && ws <= 99)) continue
        if (!byWs[ws]) { byWs[ws] = []; order.push(ws) }
        var icon = root.clip(a.icon, 300)
        byWs[ws].push({
          label: root.clip(a.label, 80),
          short: root.clip(a.short || a.label, 40),
          icon: iconOk(icon) ? icon : ""
        })
        count++
      }
      order.sort(function(x, y) { return x - y })
      var open = Math.max(0, Math.min(count, Number(d.open) || 0))
      out.push({
        name: name,
        count: count,
        open: open,
        spaces: order.length,
        workspaces: order.map(function(w) { return { id: w, apps: byWs[w] } })
      })
    }
    root.configPath = root.clip(data.config, 400)
    root.desks = out
    root.selected = Math.max(0, Math.min(root.selected, out.length - 1))
    root.failed = false
    root.loaded = true
  }

  // ---------------------------------------------------------------- actions

  function run(args, label) {
    if (root.busy) return
    root.busy = true
    root.message = label || ""
    root.messageIsError = false
    actionProc.command = [root.cli].concat(args)
    actionProc.running = true
  }

  // Opening a desk takes a while (apps start one by one); the panel gets
  // out of the way and the script sends a notification when it is done.
  function launch(desk) {
    if (!desk || launchProc.running) return
    root.pendingDelete = ""
    root.launching = desk.name
    launchProc.command = [root.cli, "launch", desk.name]
    launchProc.running = true
    root.close()
  }

  function capture() {
    var name = root.nameField ? root.nameField.text.trim() : ""
    if (name === "") {
      if (root.nameField) root.nameField.forceActiveFocus()
      return
    }
    root.run(["capture", name.slice(0, 60)], strings.t("status.saving"))
    if (root.nameField) {
      root.nameField.text = ""
      root.nameField.focus = false
    }
  }

  function requestDelete(desk) {
    if (!desk) return
    if (root.pendingDelete === desk.name) {
      root.pendingDelete = ""
      root.run(["delete", desk.name], "")
    } else {
      root.pendingDelete = desk.name
    }
  }

  function editFile() {
    root.close()
    if (root.configPath !== "") Quickshell.execDetached(["omarchy-launch-editor", root.configPath])
  }

  function moveSelection(dy) {
    if (root.desks.length === 0) return
    root.pendingDelete = ""
    root.selected = (root.selected + dy + root.desks.length) % root.desks.length
  }

  ShellIpc {
    target: "herremig.desk-setup"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function launch(name: string): void {
      for (var i = 0; i < root.desks.length; i++)
        if (root.desks[i].name.toLowerCase() === String(name).toLowerCase()) root.launch(root.desks[i])
    }
  }

  onOpenedChanged: {
    if (opened) {
      root.today = Qt.locale(Commons.I18n.formatLocale).toString(new Date(), "dddd d MMMM")
      root.refresh()
    } else {
      root.pendingDelete = ""
      if (!root.busy) root.message = ""
    }
  }

  Process {
    id: listProc
    command: [root.cli, "list", "--json"]
    stdout: StdioCollector { id: listStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) root.parse(listStdout.text)
      else root.failed = true
      askCheck.maybeAsk()
    }
  }

  Process {
    id: actionProc
    stderr: StdioCollector { id: actionStderr; waitForEnd: true }
    stdout: StdioCollector { id: actionStdout; waitForEnd: true }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode === 0) {
        root.message = root.clip(String(actionStdout.text || "").trim().split("\n").pop(), 200)
        root.messageIsError = false
      } else {
        var msg = String(actionStderr.text || "").trim().split("\n").pop()
        root.message = root.clip(msg.replace(/^desk-setup: /, ""), 300) || strings.t("status.failed")
        root.messageIsError = true
      }
      root.refresh()
    }
  }

  Process {
    id: labelProc
    property bool pending: false
    function apply() {
      if (running) { pending = true; return }
      command = [root.cli, "menu-label", root.menuLabel]
      running = true
    }
    // The list also rewrites the menu, so it runs after the name is stored,
    // never alongside it.
    onExited: function(exitCode) {
      // Restarting a Process from its own onExited is ignored: defer it.
      if (pending) { pending = false; Qt.callLater(labelProc.apply) }
      else root.refresh()
    }
  }

  Process {
    id: launchProc
    onExited: function(exitCode) {
      root.launching = ""
      root.refresh()
    }
  }

  // After a reboot the runtime dir is empty: ask once per login session.
  Process {
    id: askCheck
    property bool done: false
    command: ["sh", "-c", "test -e \"$1\" && exit 0; : > \"$1\"; exit 1", "sh", root.askedMarker]
    function maybeAsk() {
      if (done || !root.askAtLogin) return
      done = true
      running = true
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && root.desks.length > 0) askTimer.start()
    }
  }

  // Give the desktop a moment to settle before the panel opens.
  Timer { id: askTimer; interval: 1500; onTriggered: root.open() }

  Component.onCompleted: labelProc.apply()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight


  // ---------------------------------------------------------------- bar icon

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barGlyph
    slotSize: Style.bar.statusSlot
    active: root.launching !== ""
    dimmed: root.launching === "" && !root.opened
    tooltipText: root.opened ? ""
      : root.launching !== "" ? strings.t("status.launching").arg(root.launching)
      : strings.tn("status.desks", root.desks.length).arg(Commons.I18n.formatNumber(root.desks.length))
    onPressed: function(mouseButton) { root.toggle() }
  }

  // ---------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(560))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      blocked: root.nameField !== null && root.nameField.activeFocus
      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveSelection(dy) }
      onActivateRequested: root.launch(root.desks[root.selected])
      onCloseRequested: {
        if (root.pendingDelete !== "") root.pendingDelete = ""
        else root.close()
      }
      onDeleteRequested: root.requestDelete(root.desks[root.selected])
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "s" || t === "S") { if (root.nameField) root.nameField.forceActiveFocus() }
        else if (t === "e" || t === "E") root.editFile()
        else if (t >= "1" && t <= "9") {
          var i = Number(t) - 1
          if (i < root.desks.length) root.launch(root.desks[i])
        }
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        // ---- Header: what this is, today's date, and the file behind it
        PanelHero {
          width: parent.width
          title: strings.t("panel.title")
          meta: root.today
          foreground: root.fg
          fontFamily: root.fontFamily
          iconComponent: Component {
            Rectangle {
              implicitWidth: Style.heroIconSlot
              implicitHeight: Style.heroIconSlot
              radius: Style.cornerRadius > 0 ? Style.space(10) : 0
              color: root.tint(root.accent, 0.14)
              border.width: 1
              border.color: root.tint(root.accent, 0.35)
              PlainText {
                anchors.centerIn: parent
                text: root.barGlyph
                color: root.accent
                font.pixelSize: Style.font.iconLarge
              }
            }
          }
          trailingControl: Component {
            PanelActionButton {
              iconText: "󰏫" // md-pencil
              tooltipText: strings.t("footer.edit")
              foreground: root.fg
              fontFamily: root.fontFamily
              onClicked: root.editFile()
            }
          }
        }

        PlainText {
          width: parent.width
          text: strings.t("panel.subtitle")
          color: root.muted
          wrapMode: Text.Wrap
        }

        // ---- Desks
        Column {
          width: parent.width
          spacing: Style.space(6)
          visible: root.desks.length > 0

          Repeater {
            model: root.desks
            delegate: DeskRow {
              required property var modelData
              required property int index
              width: parent.width
              desk: modelData
              number: index + 1
              current: index === root.selected
            }
          }
        }

        // ---- No desks yet
        Rectangle {
          width: parent.width
          visible: root.loaded && root.desks.length === 0 && !root.failed
          implicitHeight: emptyColumn.implicitHeight + Style.space(28)
          radius: root.radius
          color: "transparent"
          border.width: 1
          border.color: root.tint(root.fg, 0.14)

          Column {
            id: emptyColumn
            anchors.centerIn: parent
            width: parent.width - Style.space(40)
            spacing: Style.space(6)
            PlainText {
              anchors.horizontalCenter: parent.horizontalCenter
              text: root.barGlyph
              color: root.muted
              font.pixelSize: Style.font.display
            }
            PlainText {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: strings.t("panel.emptyTitle")
              font.pixelSize: Style.font.title
              font.bold: true
            }
            PlainText {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              text: strings.t("panel.empty")
              color: root.muted
              wrapMode: Text.Wrap
            }
          }
        }

        PlainText {
          width: parent.width
          visible: root.failed
          text: strings.t("status.failed")
          color: Commons.Color.urgent
          wrapMode: Text.Wrap
        }

        PanelSeparator { width: parent.width; foreground: root.fg }

        // ---- Save the windows open now as a desk
        Column {
          width: parent.width
          spacing: Style.space(8)

          Column {
            width: parent.width
            spacing: Style.space(2)
            PlainText {
              text: strings.t("save.header")
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            PlainText {
              width: parent.width
              text: strings.t("save.hint")
              color: root.muted
              font.pixelSize: Style.font.caption
              wrapMode: Text.Wrap
            }
          }

          Item {
            width: parent.width
            implicitHeight: Math.max(field.implicitHeight, saveButton.implicitHeight)

            TextField {
              id: field
              anchors.left: parent.left
              anchors.right: saveButton.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              placeholderText: strings.t("save.placeholder")
              maximumLength: 60
              foreground: root.fg
              accent: root.accent
              font.family: root.fontFamily
              Component.onCompleted: root.nameField = field
              Component.onDestruction: if (root.nameField === field) root.nameField = null
              onAccepted: root.capture()
              Keys.onEscapePressed: function(event) { field.text = ""; field.focus = false; keys.forceActiveFocus(); event.accepted = true }
            }

            Button {
              id: saveButton
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              enabled: !root.busy
              opacity: enabled ? 1 : 0.5
              text: strings.t("save.button")
              iconText: "󰆓" // md-content_save
              foreground: root.fg
              accent: root.accent
              fontFamily: root.fontFamily
              bordered: true
              active: field.text.trim() !== ""
              onClicked: root.capture()
            }
          }

          PlainText {
            width: parent.width
            visible: root.message !== ""
            text: root.message
            color: root.messageIsError ? Commons.Color.urgent : root.muted
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }

        PanelSeparator { width: parent.width; foreground: root.fg }

        // ---- Keys
        Flow {
          width: parent.width
          spacing: Style.space(14)

          KeyHint { keyText: "↵"; label: strings.t("keys.setUp") }
          KeyHint { keyText: "1–9"; label: strings.t("keys.jump") }
          KeyHint { keyText: "S"; label: strings.t("keys.save") }
          KeyHint { keyText: "Del"; label: strings.t("keys.remove") }
          KeyHint { keyText: "E"; label: strings.t("keys.edit") }
        }
      }
    }
  }

  // ---------------------------------------------------------------- components

  component PlainText: Text {
    textFormat: Text.PlainText
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  // A key drawn as a small keycap.
  component Keycap: Rectangle {
    id: cap
    property string keyText: ""
    property color tone: root.muted
    implicitWidth: Math.max(capText.implicitWidth + Style.space(10), Style.space(20))
    implicitHeight: capText.implicitHeight + Style.space(4)
    radius: Style.cornerRadius > 0 ? Style.space(4) : 0
    color: root.tint(tone, 0.10)
    border.width: 1
    border.color: root.tint(tone, 0.40)

    PlainText {
      id: capText
      anchors.centerIn: parent
      text: cap.keyText
      color: cap.tone
      font.pixelSize: Style.font.caption
      font.bold: true
    }
  }

  // A keycap with what the key does.
  component KeyHint: Row {
    property string keyText: ""
    property string label: ""
    spacing: Style.space(6)
    Keycap { keyText: parent.keyText; anchors.verticalCenter: parent.verticalCenter }
    PlainText {
      anchors.verticalCenter: parent.verticalCenter
      text: parent.label
      color: root.muted
      font.pixelSize: Style.font.caption
    }
  }

  // An app's icon from its desktop entry, or a plain window glyph without one.
  component AppIcon: Item {
    id: appIcon
    property string icon: ""
    readonly property string iconUrl: icon === "" ? ""
      : icon.charAt(0) === "/" ? Util.fileUrl(icon) : Quickshell.iconPath(icon, true)
    implicitWidth: Style.space(16)
    implicitHeight: Style.space(16)

    Image {
      id: image
      anchors.fill: parent
      source: appIcon.iconUrl
      sourceSize.width: Style.space(32)
      sourceSize.height: Style.space(32)
      fillMode: Image.PreserveAspectFit
      smooth: true
      asynchronous: true
      visible: status === Image.Ready
    }
    PlainText {
      anchors.centerIn: parent
      visible: !image.visible
      text: "󰖯" // md-window_maximize
      color: root.muted
      font.pixelSize: Style.font.bodySmall
    }
  }

  // One desk: a keycap with its number, its name and state, then a group per
  // workspace showing what opens there.
  component DeskRow: Rectangle {
    id: row
    property var desk: ({})
    property int number: 1
    property bool current: false
    readonly property bool deleting: root.pendingDelete === desk.name
    readonly property bool settingUp: root.launching === desk.name
    readonly property bool ready: desk.count > 0 && desk.open === desk.count
    readonly property color tone: deleting ? Commons.Color.urgent : root.accent

    implicitHeight: rowColumn.implicitHeight + Style.space(20)
    radius: root.radius
    color: current ? root.tint(tone, 0.10)
         : mouse.containsMouse ? root.tint(root.fg, 0.06) : root.tint(root.fg, 0.025)
    border.width: 1
    border.color: current ? root.tint(tone, 0.55) : root.tint(root.fg, 0.08)

    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    // The selected desk's edge.
    Rectangle {
      visible: row.current
      anchors.left: parent.left
      anchors.leftMargin: Style.space(3)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(3)
      height: parent.height - Style.space(16)
      radius: width / 2
      color: row.tone
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(event) {
        root.selected = row.number - 1
        if (event.button === Qt.RightButton) root.requestDelete(row.desk)
        else root.launch(row.desk)
      }
    }

    Column {
      id: rowColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(14)
      anchors.rightMargin: Style.space(12)
      spacing: Style.space(8)

      // Number, name, state
      Item {
        width: parent.width
        implicitHeight: Math.max(numberCap.implicitHeight, nameText.implicitHeight, statePill.implicitHeight)

        Keycap {
          id: numberCap
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          keyText: row.number <= 9 ? String(row.number) : "·"
          tone: row.current ? row.tone : root.muted
        }
        PlainText {
          id: nameText
          anchors.left: numberCap.right
          anchors.leftMargin: Style.space(10)
          anchors.right: statePill.left
          anchors.rightMargin: Style.space(10)
          anchors.verticalCenter: parent.verticalCenter
          text: row.desk.name
          font.pixelSize: Style.font.title
          font.bold: true
        }
        Rectangle {
          id: statePill
          readonly property bool lit: row.deleting || row.settingUp || row.ready
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: stateRow.implicitWidth + Style.space(14)
          implicitHeight: stateRow.implicitHeight + Style.space(6)
          radius: height / 2
          color: lit ? root.tint(row.tone, 0.14) : "transparent"
          border.width: lit ? 1 : 0
          border.color: root.tint(row.tone, 0.45)

          Row {
            id: stateRow
            anchors.centerIn: parent
            spacing: Style.space(5)
            Rectangle {
              visible: row.ready && !row.deleting && !row.settingUp
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(6)
              height: width
              radius: width / 2
              color: row.tone
            }
            PlainText {
              text: row.deleting ? strings.t("row.confirmDelete")
                  : row.settingUp ? strings.t("row.opening")
                  : row.ready ? strings.t("row.ready")
                  : row.desk.open > 0 ? strings.t("row.partlyOpen").arg(Commons.I18n.formatNumber(row.desk.open)).arg(Commons.I18n.formatNumber(row.desk.count))
                  : strings.tn("row.apps", row.desk.count).arg(Commons.I18n.formatNumber(row.desk.count))
              color: statePill.lit ? row.tone : root.muted
              font.pixelSize: Style.font.caption
              font.bold: statePill.lit
              elide: Text.ElideNone
            }
          }
        }
      }

      // One group per workspace
      Flow {
        width: parent.width
        leftPadding: numberCap.width + Style.space(10)
        spacing: Style.space(6)

        Repeater {
          model: row.desk.workspaces
          delegate: Rectangle {
            id: group
            required property var modelData
            height: groupRow.implicitHeight + Style.space(8)
            width: Math.min(groupRow.implicitWidth + Style.space(10), rowColumn.width - numberCap.width - Style.space(10))
            radius: Style.cornerRadius > 0 ? Style.space(6) : 0
            color: root.tint(root.fg, 0.05)
            border.width: 1
            border.color: root.tint(root.fg, 0.10)
            clip: true

            Row {
              id: groupRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              // The workspace number
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(wsText.implicitWidth + Style.space(8), Style.space(18))
                height: Style.space(18)
                radius: Style.cornerRadius > 0 ? Style.space(4) : 0
                color: root.tint(root.accent, row.current ? 0.22 : 0.12)
                PlainText {
                  id: wsText
                  anchors.centerIn: parent
                  text: String(group.modelData.id)
                  color: root.accent
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              Repeater {
                model: group.modelData.apps
                delegate: Row {
                  required property var modelData
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(5)
                  AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: modelData.icon
                  }
                  PlainText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, Style.space(150))
                    text: modelData.short
                    color: row.current ? root.fg : Qt.lighter(root.muted, 1.15)
                    font.pixelSize: Style.font.bodySmall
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
