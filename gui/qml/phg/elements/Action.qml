/**
* @file Action.qml
* @brief GUI component for an action of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    id: action_frame

    element_name: "Action"

    remove: function() {
        var name = model.name;
        phg_models.actions.removeRow(index);
        phg_game.removed("action", name);
    }

    elementContent: [

        NameRow {

            parent: action_frame.column
            width: parent.width
            kind: "action"
            name: action_frame.model.name
            rename: function(x) {
                action_frame.model.name = x;
            }

        }

    ]

}
