import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar icon of the work VPN. It follows the connection through
// `bin/work-vpn watch` (one JSON line per NetworkManager event, no polling)
// and opens a panel to set the gateway, connect, disconnect and choose what
// goes through the VPN.
Panel {
  id: root
  moduleName: "praxis-dev.work-vpn"
  ipcTarget: "praxis-dev.work-vpn"
  manageIpc: false

  readonly property string script: decodeURIComponent(
    String(Qt.resolvedUrl("bin/work-vpn")).replace(/^file:\/\//, ""))

  // The widget's settings; the command keeps a copy in its own file (see sync()).
  readonly property string gatewaySetting: String(root.setting("gateway", "") || "").trim()
  readonly property string groupSetting: String(root.setting("group", "") || "").trim()

  // The last status line of the command; `known` once one has arrived.
  property bool known: false
  property var info: ({ state: "off", gateway: "", group: "", address: "", internet: "", split: true,
                        routes: [], domains: [], missing: [] })
  // What the user asked for and is still running: "up", "down", "change" or "".
  property string asked: ""
  // True from a disconnect asked here until the connection is seen off, so
  // only a drop nobody asked for is announced.
  property bool expectedOff: false
  // Something that applies at the next connect was changed while connected.
  property bool changedWhileOn: false
  // The last thing the command refused, in its own words.
  property string problem: ""
  // The gateway form is shown: always without a gateway, or when asked for.
  property bool editing: false

  readonly property bool configured: info.gateway !== ""
  readonly property bool ready: info.missing.length === 0
  readonly property string phase: asked === "up" ? "connecting"
    : asked === "down" ? "disconnecting" : String(info.state || "off")
  readonly property bool on: phase === "on"
  readonly property bool busy: phase === "connecting" || phase === "disconnecting"
  // Everything from this computer goes through the company network.
  readonly property bool allTraffic: on && info.internet === "vpn"
  readonly property bool pending: on && (changedWhileOn || (info.split === true) !== (info.internet === "direct"))
  readonly property bool showForm: known && (!configured || editing)

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string glyph: phase === "on" ? (allTraffic ? "\u{F0ECC}" : "\u{F099D}")
    : busy ? "\u{F11A3}" : "\u{F099C}"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function clean(value, limit) { return String(value === undefined || value === null ? "" : value).slice(0, limit) }
  function cleanList(value) {
    if (!Array.isArray(value)) return []
    return value.slice(0, 60).map(function(item) { return clean(item, 80) })
  }

  // Takes one status line of the command.
  function report(line) {
    var data
    try { data = JSON.parse(String(line || "")) } catch (error) { return }
    if (!data || typeof data !== "object") return
    var state = ["on", "off", "connecting"].indexOf(data.state) >= 0 ? data.state : "off"
    var was = info.state
    info = {
      state: state,
      gateway: clean(data.gateway, 253),
      group: clean(data.group, 64),
      address: clean(data.address, 64),
      internet: data.internet === "vpn" ? "vpn" : (data.internet === "direct" ? "direct" : ""),
      split: data.split !== false,
      routes: cleanList(data.routes),
      domains: cleanList(data.domains),
      missing: cleanList(data.missing)
    }
    known = true
    if (state !== "on") changedWhileOn = false
    if (was === "on" && state === "off") {
      if (!expectedOff) notify(strings.t("dropped.title"), strings.t("dropped.body"))
      expectedOff = false
    }
    sync()
  }

  // Keeps the widget's settings and the command's file the same. A gateway
  // in the settings wins; one only in the file (set with `work-vpn
  // configure`) is taken into the settings.
  function sync() {
    if (!known || action.running || saveGateway.running || saveGroup.running) return
    if (gatewaySetting !== "") {
      var wanted = normalGateway(gatewaySetting)
      var attempt = wanted + "\n" + groupSetting
      // One try per value: a gateway the command refuses is not tried again.
      if ((wanted !== info.gateway || groupSetting !== info.group) && attempt !== syncTried) {
        syncTried = attempt
        run("change", ["configure", wanted, groupSetting])
      }
    } else if (info.gateway !== "") {
      save(info.gateway, info.group)
    }
  }

  property string syncTried: ""
  // The name alone, as the command keeps it: no "https://", no path, lower case.
  function normalGateway(value) {
    return String(value || "").trim().replace(/^[a-z]+:\/\//i, "").replace(/\/.*$/, "").toLowerCase()
  }

  function save(gateway, group) {
    saveGateway.command = ["omarchy", "bar", "set", root.moduleName, "gateway", gateway]
    saveGroup.command = ["omarchy", "bar", "set", root.moduleName, "group", group]
    saveGateway.running = true
  }

  function notify(title, body) {
    notifier.command = ["omarchy-notification-send", title, body]
    notifier.running = true
  }

  function run(what, args) {
    if (action.running) return false
    asked = what
    problem = ""
    if (what === "down") expectedOff = true
    if (what === "change" && on && args[0] !== "configure") changedWhileOn = true
    action.command = [script].concat(args)
    action.running = true
    return true
  }
  function connect() { if (configured && ready && info.state === "off" && !busy) run("up", ["up"]) }
  function disconnect() { if (info.state !== "off" && !busy) run("down", ["down"]) }
  // The login window is open and waits for the sign-in.
  readonly property bool signingIn: asked === "up" && info.state === "off"
  function showLogin() { if (!loginWindow.running) loginWindow.running = true }
  function flip() { if (signingIn) showLogin(); else if (info.state === "off") connect(); else disconnect() }
  function setSplit(only) { run("change", ["split", only ? "on" : "off"]) }
  function add(what) { var text = String(what || "").trim(); return text !== "" && run("change", ["add", text]) }
  function remove(what) { run("change", ["remove", what]) }
  function setGateway(gateway, group) {
    var name = String(gateway || "").trim()
    if (name === "" || action.running) return
    editing = false
    // Checked and written by the command first; the settings follow from its status.
    if (run("change", ["configure", name, String(group || "").trim()])) adopt = true
  }
  // The next status line's gateway goes into the widget's settings.
  property bool adopt: false

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onGatewaySettingChanged: sync()
  onGroupSettingChanged: sync()
  onOpenedChanged: {
    if (opened) Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
    else { editing = false; problem = "" }
  }

  Process {
    id: watcher
    command: [root.script, "watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) { root.report(line) }
    }
    // Gone by itself: start it again after a pause, so a failing start does not spin.
    onExited: restart.restart()
  }

  Timer {
    id: restart
    interval: 5000
    onTriggered: watcher.running = true
  }

  Process {
    id: action
    stderr: SplitParser {
      onRead: function(line) { root.problem = root.clean(String(line || "").replace(/^work-vpn: /, ""), 200) }
    }
    onExited: function(exitCode) {
      var what = root.asked
      root.asked = ""
      if (what === "up" && exitCode !== 0) root.notify(strings.t("failed.title"), root.problem || strings.t("failed.body"))
      if (what === "up" && exitCode === 0) root.problem = ""
      if (what === "down" && root.info.state === "off") root.expectedOff = false
      if (exitCode !== 0) { root.adopt = false; if (what === "change") root.changedWhileOn = false }
      refresh.running = true
    }
  }

  // The status after a change, which NetworkManager does not always announce.
  Process {
    id: refresh
    command: [root.script, "status", "--json"]
    stdout: SplitParser {
      onRead: function(line) {
        if (root.adopt) {
          root.adopt = false
          var data
          try { data = JSON.parse(line) } catch (error) { data = null }
          if (data && data.gateway) root.save(root.clean(data.gateway, 253), root.clean(data.group, 64))
        }
        root.report(line)
      }
    }
  }

  Process { id: saveGateway; onExited: saveGroup.running = true }
  Process { id: saveGroup; onExited: root.sync() }
  Process { id: notifier }
  Process { id: loginWindow; command: [root.script, "login-window"] }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function toggle(): void { root.toggle() }
    function connect(): string { root.connect(); return root.phase }
    function disconnect(): string { root.disconnect(); return root.phase }
    // Without the gateway, addresses and names: only what the icon shows.
    function state(): string {
      return JSON.stringify({ phase: root.phase, configured: root.configured, ready: root.ready,
                              allTraffic: root.allTraffic, split: root.info.split, pending: root.pending,
                              networks: root.info.routes.length, names: root.info.domains.length,
                              problem: root.problem, watching: watcher.running })
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph
    dimmed: root.phase === "off"
    active: root.allTraffic
    tooltipText: root.allTraffic ? strings.t("tooltip.all")
      : root.on ? strings.t("tooltip.on")
      : root.busy ? strings.t("tooltip.connecting") : strings.t("tooltip.off")
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton && root.configured) root.flip()
      else root.toggle()
    }
  }

  component Note: Text {
    textFormat: Text.PlainText
    width: parent ? parent.width : 0
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
  }

  // A label on the left and its value on the right.
  component Line: Item {
    property string label: ""
    property string value: ""
    property bool strong: false
    width: parent ? parent.width : 0
    implicitHeight: Math.max(name.implicitHeight, text.implicitHeight)

    Text {
      id: name
      textFormat: Text.PlainText
      width: Math.round(parent.width * 0.42)
      text: parent.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      wrapMode: Text.WordWrap
    }
    Text {
      id: text
      textFormat: Text.PlainText
      anchors.left: name.right
      anchors.leftMargin: Style.space(8)
      anchors.right: parent.right
      text: parent.value
      color: parent.strong ? Commons.Color.urgent : root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      font.bold: parent.strong
      wrapMode: Text.Wrap
    }
  }

  // One network or name that goes through the VPN, with a button to remove it.
  component Entry: Item {
    property string value: ""
    width: parent ? parent.width : 0
    implicitHeight: Math.max(entryText.implicitHeight, entryRemove.height)

    Text {
      id: entryText
      textFormat: Text.PlainText
      anchors.left: parent.left
      anchors.right: entryRemove.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      text: parent.value
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideMiddle
    }
    PanelActionButton {
      id: entryRemove
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      iconText: "✕"
      fontSize: Style.font.bodySmall
      tooltipText: strings.t("remove")
      foreground: root.dim
      hoverColor: Commons.Color.urgent
      fontFamily: root.fontFamily
      enabled: !action.running
      onClicked: root.remove(parent.value)
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      id: catcher
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onActivateRequested: if (!root.showForm) root.flip()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        Item {
          id: header
          width: parent.width
          implicitHeight: hero.implicitHeight
          // The hero's trailingControl resolves `root` to PanelHero, so it
          // reaches the widget through this item.
          readonly property bool checked: root.phase === "on" || root.phase === "connecting"
          readonly property bool usable: root.configured && root.ready
          readonly property string hint: root.signingIn ? strings.t("login.show") : root.info.state === "off" ? strings.t("connect") : strings.t("disconnect")
          readonly property string glyph: root.glyph
          function flip() { root.flip() }

          PanelHero {
            id: hero
            width: parent.width
            title: strings.t("title")
            meta: strings.t("state." + root.phase)
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.phase === "off" ? 0.5 : 1.0
            iconComponent: Component {
              Text {
                textFormat: Text.PlainText
                text: header.glyph
                color: hero.foreground
                font.family: hero.fontFamily
                font.pixelSize: Style.font.display
              }
            }

            trailingControl: Component {
              ToggleSwitch {
                id: power
                visible: header.usable
                checked: header.checked
                hasCursor: true
                foreground: hero.foreground
                onToggled: header.flip()

                PanelToolTip {
                  visible: power.containsMouse
                  text: header.hint
                  fontFamily: hero.fontFamily
                }
              }
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          visible: root.problem !== ""
          width: parent.width
          text: root.problem
          color: Commons.Color.urgent
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }

        Note {
          visible: root.signingIn
          text: strings.t("login.waiting")
          color: root.foreground
        }

        Note {
          visible: !root.ready
          text: strings.t("missing") + "\nsudo pacman -S " + root.info.missing.join(" ")
          color: root.foreground
        }

        // The gateway form: shown until there is a gateway, and from the pencil.
        Column {
          visible: root.showForm
          width: parent.width
          spacing: Style.space(8)
          onVisibleChanged: if (visible) {
            gatewayField.text = root.info.gateway
            groupField.text = root.info.group
            Qt.callLater(function() { if (gatewayField.visible) gatewayField.forceActiveFocus() })
          }

          Note { text: strings.t("setup.about") }
          TextField {
            id: gatewayField
            width: parent.width
            foreground: root.foreground
            font.family: root.fontFamily
            placeholderText: strings.t("setup.gateway")
            maximumLength: 253
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | Qt.ImhUrlCharactersOnly
            Keys.onEscapePressed: root.configured ? root.editing = false : root.close()
            onAccepted: groupField.forceActiveFocus()
          }
          TextField {
            id: groupField
            width: parent.width
            foreground: root.foreground
            font.family: root.fontFamily
            placeholderText: strings.t("setup.group")
            maximumLength: 64
            Keys.onEscapePressed: root.configured ? root.editing = false : root.close()
            onAccepted: { root.setGateway(gatewayField.text, groupField.text); catcher.forceActiveFocus() }
          }
          Button {
            text: strings.t("setup.save")
            enabled: gatewayField.text.trim() !== "" && !action.running
            onClicked: { root.setGateway(gatewayField.text, groupField.text); catcher.forceActiveFocus() }
          }
        }

        Item {
          visible: root.configured && !root.showForm
          width: parent.width
          implicitHeight: Math.max(gatewayLine.implicitHeight, editButton.height)

          Line {
            id: gatewayLine
            width: parent.width - editButton.width - Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            label: strings.t("row.gateway")
            value: root.info.gateway
          }
          PanelActionButton {
            id: editButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: "\u{F03EB}"
            tooltipText: strings.t("edit")
            foreground: root.dim
            hoverColor: root.foreground
            fontFamily: root.fontFamily
            enabled: root.info.state === "off" && !root.busy
            onClicked: root.editing = true
          }
        }

        Line {
          visible: root.on
          label: strings.t("row.internet")
          value: root.allTraffic ? strings.t("internet.vpn") : strings.t("internet.direct")
          strong: root.allTraffic
        }
        Line {
          visible: root.on && root.info.address !== ""
          label: strings.t("row.address")
          value: root.info.address
        }

        Toggle {
          visible: root.configured && !root.showForm
          width: parent.width
          label: strings.t("split.label")
          description: strings.t("split.description")
          foreground: root.foreground
          fontFamily: root.fontFamily
          checked: root.info.split === true
          onClicked: root.setSplit(!(root.info.split === true))
        }

        Column {
          visible: root.configured && !root.showForm
          width: parent.width
          spacing: Style.space(8)

          PanelSeparator { width: parent.width; foreground: root.foreground }

          PanelSectionHeader {
            text: strings.t("section.through")
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Note {
            visible: root.info.routes.length + root.info.domains.length === 0
            text: strings.t("none")
          }
          Repeater {
            model: root.info.routes
            Entry { required property string modelData; value: modelData }
          }
          Repeater {
            model: root.info.domains
            Entry { required property string modelData; value: modelData }
          }

          TextField {
            id: addField
            width: parent.width
            foreground: root.foreground
            font.family: root.fontFamily
            placeholderText: strings.t("add.placeholder")
            maximumLength: 253
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            Keys.onEscapePressed: { text = ""; catcher.forceActiveFocus() }
            onAccepted: if (root.add(text)) text = ""
          }
          Note { text: root.pending ? strings.t("pending") : strings.t("add.about") }
        }
      }
    }
  }
}
