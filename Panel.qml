import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Visual editor for the bar layout. Everything here goes through the same
// helpers the bar's own drag gestures use (bar.dropBarModule, setBarPosition,
// pluginRegistry.setEnabled), so an edit made in this panel and an edit made
// by dragging a widget end up as the same shell.json write.
Panel {
  id: root
  moduleName: "andreconde.bar-studio"
  ipcTarget: "andreconde.bar-studio"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.5)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var shellHost: bar ? bar.shell : null
  // Omarchy 4 exposes a scoped shell API to third-party bars. It publishes
  // barConfig, but deliberately does not publish shellConfig/pluginRegistry.
  readonly property var registry: shellHost ? shellHost.pluginRegistry : null
  readonly property bool canEditHostedPlugins: !!(shellHost && shellHost.shellConfig && registry)
  property var catalogEntries: []
  property bool catalogLoaded: false

  // Bound to the live config so the panel redraws the moment anything writes
  // shell.json — including a drag on the bar while this panel is open.
  readonly property var barConfig: {
    if (!shellHost) return ({})
    var config = shellHost.shellConfig
    return config && config.bar ? config.bar : (shellHost.barConfig || ({}))
  }

  Process {
    id: catalogProcess
    command: ["omarchy-plugin-catalog"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var entries = JSON.parse(text)
          root.catalogEntries = entries instanceof Array ? entries : []
          root.catalogLoaded = true
        } catch (error) {
          root.catalogEntries = []
          root.catalogLoaded = false
        }
      }
    }
  }

  function refreshCatalog() {
    if (!catalogProcess.running) catalogProcess.running = true
  }

  Component.onCompleted: refreshCatalog()

  readonly property string barPosition: String(barConfig.position || "top")
  readonly property bool barTransparent: barConfig.transparent === true
  readonly property string centerAnchor: String(barConfig.centerAnchor || "")

  readonly property var sections: ["left", "center", "right"]
  readonly property var sectionLabels: ({ "left": "LEFT", "center": "CENTER", "right": "RIGHT" })

  property string selectedId: ""
  property string selectedSection: ""
  property string addSection: "right"
  property string profileName: ""

  onOpenedChanged: if (opened) {
    selectedId = ""; selectedSection = ""; profileName = ""
    refreshCatalog()
  }

  // ------------------------------------------------------------- layout reads


  // Values reaching Button labels, tooltips, Dropdown triggers and PanelHero
  // details are rendered by qs.Ui components that declare no textFormat, so Qt
  // treats them as AutoText and interprets markup. Anything that did not come
  // from this plugin's own source is stripped of angle brackets and bounded
  // before it is displayed.
  function safeText(value, limit) {
    return String(value === undefined || value === null ? "" : value)
      .replace(/[<>]/g, "")
      .substring(0, limit === undefined ? 160 : limit)
  }

  function entriesIn(section) {
    var layout = barConfig.layout
    var arr = layout ? layout[section] : null
    if (!(arr instanceof Array)) return []
    var out = []
    for (var i = 0; i < arr.length; i++) {
      if (!arr[i] || !arr[i].id) continue
      out.push({ id: String(arr[i].id), index: out.length, section: section })
    }
    return out
  }

  readonly property int totalWidgets: entriesIn("left").length + entriesIn("center").length + entriesIn("right").length

  function manifestFor(id) {
    for (var i = 0; i < catalogEntries.length; i++)
      if (catalogEntries[i] && String(catalogEntries[i].id) === String(id)) return catalogEntries[i]
    var plugins = registry ? registry.installedPlugins : null
    return plugins ? plugins[String(id)] || null : null
  }

  function displayName(id) {
    var manifest = manifestFor(id)
    if (manifest) {
      var meta = manifest.barWidget || {}
      return String(meta.displayName || manifest.name || id)
    }
    // Custom command/qml modules have no manifest; show the raw id, which
    // came from shell.json and is therefore untrusted.
    return safeText(id, 80)
  }

  function categoryOf(id) {
    var manifest = manifestFor(id)
    var meta = manifest ? manifest.barWidget || {} : {}
    return String(meta.category || "")
  }

  function isPlaced(id) {
    for (var s = 0; s < sections.length; s++) {
      var entries = entriesIn(sections[s])
      for (var i = 0; i < entries.length; i++) if (entries[i].id === String(id)) return true
    }
    return false
  }

  // Installed bar widgets that are not on the bar right now.
  readonly property var availableWidgets: {
    var out = []
    for (var i = 0; i < catalogEntries.length; i++) {
      var manifest = catalogEntries[i]
      var id = manifest ? String(manifest.id || "") : ""
      if (!manifest || !(manifest.kinds instanceof Array)) continue
      if (manifest.kinds.indexOf("bar-widget") === -1) continue
      if (isPlaced(id)) continue
      if (hostedIds.indexOf(String(id)) !== -1) continue
      var meta = manifest.barWidget || {}
      out.push({
        value: String(id),
        label: String(meta.displayName || manifest.name || id),
        description: String(meta.description || "")
      })
    }
    out.sort(function(a, b) { return a.label.toLowerCase() < b.label.toLowerCase() ? -1 : 1 })
    return out
  }

  // ------------------------------------------------------------- tray drawer

  // A tray widget can host other bar widgets inside its drawer via a "hosted"
  // array on its own layout entry. That is the closest thing the bar has to a
  // "collapsed" section, so it is surfaced here as one.
  readonly property string trayHostId: {
    var config = barConfig
    for (var s = 0; s < sections.length; s++) {
      var layout = config.layout ? config.layout[sections[s]] : null
      if (!(layout instanceof Array)) continue
      for (var i = 0; i < layout.length; i++) {
        var id = layout[i] ? String(layout[i].id) : ""
        if (id.indexOf("tray") !== -1) return id
      }
    }
    return ""
  }

  function trayEntry() {
    var config = barConfig
    for (var s = 0; s < sections.length; s++) {
      var layout = config.layout ? config.layout[sections[s]] : null
      if (!(layout instanceof Array)) continue
      for (var i = 0; i < layout.length; i++)
        if (layout[i] && String(layout[i].id) === trayHostId) return layout[i]
    }
    return null
  }

  readonly property var hostedIds: {
    var entry = trayEntry()
    var hosted = entry && entry.hosted instanceof Array ? entry.hosted : []
    var out = []
    // Bounded like profiles are: this list comes straight from shell.json and
    // each element instantiates a delegate tree.
    var limit = Math.min(hosted.length, maxSectionEntries)
    for (var i = 0; i < limit; i++) out.push(String(hosted[i]))
    return out
  }

  // ------------------------------------------------------------ layout writes

  function mutate(fn) {
    if (!shellHost || typeof shellHost.mutateShellConfig !== "function") return false
    shellHost.mutateShellConfig(fn)
    return true
  }

  function ensureBarShape(config) {
    if (!config.bar || typeof config.bar !== "object") config.bar = {}
    if (!config.bar.layout || typeof config.bar.layout !== "object")
      config.bar.layout = { left: [], center: [], right: [] }
    for (var s = 0; s < sections.length; s++)
      if (!(config.bar.layout[sections[s]] instanceof Array)) config.bar.layout[sections[s]] = []
    if (canEditHostedPlugins && !(config.plugins instanceof Array)) config.plugins = []
    return config
  }

  function moveTo(id, fromSection, toSection, beforeId) {
    if (!bar || typeof bar.dropBarModule !== "function") return
    bar.dropBarModule({ region: fromSection, moduleName: String(id) }, toSection, String(beforeId || ""))
  }

  function moveUp(section, index) {
    var entries = entriesIn(section)
    if (index <= 0 || index >= entries.length) return
    moveTo(entries[index].id, section, section, entries[index - 1].id)
  }

  function moveDown(section, index) {
    var entries = entriesIn(section)
    if (index < 0 || index >= entries.length - 1) return
    // Insert before the entry two slots down; past the end means append.
    var beforeId = index + 2 < entries.length ? entries[index + 2].id : ""
    moveTo(entries[index].id, section, section, beforeId)
  }

  function moveToSection(id, fromSection, toSection) {
    if (fromSection === toSection) return
    moveTo(id, fromSection, toSection, "")
    selectedSection = toSection
  }

  function removeWidget(id) {
    Quickshell.execDetached(["omarchy", "plugin", "disable", String(id)])
    if (selectedId === String(id)) { selectedId = ""; selectedSection = "" }
  }

  function addWidget(id, section) {
    Quickshell.execDetached(["omarchy", "bar", "put", String(id), "--section", String(section)])
  }

  // Collapse: drop the widget from the visible layout, keep it enabled through
  // a top-level plugins[] entry, and list it in the tray's hosted array.
  function collapseIntoTray(id) {
    if (!canEditHostedPlugins || trayHostId === "") return
    var key = String(id)
    mutate(function(config) {
      ensureBarShape(config)
      // A layout entry *is* the widget's settings record — the host writes
      // {id, ...settings} into it. Carry the whole object across instead of
      // replacing it with a bare id, or collapsing silently wipes every
      // setting the widget had.
      var record = null
      for (var s = 0; s < root.sections.length; s++) {
        var arr = config.bar.layout[root.sections[s]]
        for (var i = arr.length - 1; i >= 0; i--)
          if (arr[i] && String(arr[i].id) === key) { record = arr[i]; arr.splice(i, 1) }
      }
      if (!record) record = { id: key }

      var existing = -1
      for (var p = 0; p < config.plugins.length; p++)
        if (config.plugins[p] && String(config.plugins[p].id) === key) existing = p
      if (existing >= 0) config.plugins[existing] = record
      else config.plugins.push(record)

      for (var t = 0; t < root.sections.length; t++) {
        var section = config.bar.layout[root.sections[t]]
        for (var j = 0; j < section.length; j++) {
          if (!section[j] || String(section[j].id) !== root.trayHostId) continue
          var hosted = section[j].hosted instanceof Array ? section[j].hosted.slice() : root.hostedIds.slice()
          if (hosted.indexOf(key) === -1) hosted.push(key)
          section[j].hosted = hosted
        }
      }
    })
    selectedId = ""
    selectedSection = ""
  }

  function releaseFromTray(id) {
    if (!canEditHostedPlugins) return
    var key = String(id)
    mutate(function(config) {
      ensureBarShape(config)
      for (var t = 0; t < root.sections.length; t++) {
        var section = config.bar.layout[root.sections[t]]
        for (var j = 0; j < section.length; j++) {
          if (!section[j] || String(section[j].id) !== root.trayHostId) continue
          var hosted = section[j].hosted instanceof Array ? section[j].hosted.slice() : root.hostedIds.slice()
          var at = hosted.indexOf(key)
          if (at !== -1) hosted.splice(at, 1)
          section[j].hosted = hosted
        }
      }
      // Take the settings record back out of plugins[] rather than pushing a
      // bare id, and remove that entry: a leftover plugins[] record keeps
      // isEnabled() true, which makes a later "Add widget" silently no-op.
      var record = { id: key }
      for (var p = config.plugins.length - 1; p >= 0; p--) {
        if (config.plugins[p] && String(config.plugins[p].id) === key) {
          record = config.plugins[p]
          config.plugins.splice(p, 1)
        }
      }
      config.bar.layout.right.push(record)
    })
  }

  function setPosition(value) {
    if (bar && typeof bar.setBarPosition === "function") bar.setBarPosition(String(value))
  }

  function setTransparent(value) {
    mutate(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      config.bar.transparent = value === true
    })
  }

  function setCenterAnchor(value) {
    mutate(function(config) {
      if (!config.bar || typeof config.bar !== "object") config.bar = {}
      config.bar.centerAnchor = String(value === "none" ? "" : value)
    })
  }

  // ---------------------------------------------------------------- profiles

  // Ceilings for stored profiles. These live in shell.json, which any tool can
  // write, and every profile read here is deep-copied and instantiated as QML
  // objects in a shell process that never restarts — so the payload is bounded
  // at the parse boundary rather than trusted.
  readonly property int maxProfilesBytes: 256 * 1024
  readonly property int maxProfiles: 24
  readonly property int maxSectionEntries: 60

  function clampLayout(layout) {
    var out = { left: [], center: [], right: [] }
    if (!layout || typeof layout !== "object") return out
    for (var s = 0; s < sections.length; s++) {
      var key = sections[s]
      var arr = layout[key]
      if (!(arr instanceof Array)) continue
      var limit = Math.min(arr.length, maxSectionEntries)
      for (var i = 0; i < limit; i++) {
        var entry = arr[i]
        if (!entry || typeof entry !== "object" || !entry.id) continue
        out[key].push(entry)
      }
    }
    return out
  }

  function parseProfiles() {
    var raw = String(setting("profilesJson", "[]"))
    if (raw.length > maxProfilesBytes) return []
    var parsed
    try {
      parsed = JSON.parse(raw)
    } catch (e) {
      return []
    }
    if (!(parsed instanceof Array)) return []

    var out = []
    var limit = Math.min(parsed.length, maxProfiles)
    for (var i = 0; i < limit; i++) {
      var profile = parsed[i]
      if (!profile || typeof profile !== "object") continue
      out.push({
        name: String(profile.name || "Unnamed").substring(0, 60),
        position: String(profile.position || "top"),
        transparent: profile.transparent === true,
        centerAnchor: String(profile.centerAnchor || ""),
        layout: clampLayout(profile.layout)
      })
    }
    return out
  }

  readonly property var profiles: parseProfiles()

  function persistProfiles(list) {
    var serialized = JSON.stringify(list)
    if (serialized.length > maxProfilesBytes) return
    mutate(function(config) {
      ensureBarShape(config)
      for (var s = 0; s < root.sections.length; s++) {
        var entries = config.bar.layout[root.sections[s]]
        for (var i = 0; i < entries.length; i++) {
          if (entries[i] && String(entries[i].id) === root.moduleName)
            entries[i].profilesJson = serialized
        }
      }
    })
  }

  function snapshotLayout() {
    var config = barConfig
    return {
      position: String(config.position || "top"),
      transparent: config.transparent === true,
      centerAnchor: String(config.centerAnchor || ""),
      layout: JSON.parse(JSON.stringify(config.layout || { left: [], center: [], right: [] }))
    }
  }

  function saveProfile() {
    var name = String(profileName).trim()
    if (name === "") return
    var list = parseProfiles()
    var snapshot = snapshotLayout()
    snapshot.name = name
    var replaced = false
    for (var i = 0; i < list.length; i++) {
      if (String(list[i].name) === name) { list[i] = snapshot; replaced = true; break }
    }
    if (!replaced) list.push(snapshot)
    persistProfiles(list)
    profileName = ""
  }

  function applyProfile(index) {
    var list = parseProfiles()
    var profile = list[index]
    if (!profile || !profile.layout) return
    mutate(function(config) {
      ensureBarShape(config)
      // parseProfiles() already clamped this, but the write path re-clamps so a
      // profile can never widen the layout beyond the ceiling.
      config.bar.layout = JSON.parse(JSON.stringify(root.clampLayout(profile.layout)))
      config.bar.position = String(profile.position || "top")
      config.bar.transparent = profile.transparent === true
      config.bar.centerAnchor = String(profile.centerAnchor || "")
    })
    // mutate() writes shell.json directly, so the widget registry never hears
    // about it. Without this, a widget that had been removed and is restored
    // by a profile has no component and renders as an empty slot until
    // something else touches the registry.
    Quickshell.execDetached(["omarchy-shell", "shell", "rescanPlugins"])
    selectedId = ""
    selectedSection = ""
  }

  function deleteProfile(index) {
    var list = parseProfiles()
    if (index < 0 || index >= list.length) return
    list.splice(index, 1)
    persistProfiles(list)
  }

  function profileWidgetCount(profile) {
    if (!profile || !profile.layout) return 0
    var total = 0
    for (var s = 0; s < sections.length; s++) {
      var arr = profile.layout[sections[s]]
      if (arr instanceof Array) total += arr.length
    }
    return total
  }

  // -------------------------------------------------------------------- view

  visible: true
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕴"
    fontSize: Style.bar.iconFont
    tooltipText: "Bar Studio"
    onPressed: root.toggle()
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(640))

    Flickable {
      anchors.fill: parent
      contentWidth: width
      contentHeight: column.implicitHeight
      clip: true

      Column {
        id: column
        width: parent.width
        spacing: Style.space(10)

        PanelHero {
          width: parent.width
          title: "Bar Studio"
          meta: root.totalWidgets + " widgets on the bar"
            + (root.hostedIds.length > 0 ? " · " + root.hostedIds.length + " collapsed" : "")
          detail: "position: " + root.barPosition
          foreground: root.foreground
          fontFamily: root.fontFamily
          iconComponent: Component {
            Text {
              text: "󰕴"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
            }
          }
        }

        // ------------------------------------------------------------- bar

        PanelSectionHeader {
          width: parent.width
          text: "BAR"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        ButtonGroup {
          width: parent.width
          options: [
            { value: "top", label: "Top" },
            { value: "bottom", label: "Bottom" },
            { value: "left", label: "Left" },
            { value: "right", label: "Right" }
          ]
          value: root.barPosition
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          onChanged: function(v) { root.setPosition(v) }
        }

        Toggle {
          width: parent.width
          label: "Transparent bar"
          description: "Let the wallpaper show through"
          checked: root.barTransparent
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.setTransparent(!root.barTransparent)
        }

        Dropdown {
          width: parent.width
          label: "Center anchor"
          options: {
            var out = [{ value: "none", label: "No anchor (center as a group)" }]
            var entries = root.entriesIn("center")
            for (var i = 0; i < entries.length; i++)
              out.push({ value: entries[i].id, label: root.displayName(entries[i].id) })
            return out
          }
          value: root.centerAnchor === "" ? "none" : root.centerAnchor
          foreground: root.foreground
          fontFamily: root.fontFamily
          onChanged: function(v) { root.setCenterAnchor(v) }
        }

        // ---------------------------------------------------------- sections

        Repeater {
          model: root.sections

          Column {
            required property var modelData
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              width: parent.width
              text: root.sectionLabels[modelData] + " · " + root.entriesIn(modelData).length
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.entriesIn(modelData)

              // Each row carries its own reorder arrows so nudging a widget up
              // or down is one click, with no select-then-scroll step. The
              // wider controls open inline under the row that owns them, so
              // the widget being edited stays in view.
              Column {
                id: widgetRow
                required property var modelData
                width: parent.width
                spacing: Style.space(4)

                readonly property bool isSelected: root.selectedId === modelData.id
                  && root.selectedSection === modelData.section
                readonly property int siblingCount: root.entriesIn(modelData.section).length

                Row {
                  width: parent.width
                  spacing: Style.space(4)

                  Button {
                    width: parent.width - Style.space(64)
                    leftAlign: true
                    bordered: true
                    selected: widgetRow.isSelected
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.bodySmall
                    text: root.displayName(widgetRow.modelData.id)
                    tooltipText: root.safeText(widgetRow.modelData.id, 80) + "\nClick for section, remove and collapse options"
                    onClicked: {
                      if (widgetRow.isSelected) {
                        root.selectedId = ""
                        root.selectedSection = ""
                      } else {
                        root.selectedId = widgetRow.modelData.id
                        root.selectedSection = widgetRow.modelData.section
                      }
                    }
                  }

                  PanelActionButton {
                    iconText: "󰁝"
                    tooltipText: "Move earlier in " + widgetRow.modelData.section
                    enabled: widgetRow.modelData.index > 0
                    opacity: enabled ? 1.0 : 0.3
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onClicked: root.moveUp(widgetRow.modelData.section, widgetRow.modelData.index)
                  }

                  PanelActionButton {
                    iconText: "󰁅"
                    tooltipText: "Move later in " + widgetRow.modelData.section
                    enabled: widgetRow.modelData.index < widgetRow.siblingCount - 1
                    opacity: enabled ? 1.0 : 0.3
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    onClicked: root.moveDown(widgetRow.modelData.section, widgetRow.modelData.index)
                  }
                }

                Column {
                  visible: widgetRow.isSelected
                  width: parent.width
                  spacing: Style.space(4)

                  ButtonGroup {
                    width: parent.width
                    options: [
                      { value: "left", label: "Left" },
                      { value: "center", label: "Center" },
                      { value: "right", label: "Right" }
                    ]
                    value: widgetRow.modelData.section
                    foreground: root.foreground
                    fontFamily: root.fontFamily
                    fontSize: Style.font.caption
                    onChanged: function(v) {
                      root.moveToSection(widgetRow.modelData.id, widgetRow.modelData.section, v)
                    }
                  }

                  Row {
                    width: parent.width
                    spacing: Style.space(4)

                    Button {
                      width: root.canEditHostedPlugins && root.trayHostId !== "" && widgetRow.modelData.id !== root.trayHostId
                        ? (parent.width - parent.spacing) / 2
                        : parent.width
                      text: "󰅖  Remove"
                      bordered: true
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.caption
                      tooltipText: "Take this widget off the bar"
                      onClicked: root.removeWidget(widgetRow.modelData.id)
                    }

                    Button {
                      visible: root.canEditHostedPlugins && root.trayHostId !== "" && widgetRow.modelData.id !== root.trayHostId
                      width: (parent.width - parent.spacing) / 2
                      text: "󰅀  Collapse"
                      bordered: true
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.caption
                      tooltipText: "Hide it from the bar but keep it inside " + root.displayName(root.trayHostId)
                      onClicked: root.collapseIntoTray(widgetRow.modelData.id)
                    }
                  }
                }
              }
            }

            Text {
              visible: root.entriesIn(modelData).length === 0
              width: parent.width
              text: "empty"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        // --------------------------------------------------------- collapsed

        PanelSectionHeader {
          visible: root.hostedIds.length > 0
          width: parent.width
          text: "COLLAPSED IN TRAY · " + root.hostedIds.length
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Repeater {
          model: root.hostedIds

          Row {
            required property var modelData
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: parent.width - Style.space(40)
              enabled: root.canEditHostedPlugins
              leftAlign: true
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              text: root.displayName(modelData)
              tooltipText: root.safeText(modelData, 80)
              onClicked: root.releaseFromTray(modelData)
            }

            PanelActionButton {
              iconText: "󰁞"
              enabled: root.canEditHostedPlugins
              tooltipText: "Put back on the bar"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.releaseFromTray(modelData)
            }
          }
        }

        Text {
          visible: root.hostedIds.length > 0 && !root.canEditHostedPlugins
          width: parent.width
          text: "The current bar does not expose tray hosting controls to Bar Studio."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        // --------------------------------------------------------------- add

        PanelSectionHeader {
          width: parent.width
          text: "ADD WIDGET"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        ButtonGroup {
          width: parent.width
          options: [
            { value: "left", label: "Left" },
            { value: "center", label: "Center" },
            { value: "right", label: "Right" }
          ]
          value: root.addSection
          foreground: root.foreground
          fontFamily: root.fontFamily
          fontSize: Style.font.bodySmall
          onChanged: function(v) { root.addSection = v }
        }

        SearchableDropdown {
          width: parent.width
          label: "Available widgets"
          placeholderText: "Search widgets…"
          options: root.availableWidgets
          foreground: root.foreground
          fontFamily: root.fontFamily
          onChanged: function(v) { if (v) root.addWidget(v, root.addSection) }
        }

        Text {
          visible: root.availableWidgets.length === 0
          width: parent.width
          text: root.catalogLoaded ? "Every installed bar widget is already placed."
            : "The installed widget catalog is unavailable."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        // ---------------------------------------------------------- profiles

        PanelSectionHeader {
          width: parent.width
          text: "LAYOUT PROFILES"
          foreground: root.foreground
          fontFamily: root.fontFamily
        }

        Repeater {
          model: root.profiles

          Row {
            required property var modelData
            required property int index
            width: parent.width
            spacing: Style.space(6)

            Button {
              width: parent.width - Style.space(40)
              leftAlign: true
              bordered: true
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.bodySmall
              text: root.safeText(modelData.name, 60) + "   ·   " + root.profileWidgetCount(modelData) + " widgets · " + root.safeText(modelData.position || "top", 10)
              tooltipText: "Apply this layout"
              onClicked: root.applyProfile(index)
            }

            PanelActionButton {
              iconText: "󰆴"
              tooltipText: "Delete profile"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: root.deleteProfile(index)
            }
          }
        }

        Row {
          width: parent.width
          spacing: Style.space(6)

          TextField {
            width: parent.width - Style.space(74)
            text: root.profileName
            placeholderText: "Name this layout, e.g. Presenting"
            foreground: root.foreground
            onTextChanged: root.profileName = text
            onAccepted: root.saveProfile()
          }

          Button {
            text: "Save"
            bordered: true
            selected: root.profileName.trim() !== ""
            enabled: root.profileName.trim() !== ""
            opacity: enabled ? 1.0 : 0.4
            foreground: root.foreground
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            tooltipText: "Store the current bar layout under this name"
            onClicked: root.saveProfile()
          }
        }

        Text {
          width: parent.width
          text: "Profiles capture the whole bar: every section, the position, transparency and the center anchor."
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
