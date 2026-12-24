/**
* @file NameRow.qml
* @brief GUI component for the name of an element of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Row {

    // Label and lower-case name of the element, e.g. "agent"
    required property string kind
    required property string name
    // Receives the new name, before references to the old name are updated
    required property var rename

    property real label_width: name_label.implicitWidth

    id: name_row

    height: name_field.height
    spacing: 10

    Label {
        id: name_label
        width: name_row.label_width
        height: parent.height
        verticalAlignment: Text.AlignVCenter
        text: qsTr("Name:")
    }

    RegexField {
        id: name_field
        width: parent.width - name_label.width - parent.spacing

        text: qsTr(name_row.name)
        default_text: qsTr("Enter " + name_row.kind + " name")
        error_text: qsTr("Invalid " + name_row.kind + " name")
        condition_error_text: qsTr("Name already in use or reserved")

        regex: /^[A-Za-z]\w*$/

        action: function(x) {
            var old_name = name_row.name;
            if (x != old_name) {
                name_row.rename(x);
                phg_game.renamed(name_row.kind, old_name, x);
            }
        }
        condition: function(x) {
            return x == name_row.name || Julia.phg_name_available(x);
        }
        error_value: name_row.name
    }

}
