/**
* @file Location.qml
* @brief GUI component for a location of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    id: location_frame

    element_name: "Location"

    remove: function() {
        var name = model.name;
        phg_models.locations.removeRow(index);
        phg_game.removed("location", name);
    }

    elementContent: [

        NameRow {

            parent: location_frame.column
            width: parent.width
            label_width: invariant_row.label_width
            kind: "location"
            name: location_frame.model.name
            rename: function(x) {
                location_frame.model.name = x;
            }

        },

        RadioButton {

            parent: location_frame.column
            checked: location_frame.model.initial
            text: qsTr("Initial")

            ButtonGroup.group: phg_initial_location_group

            onCheckedChanged: {
                if (location_frame.model.initial != checked) {
                    location_frame.model.initial = checked;
                }
            }

        },

        FormulaRow {

            id: invariant_row
            parent: location_frame.column
            width: parent.width
            label: "Invariant:"
            level: "constraint"
            hint: "Enter invariant (empty means true)"
            formula: location_frame.model.invariant
            update: function(x) {
                location_frame.model.invariant = x;
            }

        },

        FormulaRow {

            parent: location_frame.column
            width: parent.width
            label_width: invariant_row.label_width
            label: "Flow:"
            level: "constraint"
            hint: "Enter flow, variables denote their rates (empty means any rate)"
            tool_tip: "Every variable denotes its constant rate, e.g. x == 1 && -1 <= y && y <= 1"
            formula: location_frame.model.flow
            update: function(x) {
                location_frame.model.flow = x;
            }

        }

    ]

}
