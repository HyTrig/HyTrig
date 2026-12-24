/**
* @file Variable.qml
* @brief GUI component for a variable of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    id: variable_frame

    element_name: "Variable"

    remove: function() {
        var name = model.name;
        phg_models.variables.removeRow(index);
        phg_game.removed("variable", name);
    }

    elementContent: [

        NameRow {

            parent: variable_frame.column
            width: parent.width
            label_width: initial_row.label_width
            kind: "variable"
            name: variable_frame.model.name
            rename: function(x) {
                variable_frame.model.name = x;
            }

        },

        FormulaRow {

            id: initial_row
            parent: variable_frame.column
            width: parent.width
            label: "Initially:"
            level: "constraint"
            hint: "Enter constraint, e.g. 0 <= x && x <= 1 (empty means any value)"
            tool_tip: "Polynomial constraint on the initial value. It may also use other variables, e.g. y == x^2"
            formula: variable_frame.model.constraint
            update: function(x) {
                variable_frame.model.constraint = x;
            }

        }

    ]

}
