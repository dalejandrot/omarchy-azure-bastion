import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// Azure Bastion: bar icon + panel with the user's connections.
// All the az work happens in bin/azbastion; the panel only renders its JSON.
Panel {
  id: root
  moduleName: "io.github.dalejandrot.azure-bastion"
  ipcTarget: "io.github.dalejandrot.azure-bastion"

  readonly property string script: Qt.resolvedUrl("bin/azbastion").toString().replace("file://", "")
  readonly property int refreshMs: Math.max(1000, setting("refreshMs", 3000))
  readonly property int authCheckMin: Math.max(0, setting("authCheckMinutes", 10))
  readonly property bool showCount: setting("showCount", true)
  readonly property bool askPorts: setting("askPorts", true)
  readonly property int localPortBase: setting("localPortBase", 50000)

  Translations {
    id: tr
    directory: Qt.resolvedUrl("i18n")
  }

  property var snap: Model.emptySnapshot()
  readonly property var auth: snap.auth
  readonly property var connections: snap.connections
  readonly property int activeCount: Model.activeCount(snap)
  readonly property bool sessionBad: Model.sessionBad(auth)
  readonly property string barState: Model.barState(snap)
  // Active color (theme color2/color4/accent, per settings); problems always use the theme's urgent color.
  readonly property color okColor: Model.activeColor(snap, setting("activeColor", "Green")) || Commons.Color.accent
  readonly property color errorColor: Commons.Color.urgent
  property bool checkingAuth: false

  // Port editor (tunnel/RDP): open row and chosen values.
  property int editingIndex: -1
  property int editRemote: 0
  property int editLocal: 0
  readonly property string editError: editingIndex >= 0 ? Model.portError(editRemote, editLocal) : ""

  property int selectedIndex: 0
  property bool cursorActive: false

  function refresh() { if (!statusProc.running) statusProc.running = true }

  function checkAuth() {
    if (authProc.running) return
    checkingAuth = true
    authProc.running = true
  }

  function run(args) {
    Util.execArgv([root.script].concat(args))
    followUp.restart()
  }

  function activate(c, idx) {
    if (!c) return
    if (c.problems && c.problems.length > 0) { run(["edit"]); return }
    if (c.active) { run(["disconnect", c.name]); return }
    if (askPorts && Model.needsPortPrompt(c)) {
      if (editingIndex === idx) { connectEditing(false); return }
      openEditor(c, idx)
      return
    }
    run(["connect", c.name])
  }

  function openEditor(c, idx) {
    editRemote = Model.defaultRemotePort(c)
    editLocal = Model.defaultLocalPort(c, localPortBase)
    editingIndex = idx
    selectedIndex = idx
  }

  function cancelEditor() { editingIndex = -1 }

  function connectEditing(save) {
    var c = connections[editingIndex]
    if (!c || editError !== "") return
    var args = ["connect", c.name, "--resource-port", String(editRemote), "--port", String(editLocal)]
    if (save) args.push("--save")
    editingIndex = -1
    run(args)
  }

  function moveCursor(delta) {
    if (connections.length === 0) return
    selectedIndex = Math.max(0, Math.min(connections.length - 1, selectedIndex + delta))
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: { refresh(); checkAuth() }

  onEditingIndexChanged: if (editingIndex >= 0) cursorActive = true

  onOpenedChanged: {
    if (!opened) { editingIndex = -1; return }
    refresh()
    cursorActive = false
    // Re-check on open when the last check is old or the cached token expired.
    if (Model.authNeedsCheck(auth)) checkAuth()
  }

  onConnectionsChanged: if (selectedIndex > connections.length - 1) selectedIndex = Math.max(0, connections.length - 1)

  // Local state (tunnels, cached session): fast while the panel is open, slow for the bar.
  Timer {
    interval: root.opened ? root.refreshMs : 30000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  // Periodic az login token check (az account get-access-token).
  Timer {
    interval: Math.max(1, root.authCheckMin) * 60000
    running: root.authCheckMin > 0
    repeat: true
    onTriggered: root.checkAuth()
  }

  // After an action, refresh a few times while the tunnel comes up.
  Timer {
    id: followUp
    property int ticks: 0
    interval: 1500
    repeat: true
    onRunningChanged: if (running) ticks = 0
    onTriggered: {
      root.refresh()
      if (++ticks >= 8) stop()
    }
  }

  Process {
    id: statusProc
    command: [root.script, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.snap = Model.parseStatus(String(text || ""))
    }
  }

  Process {
    id: authProc
    command: [root.script, "auth-check"]
    stdout: StdioCollector { waitForEnd: true }
    stderr: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) { root.checkingAuth = false; root.refresh() }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    labelText: root.barState === "error" ? "!" : (root.showCount && root.activeCount > 0 ? String(root.activeCount) : "")
    active: root.barState !== "idle"
    useActiveColor: true
    activeColor: root.barState === "error" ? root.errorColor : root.okColor
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(600))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) { root.cancelEditor(); root.moveCursor(dy) }
      }
      onActivateRequested: {
        if (root.editingIndex >= 0) root.connectEditing(false)
        else if (root.cursorActive) root.activate(root.connections[root.selectedIndex], root.selectedIndex)
      }
      onCloseRequested: root.editingIndex >= 0 ? root.cancelEditor() : root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r") { root.refresh(); root.checkAuth() }
        else if (t === "l") root.run(["login"])
        else if (t === "e") root.run(["edit"])
        else if (t === "i") root.run(["discover"])
        else if (t === "x") root.run(["disconnect-all"])
        else if (t === "o" && root.cursorActive) {
          var c = root.connections[root.selectedIndex]
          if (c) root.run(["logs", c.name])
        }
      }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(12)

          // ---------- Header ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

            Text {
              id: heroIcon
              text: ""
              color: root.barState === "error" ? root.errorColor : (root.barState === "active" ? root.okColor : root.bar.foreground)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                text: tr.t("panel.title")
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                width: parent.width
                elide: Text.ElideRight
              }
              Text {
                text: Model.subtitle(root.snap, tr)
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.2
                width: parent.width
                elide: Text.ElideRight
              }
            }
          }

          // ---------- az login session ----------
          CursorSurface {
            width: panelColumn.width
            implicitHeight: authRow.implicitHeight + Style.spacing.xl
            foreground: root.bar.foreground
            bordered: true

            Item {
              id: authRow
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              implicitHeight: authText.implicitHeight

              Column {
                id: authText
                anchors.left: parent.left
                anchors.right: authButtons.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(2)

                Text {
                  text: (root.sessionBad ? "  " : "  ") + Model.authTitle(root.auth, root.checkingAuth, tr)
                  color: root.sessionBad ? root.errorColor : (root.auth.state === "valid" ? root.okColor : root.bar.foreground)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                  width: parent.width
                  elide: Text.ElideRight
                }
                Text {
                  text: Model.authDetail(root.auth, tr)
                  visible: text !== ""
                  color: Qt.darker(root.bar.foreground, 1.5)
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.caption
                  width: parent.width
                  wrapMode: Text.WordWrap
                  maximumLineCount: 3
                  elide: Text.ElideRight
                }
              }

              Row {
                id: authButtons
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                PanelActionButton {
                  iconText: ""
                  tooltipText: tr.t("btn.check")
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  enabled: !root.checkingAuth
                  onClicked: root.checkAuth()
                }
                PanelActionButton {
                  iconText: ""
                  tooltipText: tr.t("btn.login")
                  foreground: root.sessionBad ? root.errorColor : root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  bordered: root.sessionBad
                  onClicked: root.run(["login"])
                }
              }
            }
          }

          // ---------- Environment problems ----------
          Text {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            text: Model.environmentWarning(root.snap, tr)
            color: root.errorColor
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
          }

          PanelSeparator { foreground: root.bar.foreground }

          PanelSectionHeader {
            text: tr.t("section.connections")
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Text {
            visible: root.connections.length === 0
            width: parent.width
            wrapMode: Text.WordWrap
            text: Model.fmt(tr.t("empty"), root.snap.configPath)
            color: Qt.darker(root.bar.foreground, 1.4)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
          }

          Repeater {
            model: root.connections

            delegate: CursorSurface {
              id: row
              required property var modelData
              required property int index
              readonly property var conn: modelData
              readonly property bool editing: root.editingIndex === index
              readonly property bool failed: conn.error !== "" && !conn.active
              readonly property color stateColor: failed ? root.errorColor
                : (conn.active ? root.okColor : Qt.darker(root.bar.foreground, 1.3))

              width: panelColumn.width
              implicitHeight: rowCol.implicitHeight + Style.spacing.xl
              hasCursor: root.cursorActive && root.selectedIndex === index
              current: editing
              foreground: root.bar.foreground
              fill: Style.hoverFillFor(root.bar.foreground, Commons.Color.accent)

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: row.editing ? Qt.ArrowCursor : Qt.PointingHandCursor
                onEntered: { root.cursorActive = true; root.selectedIndex = row.index }
                onClicked: if (!row.editing) root.activate(row.conn, row.index)
              }

              Column {
                id: rowCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(10)

                Item {
                  width: parent.width
                  implicitHeight: textCol.implicitHeight

                  Text {
                    id: dot
                    text: Model.typeGlyph(row.conn.type)
                    color: row.stateColor
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.title
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(26)
                  }

                  Column {
                    id: textCol
                    anchors.left: dot.right
                    anchors.leftMargin: Style.space(6)
                    anchors.right: actionBtn.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(2)

                    Text {
                      text: row.conn.name
                      color: root.bar.foreground
                      font.family: root.bar.fontFamily
                      font.pixelSize: Style.font.body
                      font.bold: true
                      width: parent.width
                      elide: Text.ElideRight
                    }
                    Text {
                      text: Model.rowDetail(row.conn, tr)
                      color: (row.conn.problems.length > 0 || row.failed) ? root.errorColor
                        : (row.conn.active ? root.okColor : Qt.darker(root.bar.foreground, 1.5))
                      font.family: root.bar.fontFamily
                      font.pixelSize: Style.font.caption
                      width: parent.width
                      elide: Text.ElideRight
                    }
                  }

                  PanelActionButton {
                    id: actionBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !row.editing
                    iconText: Model.actionGlyph(row.conn)
                    tooltipText: Model.actionTooltip(row.conn, tr)
                    foreground: row.conn.active ? root.okColor : (row.failed ? root.errorColor : root.bar.foreground)
                    fontFamily: root.bar.fontFamily
                    hasCursor: row.hasCursor
                    onClicked: root.activate(row.conn, row.index)
                  }
                }

                // ---------- Port editor (tunnel / RDP) ----------
                Column {
                  visible: row.editing
                  width: parent.width
                  spacing: Style.space(8)

                  Row {
                    spacing: Style.space(12)

                    NumberField {
                      label: tr.t("ports.remote")
                      from: 1
                      to: 65535
                      value: root.editRemote
                      foreground: root.bar.foreground
                      fontFamily: root.bar.fontFamily
                      onModified: function(v) { root.editRemote = v }
                      Component.onCompleted: {
                        field.textFromValue = function(v) { return String(v) }
                        field.valueFromText = function(t) { return parseInt(t, 10) || 0 }
                      }
                    }

                    Text {
                      text: "→"
                      color: Qt.darker(root.bar.foreground, 1.4)
                      font.family: root.bar.fontFamily
                      font.pixelSize: Style.font.title
                      anchors.bottom: parent.bottom
                      anchors.bottomMargin: Style.space(6)
                    }

                    NumberField {
                      label: tr.t("ports.local")
                      from: 1024
                      to: 65535
                      value: root.editLocal
                      foreground: root.bar.foreground
                      fontFamily: root.bar.fontFamily
                      onModified: function(v) { root.editLocal = v }
                      Component.onCompleted: {
                        field.textFromValue = function(v) { return String(v) }
                        field.valueFromText = function(t) { return parseInt(t, 10) || 0 }
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: root.editError !== "" ? tr.t(root.editError)
                      : (row.conn.localPort ? tr.t("ports.fromConfig") : tr.t("ports.suggested"))
                    color: root.editError !== "" ? root.errorColor : Qt.darker(root.bar.foreground, 1.6)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Row {
                    spacing: Style.space(6)

                    PanelActionButton {
                      iconText: ""
                      tooltipText: tr.t("ports.connect")
                      foreground: root.okColor
                      fontFamily: root.bar.fontFamily
                      bordered: true
                      enabled: root.editError === ""
                      onClicked: root.connectEditing(false)
                    }
                    PanelActionButton {
                      iconText: ""
                      tooltipText: tr.t("ports.save")
                      foreground: root.bar.foreground
                      fontFamily: root.bar.fontFamily
                      enabled: root.editError === ""
                      onClicked: root.connectEditing(true)
                    }
                    PanelActionButton {
                      iconText: ""
                      tooltipText: tr.t("ports.cancel")
                      foreground: root.bar.foreground
                      fontFamily: root.bar.fontFamily
                      onClicked: root.cancelEditor()
                    }
                  }
                }
              }
            }
          }

          PanelSeparator { foreground: root.bar.foreground }

          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(6)

            PanelActionButton {
              iconText: ""
              tooltipText: tr.t("btn.import")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.run(["discover"])
            }
            PanelActionButton {
              iconText: ""
              tooltipText: tr.t("btn.edit")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.run(["edit"])
            }
            PanelActionButton {
              iconText: ""
              tooltipText: tr.t("btn.closeAll")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              enabled: root.activeCount > 0
              onClicked: root.run(["disconnect-all"])
            }
          }

          Text {
            width: parent.width
            text: tr.t("footer")
            color: Qt.darker(root.bar.foreground, 1.6)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          Item { width: parent.width; height: Style.space(4) }
        }
      }
    }
  }
}
