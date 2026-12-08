import QtQuick

// Plain-text wrapper required by Omarchy plugin UI safety rules so untrusted
// or dynamic strings are never parsed as Qt rich text / HTML.
Text {
  textFormat: Text.PlainText
}
