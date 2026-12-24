/**
* @file Query.qml
* @brief GUI component for a query of a polynomial hybrid game
* @authors 
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    id: query_frame

    element_name: "Query"

    // Whether the last verification decided this query
    readonly property bool decided: phg_game.results_valid && (model.result == "true" || model.result == "false")
    // Whether the last verification could not decide this query
    readonly property bool inconclusive: phg_game.results_valid && model.result != "" && !decided

    remove: function() {
        phg_models.queries.removeRow(index);
        phg_game.results_valid = false;
    }

    elementContent: [

        Row {

            parent: query_frame.column
            width: parent.width
            height: query_formula_field.height
            spacing: 10

            Label {
                id: query_formula_label
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Formula:")
            }

            RegexField {
                id: query_formula_field
                width: parent.width - query_formula_label.width - query_verified_checkmark.width - 2 * parent.spacing

                text: qsTr(model.formula)
                default_text: qsTr("Enter query, e.g. <<A>> F (goal && x >= 1)")
                error_text: qsTr("Invalid query")
                condition_error_text: qsTr("Invalid query")

                regex: /^.*$/

                action: function(x) {
                    model.formula = x;
                }
                condition: function(x) {
                    return Julia.phg_is_formula(x, "strategy");
                }
                error_value: text

                Connections {
                    target: phg_game
                    function onNamesChanged() {
                        query_formula_field.textChanged();
                        query_formula_field.editingFinished();
                    }
                }
            }

            CheckMark {
                id: query_verified_checkmark
                height: parent.height
                width: height
                checked: model.result == "true"
                enabled: query_frame.decided
                // There is no game tree for polynomial hybrid games
                clickable: false
            }

        },

        Label {

            parent: query_frame.column
            width: parent.width
            visible: query_frame.inconclusive
            text: qsTr("Inconclusive, " + model.result)
            color: Material.color(Material.Orange)
            wrapMode: Text.WordWrap

        }

    ]

}
