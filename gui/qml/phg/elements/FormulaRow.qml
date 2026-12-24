/**
* @file FormulaRow.qml
* @brief GUI component for a polynomial formula of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Row {

    required property string label
    required property string formula
    // Parse level of the formula: constraint, jump, state or strategy
    required property string level
    // Text displayed when the field is empty
    required property string hint
    // Receives the entered formula, also if it is invalid
    required property var update

    property real label_width: formula_label.implicitWidth
    property string tool_tip: ""

    id: formula_row

    height: formula_field.height
    spacing: 10

    function revalidate() {
        formula_field.textChanged();
        formula_field.editingFinished();
    }

    Label {
        id: formula_label
        width: formula_row.label_width
        height: parent.height
        verticalAlignment: Text.AlignVCenter
        visible: formula_row.label != ""
        text: qsTr(formula_row.label)
    }

    RegexField {
        id: formula_field
        width: parent.width - (formula_label.visible ? formula_label.width + parent.spacing : 0)

        text: qsTr(formula_row.formula)
        default_text: qsTr(formula_row.hint)
        error_text: qsTr("Invalid formula")
        condition_error_text: qsTr("Invalid formula")

        regex: /^.*$/

        ToolTip.visible: hovered && formula_row.tool_tip != ""
        ToolTip.delay: 500
        ToolTip.text: qsTr(formula_row.tool_tip)

        action: function(x) {
            formula_row.update(x);
        }
        condition: function(x) {
            return Julia.phg_is_formula(x, formula_row.level);
        }
        error_value: text
    }

    Connections {
        target: phg_game
        function onNamesChanged() {
            formula_row.revalidate();
        }
    }

}
