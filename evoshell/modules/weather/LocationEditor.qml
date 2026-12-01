import QtQuick
import qs.commons
import qs.ui
import "Model.js" as Model

// Click-to-edit location search bar and geocoding suggestion picker.
// Persists name + coordinates through bin/weather-location; empty commit returns to auto.
Column {
  id: root

  property color foreground: Theme.foreground
  property string fontFamily: Theme.font.family
  property string locationScript: ""

  property bool editing: false
  property bool saving: false
  property bool savingQueryStarted: false
  property var suggestions: []
  property int suggestionIndex: 0
  property string geocodePendingQuery: ""
  property string geocodeActiveQuery: ""

  signal locationSelected(string name, var latitude, var longitude)
  signal locationCleared()
  signal savedWithoutQueryChange()
  signal editorClosed()

  visible: editing
  spacing: Theme.space(8)

  function start(initialText) {
    editing = true
    saving = false
    savingQueryStarted = false
    suggestions = []
    suggestionIndex = 0
    Qt.callLater(function() {
      locationField.text = initialText || ""
      locationField.selectAll()
      locationField.forceActiveFocus()
    })
  }

  function cancel() {
    editing = false
    saving = false
    savingQueryStarted = false
    suggestions = []
    geocodeDebounce.stop()
    editorClosed()
  }

  function markQueryStarted() {
    if (saving) savingQueryStarted = true
  }

  function finishSaving() {
    if (saving && savingQueryStarted) cancel()
  }

  function commit() {
    var location = Model.locationCommit(locationField.text, suggestions, suggestionIndex)
    if (location.name === "") {
      clear()
      return
    }
    saving = true
    savingQueryStarted = false
    locationSelected(location.name, location.latitude, location.longitude)
    persist(location.name, location.latitude, location.longitude)
  }

  function clear() {
    persist("", null, null)
    locationCleared()
    cancel()
  }

  function pick(suggestion) {
    if (!suggestion) return
    saving = true
    savingQueryStarted = false
    locationSelected(suggestion.name, suggestion.latitude, suggestion.longitude)
    persist(suggestion.name, suggestion.latitude, suggestion.longitude)
  }

  function persist(name, latitude, longitude) {
    if (!locationScript) return
    var cmd
    if (name && latitude !== null && longitude !== null)
      cmd = [locationScript, "--set", name, latitude + "," + longitude]
    else if (name)
      cmd = [locationScript, "--set", name]
    else
      cmd = [locationScript, "--clear"]
    locationSaveProc.restart(cmd)
  }

  function requestGeocode() {
    var query = locationField.text.trim()
    if (query.length < 2) {
      suggestions = []
      return
    }
    geocodePendingQuery = query
    if (!geocodeProc.running) startGeocode()
  }

  function startGeocode() {
    geocodeActiveQuery = geocodePendingQuery
    geocodeProc.run(["curl", "-fsS", "--max-time", "5",
      "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(geocodeActiveQuery) + "&count=5&language=en&format=json"])
  }

  CommandRunner {
    id: geocodeProc
    timeoutSec: 10
    onFinished: function(exitCode, stdoutText) {
      root.suggestions = root.editing ? Model.parseGeocodingResults(stdoutText) : []
      root.suggestionIndex = 0
      if (root.geocodePendingQuery !== root.geocodeActiveQuery) Qt.callLater(root.startGeocode)
    }
  }

  Timer {
    id: geocodeDebounce
    interval: 300
    onTriggered: root.requestGeocode()
  }

  CommandRunner {
    id: locationSaveProc
    timeoutSec: 10
    onFinished: function(exitCode) {
      if (exitCode !== 0 || !root.saving) return
      if (!root.savingQueryStarted) {
        root.savingQueryStarted = true
        root.savedWithoutQueryChange()
      }
    }
  }

  Row {
    id: locationEditRow
    width: parent.width
    spacing: Theme.space(6)

    TextField {
      id: locationField
      width: parent.width - Theme.space(18) - parent.spacing
      enabled: !root.saving
      placeholderText: "Search city"
      foreground: root.foreground
      font.family: root.fontFamily

      onTextChanged: if (root.editing && !root.saving) geocodeDebounce.restart()

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          root.cancel()
          event.accepted = true
        } else if (event.key === Qt.Key_Down) {
          if (root.suggestionIndex < root.suggestions.length - 1) root.suggestionIndex++
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          if (root.suggestionIndex > 0) root.suggestionIndex--
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          root.commit()
          event.accepted = true
        }
      }
    }

    Rectangle {
      width: Theme.space(18)
      height: Theme.space(18)
      anchors.verticalCenter: parent.verticalCenter
      radius: Math.min(4, Theme.cornerRadius)
      color: !root.saving && clearLocationArea.containsMouse ? Theme.hoverFillFor(root.foreground, Theme.accent) : "transparent"

      Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: root.saving ? "󰦖" : "✕"
        font.family: root.fontFamily
        color: Qt.darker(root.foreground, 1.4)
        font.pixelSize: Theme.font.bodySmall

        RotationAnimator on rotation {
          running: root.saving
          from: 0; to: 360
          duration: 800
          loops: Animation.Infinite
        }
      }

      MouseArea {
        id: clearLocationArea
        anchors.fill: parent
        enabled: !root.saving
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clear()
      }
    }
  }

  Column {
    visible: root.editing && !root.saving && root.suggestions.length > 0
    width: parent.width
    spacing: 0

    Repeater {
      model: root.suggestions

      Rectangle {
        required property var modelData
        required property int index
        width: parent.width
        height: suggestionRow.implicitHeight + Theme.space(12)
        radius: Theme.cornerRadius
        color: index === root.suggestionIndex ? Theme.hoverFillFor(root.foreground, Theme.accent) : "transparent"

        Row {
          id: suggestionRow
          anchors.left: parent.left
          anchors.leftMargin: Theme.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Theme.space(8)

          Text {
            textFormat: Text.PlainText
            text: modelData.name
            color: index === root.suggestionIndex ? Theme.hoverStateColor(root.foreground, Theme.accent) : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Theme.font.body
          }

          Text {
            textFormat: Text.PlainText
            visible: text !== ""
            text: modelData.description
            color: Qt.darker(root.foreground, 1.5)
            font.family: root.fontFamily
            font.pixelSize: Theme.font.bodySmall
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        MouseArea {
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onPositionChanged: root.suggestionIndex = index
          onClicked: root.pick(modelData)
        }
      }
    }
  }
}
