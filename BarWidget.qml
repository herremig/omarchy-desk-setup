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
    var list = Array.isArray(data.desks) ? data.desks.slice(0, 100) : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var p = list[i] || {}
      var name = root.clip(p.name, 60).trim()
      if (name === "") continue
      var apps = Array.isArray(p.apps) ? p.apps.slice(0, 40) : []
      // Group the apps by workspace for the row's summary.
      var byWs = {}
      var order = []
      for (var j = 0; j < apps.length; j++) {
        var ws = Number(apps[j].workspace)
        if (!(ws >= 1 && ws <= 99)) continue
        if (!byWs[ws]) { byWs[ws] = []; order.push(ws) }
        byWs[ws].push(root.clip(apps[j].label, 80))
      }
      order.sort(function(a, b) { return a - b })
      out.push({
        name: name,
        count: apps.length,
        workspaces: order.map(function(w) { return { id: w, labels: byWs[w] } })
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
    onExited: function(exitCode) { root.launching = "" }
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
    text: "󱈹" // md-desk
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
    contentWidth: panel.fittedContentWidth(Style.space(520))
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
        spacing: Style.space(10)

        // ---- Header
        Column {
          width: parent.width
          spacing: Style.space(2)
          PlainText {
            width: parent.width
            text: strings.t("panel.title")
            font.pixelSize: Style.font.heading
            font.bold: true
          }
          PlainText {
            width: parent.width
            text: strings.t("panel.subtitle")
            color: root.muted
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }
        }

        // ---- Desks
        Column {
          width: parent.width
          spacing: Style.space(4)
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

        PlainText {
          width: parent.width
          visible: root.loaded && root.desks.length === 0 && !root.failed
          text: strings.t("panel.empty")
          color: root.muted
          wrapMode: Text.Wrap
          topPadding: Style.space(6)
          bottomPadding: Style.space(6)
        }

        PlainText {
          width: parent.width
          visible: root.failed
          text: strings.t("status.failed")
          color: Commons.Color.urgent
          wrapMode: Text.Wrap
        }

        PanelSeparator { width: parent.width; foreground: root.fg }

        // ---- Save the current layout
        PanelSectionHeader {
          text: strings.t("save.header")
          foreground: root.fg
          fontFamily: root.fontFamily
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

        // ---- Footer
        Item {
          width: parent.width
          implicitHeight: Math.max(hint.implicitHeight, editButton.implicitHeight)

          PlainText {
            id: hint
            anchors.left: parent.left
            anchors.right: editButton.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("footer.keys")
            color: root.muted
            font.pixelSize: Style.font.caption
            wrapMode: Text.Wrap
          }

          Button {
            id: editButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: strings.t("footer.edit")
            iconText: "󰏫" // md-pencil
            foreground: root.fg
            accent: root.accent
            fontFamily: root.fontFamily
            onClicked: root.editFile()
          }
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

  // One desk: its name, then a chip per workspace listing what opens there.
  component DeskRow: Rectangle {
    id: row
    property var desk: ({})
    property int number: 1
    property bool current: false
    readonly property bool deleting: root.pendingDelete === desk.name

    implicitHeight: rowColumn.implicitHeight + Style.space(14)
    radius: root.radius
    color: current ? root.tint(deleting ? Commons.Color.urgent : root.accent, 0.14)
         : mouse.containsMouse ? root.tint(root.fg, 0.06) : "transparent"
    border.width: current ? 1 : 0
    border.color: root.tint(deleting ? Commons.Color.urgent : root.accent, 0.5)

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
      anchors.leftMargin: Style.space(10)
      anchors.rightMargin: Style.space(10)
      spacing: Style.space(5)

      Item {
        width: parent.width
        implicitHeight: nameText.implicitHeight

        PlainText {
          id: numberText
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          text: row.number <= 9 ? String(row.number) : ""
          width: Style.space(16)
          color: row.current ? root.accent : root.muted
          font.pixelSize: Style.font.caption
        }
        PlainText {
          id: nameText
          anchors.left: numberText.right
          anchors.right: countText.left
          anchors.rightMargin: Style.space(8)
          text: row.desk.name
          font.pixelSize: Style.font.title
          font.bold: true
        }
        PlainText {
          id: countText
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: row.deleting ? strings.t("row.confirmDelete")
              : root.launching === row.desk.name ? strings.t("row.opening")
              : strings.tn("row.apps", row.desk.count).arg(Commons.I18n.formatNumber(row.desk.count))
          color: row.deleting ? Commons.Color.urgent : root.muted
          font.pixelSize: Style.font.caption
          elide: Text.ElideNone
        }
      }

      Flow {
        width: parent.width
        leftPadding: Style.space(16)
        spacing: Style.space(4)

        Repeater {
          model: row.desk.workspaces
          delegate: Rectangle {
            id: chip
            required property var modelData
            height: chipRow.implicitHeight + Style.space(4)
            width: Math.min(chipRow.implicitWidth + Style.space(12), rowColumn.width - Style.space(16))
            radius: Style.cornerRadius > 0 ? Style.space(4) : 0
            color: root.tint(root.fg, 0.06)
            border.width: 1
            border.color: root.tint(root.fg, 0.14)

            Row {
              id: chipRow
              anchors.centerIn: parent
              spacing: Style.space(5)
              PlainText {
                text: String(chip.modelData.id)
                color: root.accent
                font.pixelSize: Style.font.caption
                font.bold: true
              }
              PlainText {
                width: Math.min(implicitWidth, rowColumn.width - Style.space(60))
                text: chip.modelData.labels.join(", ")
                color: root.muted
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }
    }
  }
}
