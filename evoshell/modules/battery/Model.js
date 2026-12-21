.pragma library

function levelPoints() {
  return [0xF007A, 0xF007B, 0xF007C, 0xF007D, 0xF007E, 0xF007F, 0xF0080, 0xF0081, 0xF0082, 0xF0079]
}

function chargingPoints() {
  return [0xF089C, 0xF0086, 0xF0087, 0xF0088, 0xF089D, 0xF0089, 0xF089E, 0xF008A, 0xF008B, 0xF0085]
}

function bucket(percent) {
  var value = Math.round(Number(percent))
  if (!isFinite(value))
    return -1
  if (value < 0)
    value = 0
  if (value > 100)
    value = 100
  if (value >= 95)
    return 9
  if (value >= 85)
    return 8
  if (value >= 75)
    return 7
  if (value >= 65)
    return 6
  if (value >= 55)
    return 5
  if (value >= 45)
    return 4
  if (value >= 35)
    return 3
  if (value >= 25)
    return 2
  if (value >= 15)
    return 1
  return 0
}

function glyph(percent, charging) {
  var index = bucket(percent)
  var points = charging ? chargingPoints() : levelPoints()
  if (index < 0 || index >= points.length)
    return unknownGlyph()
  return String.fromCodePoint(points[index])
}

function unknownGlyph() {
  return String.fromCodePoint(0xF0091)
}

function outlineGlyph() {
  return String.fromCodePoint(0xF008E)
}

function offGlyph() {
  return String.fromCodePoint(0xF125D)
}

function alertGlyph() {
  return String.fromCodePoint(0xF0083)
}

function showsCharging(status, acOnline) {
  return status === "Charging" || (status === "Full" && acOnline === true)
}

function formatDuration(minutes) {
  var total = Math.round(Number(minutes))
  if (!isFinite(total) || total <= 0)
    return ""
  var hours = Math.floor(total / 60)
  var mins = total % 60
  if (hours <= 0)
    return mins + "m"
  if (mins === 0)
    return hours + "h"
  return hours + "h " + mins + "m"
}

function formatWatts(value) {
  var watts = Number(value)
  if (!isFinite(watts) || watts < 0.05)
    return ""
  var text = (Math.round(watts * 10) / 10).toFixed(1)
  if (text.slice(-2) === ".0")
    text = text.slice(0, -2)
  return text + " W"
}

function formatWh(value) {
  var wattHours = Number(value)
  if (!isFinite(wattHours) || wattHours <= 0)
    return ""
  var text = (Math.round(wattHours * 10) / 10).toFixed(1)
  if (text.slice(-2) === ".0")
    text = text.slice(0, -2)
  return text + " Wh"
}

function formatHealth(value) {
  var ratio = Number(value)
  if (!isFinite(ratio) || ratio <= 0)
    return ""
  return Math.round(ratio * 100) + "%"
}

function titleCase(text) {
  var value = String(text || "")
  if (!value)
    return ""
  return value.charAt(0).toUpperCase() + value.slice(1)
}
